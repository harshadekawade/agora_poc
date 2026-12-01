import 'dart:math' as math;

import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_rhythm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// About how often the phone detects a body.
  const detectionEvery = Duration(milliseconds: 75);
  const wrist = BodyLandmark.rightWrist;

  /// Every joint at x = 0.5 + [offset], y = 0.5.
  BodyPose body(double offset) => BodyPose(
    imageWidth: 180,
    imageHeight: 320,
    points: [
      for (final _ in BodyLandmark.values)
        PosePoint(x: 0.5 + offset, y: 0.5, z: 0, visibility: 0.9),
    ],
  );

  /// A hand swinging 0.15 picture widths either side, one rep per [rep].
  double Function(Duration) swing(Duration rep) =>
      (time) =>
          0.15 *
          math.sin(2 * math.pi * time.inMicroseconds / rep.inMicroseconds);

  /// Feeds [movement] from [from] to [to], one detection every
  /// [detectionEvery], with a little detection jitter. Returns the time of
  /// the last detection.
  Duration feed(
    PoseRhythm rhythm,
    double Function(Duration) movement, {
    Duration from = Duration.zero,
    required Duration to,
    double jitter = 0.003,
  }) {
    final random = math.Random(from.inMilliseconds);
    var time = from;
    var last = from;
    while (time <= to) {
      final noise = (random.nextDouble() * 2 - 1) * jitter;
      rhythm.add(body(movement(time) + noise), time);
      last = time;
      time += detectionEvery;
    }
    return last;
  }

  test('a steady back-and-forth is locked on, at its rep length', () {
    final rhythm = PoseRhythm();
    feed(
      rhythm,
      swing(const Duration(milliseconds: 800)),
      to: const Duration(seconds: 4),
    );

    expect(rhythm.isLocked, isTrue);
    expect(rhythm.rep!.inMilliseconds, closeTo(800, 40));
    expect(rhythm.match, greaterThan(0.8));
  });

  test('one rep is not enough to lock on', () {
    final rhythm = PoseRhythm();
    feed(
      rhythm,
      swing(const Duration(milliseconds: 800)),
      to: const Duration(milliseconds: 1200),
    );

    expect(rhythm.isLocked, isFalse);
  });

  test('a body held still never locks on', () {
    final rhythm = PoseRhythm();
    feed(rhythm, (_) => 0, to: const Duration(seconds: 6));

    expect(rhythm.isLocked, isFalse);
  });

  test('drifting across the picture is not a rhythm', () {
    final rhythm = PoseRhythm();
    feed(
      rhythm,
      (time) => -0.3 + 0.1 * time.inMilliseconds / 1000,
      to: const Duration(seconds: 6),
    );

    expect(rhythm.isLocked, isFalse);
  });

  test('a slow, smooth movement is not mistaken for a short rep', () {
    // Like a slow squat: one rep takes longer than the longest looked for,
    // yet it still looks alike 0.4 s later.
    final rhythm = PoseRhythm();
    feed(
      rhythm,
      swing(const Duration(seconds: 6)),
      to: const Duration(seconds: 8),
    );

    expect(rhythm.isLocked, isFalse);
  });

  test('a change of tempo is followed', () {
    const fast = Duration(milliseconds: 800);
    const slow = Duration(milliseconds: 1200);
    const change = Duration(seconds: 6);
    final rhythm = PoseRhythm();
    // Both swings start a rep at the change, so the hand does not jump.
    feed(rhythm, swing(fast), to: change);
    feed(
      rhythm,
      (time) => swing(slow)(time - change),
      from: change + detectionEvery,
      to: change + const Duration(seconds: 6),
    );

    expect(rhythm.isLocked, isTrue);
    expect(rhythm.rep!.inMilliseconds, closeTo(1200, 60));
  });

  test('stopping lets the rhythm go', () {
    final rhythm = PoseRhythm();
    final stoppedAt = feed(
      rhythm,
      swing(const Duration(milliseconds: 800)),
      to: const Duration(seconds: 4),
    );
    expect(rhythm.isLocked, isTrue);

    feed(
      rhythm,
      (_) => 0,
      from: stoppedAt + detectionEvery,
      to: stoppedAt + const Duration(seconds: 6),
    );

    expect(rhythm.isLocked, isFalse);
    expect(rhythm.predict(body(0), stoppedAt, stoppedAt), isNull);
  });

  test('once locked, the rhythm takes over gradually', () {
    final rhythm = PoseRhythm();
    final movement = swing(const Duration(milliseconds: 800));
    var time = Duration.zero;
    while (!rhythm.isLocked) {
      rhythm.add(body(movement(time)), time);
      time += detectionEvery;
    }
    final lockedAt = time - detectionEvery;

    expect(rhythm.weightAt(lockedAt), 0);
    expect(
      rhythm.weightAt(lockedAt + const Duration(milliseconds: 150)),
      closeTo(0.5, 1e-9),
    );
    expect(rhythm.weightAt(lockedAt + const Duration(seconds: 1)), 1);
  });

  test('a turn is predicted from the previous rep, not overshot', () {
    const rep = Duration(milliseconds: 800);
    final movement = swing(rep);
    final rhythm = PoseRhythm();
    final latestAt = feed(
      rhythm,
      movement,
      to: const Duration(seconds: 4),
      jitter: 0,
    );
    const lead = Duration(milliseconds: 150);

    var worst = 0.0;
    var worstBySpeed = 0.0;
    // Every lead within one rep: across turns and the fast middle alike.
    for (var shift = Duration.zero; shift < rep; shift += detectionEvery) {
      final seenAt = latestAt - shift;
      final seen = body(movement(seenAt));
      final predicted = rhythm.predict(seen, seenAt, seenAt + lead)!;
      final truth = 0.5 + movement(seenAt + lead);
      worst = math.max(worst, (predicted[wrist.index].x - truth).abs());
      final speed =
          (movement(seenAt) - movement(seenAt - detectionEvery)) /
          (detectionEvery.inMicroseconds / Duration.microsecondsPerSecond);
      final bySpeed = 0.5 + movement(seenAt) + speed * 0.15;
      worstBySpeed = math.max(worstBySpeed, (bySpeed - truth).abs());
    }

    expect(worst, lessThan(0.01));
    expect(worst, lessThan(worstBySpeed / 4));
  });

  test('a prediction leads at most the lead cap', () {
    final rhythm = PoseRhythm();
    final movement = swing(const Duration(milliseconds: 800));
    final latestAt = feed(
      rhythm,
      movement,
      to: const Duration(seconds: 4),
      jitter: 0,
    );
    final seen = body(movement(latestAt));

    final capped = rhythm.predict(
      seen,
      latestAt,
      latestAt + const PoseRhythmConfig().maxLead,
    )!;
    final later = rhythm.predict(
      seen,
      latestAt,
      latestAt + const Duration(seconds: 2),
    )!;

    expect(later[wrist.index].x, capped[wrist.index].x);
  });

  test('clear forgets the rhythm', () {
    final rhythm = PoseRhythm();
    feed(
      rhythm,
      swing(const Duration(milliseconds: 800)),
      to: const Duration(seconds: 4),
    );

    rhythm.clear();

    expect(rhythm.isLocked, isFalse);
    expect(rhythm.rep, isNull);
    expect(rhythm.weightAt(const Duration(seconds: 5)), 0);
  });
}
