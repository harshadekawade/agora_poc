import 'dart:math' as math;

import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_motion.dart';
import 'package:agora_poc/features/pose/domain/pose_rhythm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const step = Duration(milliseconds: 100);
  const wrist = BodyLandmark.rightWrist;

  /// Every joint at ([x], 0.5); the right wrist hidden when [isWristSeen]
  /// is false.
  BodyPose body(double x, {bool isWristSeen = true}) => BodyPose(
    imageWidth: 180,
    imageHeight: 320,
    points: [
      for (final landmark in BodyLandmark.values)
        PosePoint(
          x: x,
          y: 0.5,
          z: 0,
          visibility: landmark == wrist && !isWristSeen ? 0.1 : 0.9,
        ),
    ],
  );

  Duration at(int steps) => step * steps;

  /// Feeds x values one [step] apart, starting at time 0.
  PoseMotion fed(List<double> xs) {
    final motion = PoseMotion();
    for (var i = 0; i < xs.length; i++) {
      motion.add(TimedPose(body(xs[i]), at(i)));
    }
    return motion;
  }

  double xOf(BodyPose? pose) => pose![wrist].x;

  test('nothing to show before the first body', () {
    expect(PoseMotion().at(Duration.zero), isNull);
  });

  test('the first body is drawn where it was seen', () {
    final motion = fed([0.4]);

    expect(xOf(motion.at(Duration.zero)), 0.4);
  });

  test('a body held still: jitter is reduced', () {
    final xs = [for (var i = 0; i < 20; i++) i.isEven ? 0.50 : 0.51];
    final motion = PoseMotion();
    final shown = <double>[];
    for (var i = 0; i < xs.length; i++) {
      motion.add(TimedPose(body(xs[i]), at(i)));
      shown.add(xOf(motion.at(at(i))));
    }
    final tail = shown.skip(10);
    final spread =
        tail.reduce((a, b) => a > b ? a : b) -
        tail.reduce((a, b) => a < b ? a : b);

    expect(spread, lessThan(0.01));
  });

  test('a moving hand is drawn ahead of its last frame, near where it is '
      'now', () {
    // 0.1 picture widths per second.
    final motion = fed([for (var i = 0; i < 12; i++) 0.3 + i * 0.01]);
    final lastFrame = at(11);
    final asSeen = xOf(motion.at(lastFrame));
    final now = xOf(motion.at(lastFrame + step));

    expect(now, greaterThan(asSeen));
    // Where the hand really is 100 ms later: 0.41 + 0.01.
    expect(now, closeTo(0.42, 0.01));
  });

  test('prediction stops at the lead cap', () {
    final motion = fed([for (var i = 0; i < 12; i++) 0.3 + i * 0.01]);
    const cap = PoseMotionConfig();

    expect(
      xOf(motion.at(at(11) + const Duration(seconds: 2))),
      xOf(motion.at(at(11) + cap.maxLead)),
    );
  });

  test('a fast move is predicted no further than the shift cap', () {
    // 2 picture widths per second.
    final motion = fed([for (var i = 0; i < 6; i++) 0.1 + i * 0.2]);
    final asSeen = xOf(motion.at(at(5)));

    expect(
      xOf(motion.at(at(5) + const Duration(seconds: 1))) - asSeen,
      lessThanOrEqualTo(const PoseMotionConfig().maxShift + 1e-9),
    );
  });

  test('a hand that turns back is not pushed past the turn', () {
    final motion = fed([0.30, 0.34, 0.38, 0.42, 0.40]);
    final asSeen = xOf(motion.at(at(4)));

    expect(xOf(motion.at(at(4) + step)), lessThanOrEqualTo(asSeen));
  });

  group('with a turn cool-down', () {
    const cooldown = Duration(milliseconds: 400);

    PoseMotion fedAdaptive(List<double> xs) {
      final motion = PoseMotion(
        config: const PoseMotionConfig(turnCooldown: cooldown),
      );
      for (var i = 0; i < xs.length; i++) {
        motion.add(TimedPose(body(xs[i]), at(i)));
      }
      return motion;
    }

    test('steady movement is predicted as usual', () {
      final xs = [for (var i = 0; i < 12; i++) 0.3 + i * 0.01];
      final adaptive = fedAdaptive(xs);
      final plain = fed(xs);

      expect(
        xOf(adaptive.at(at(11) + step)),
        closeTo(xOf(plain.at(at(11) + step)), 1e-9),
      );
    });

    test('just after a turn, prediction is held back, then eases in', () {
      // Right, then back left from the 5th frame on.
      final motion = fedAdaptive([0.30, 0.34, 0.38, 0.42, 0.40, 0.36, 0.32]);
      final asSeen = xOf(motion.at(at(6)));
      final soon = asSeen - xOf(motion.at(at(6) + step));

      // Turned at frame 4, 200 ms before frame 6: part of the cool-down, so
      // less than the push without one.
      final plain = PoseMotion();
      final xs = [0.30, 0.34, 0.38, 0.42, 0.40, 0.36, 0.32];
      for (var i = 0; i < xs.length; i++) {
        plain.add(TimedPose(body(xs[i]), at(i)));
      }
      final plainPush = xOf(plain.at(at(6))) - xOf(plain.at(at(6) + step));
      expect(soon, greaterThan(0));
      expect(soon, lessThan(plainPush));
    });
  });

  /// Feeds x values one [step] apart into a motion with [config].
  PoseMotion fedWith(PoseMotionConfig config, List<double> xs) {
    final motion = PoseMotion(config: config);
    for (var i = 0; i < xs.length; i++) {
      motion.add(TimedPose(body(xs[i]), at(i)));
    }
    return motion;
  }

  group('braking when slowing', () {
    const braking = PoseMotionConfig(brakeWhenSlowing: true);

    test('steady movement is predicted as usual', () {
      final xs = [for (var i = 0; i < 12; i++) 0.3 + i * 0.01];

      expect(
        xOf(fedWith(braking, xs).at(at(11) + step)),
        closeTo(xOf(fed(xs).at(at(11) + step)), 1e-6),
      );
    });

    test('a hand slowing into a turn is predicted less far, but still '
        'forward', () {
      // Moving right, slowing down every frame.
      final xs = [0.20, 0.28, 0.35, 0.41, 0.46, 0.50, 0.53, 0.55];
      final braked = fedWith(braking, xs);
      final plain = fed(xs);
      final asSeen = xOf(braked.at(at(7)));
      final brakedAhead = xOf(braked.at(at(7) + step));

      expect(brakedAhead, greaterThanOrEqualTo(asSeen));
      expect(brakedAhead, lessThan(xOf(plain.at(at(7) + step))));
    });
  });

  group('capped at the recent range', () {
    PoseMotionConfig capped(Duration window) =>
        PoseMotionConfig(rangeWindow: window, rangeMargin: 0);

    // Right to 0.42, back to 0.30, then right again fast.
    const xs = [0.30, 0.36, 0.42, 0.36, 0.30, 0.36, 0.40];

    test('a hand is not predicted past where it recently reached', () {
      final rangeCapped = xOf(
        fedWith(capped(const Duration(seconds: 2)), xs).at(at(6) + step),
      );
      final plain = xOf(fed(xs).at(at(6) + step));

      expect(plain, greaterThan(0.42));
      expect(rangeCapped, lessThanOrEqualTo(0.42));
      expect(rangeCapped, lessThan(plain));
    });

    test('inside its range a hand is predicted as usual', () {
      final wide = PoseMotionConfig(
        rangeWindow: const Duration(seconds: 2),
        rangeMargin: 1,
      );

      expect(
        xOf(fedWith(wide, xs).at(at(6) + step)),
        closeTo(xOf(fed(xs).at(at(6) + step)), 1e-9),
      );
    });

    test('only the recent window counts', () {
      // Only the last three frames (0.30, 0.36, 0.40) are in a 250 ms
      // window, so the hand cannot be shown past the newest one.
      final motion = fedWith(capped(const Duration(milliseconds: 250)), xs);

      expect(
        xOf(motion.at(at(6) + step)),
        closeTo(xOf(motion.at(at(6))), 1e-9),
      );
    });
  });

  group('following a rhythm', () {
    const rhythmic = PoseMotionConfig(rhythm: PoseRhythmConfig());
    const detectionEvery = Duration(milliseconds: 75);
    const lead = Duration(milliseconds: 150);

    /// A hand swinging 0.15 either side, one rep every 800 ms.
    double swing(Duration time) =>
        0.5 + 0.15 * math.sin(2 * math.pi * time.inMilliseconds / 800);

    /// Average distance from the hand, [lead] after each detection once
    /// the movement has gone on for 3 s.
    double averageError(PoseMotionConfig config) {
      final motion = PoseMotion(config: config);
      var total = 0.0;
      var count = 0;
      for (
        var time = Duration.zero;
        time < const Duration(seconds: 8);
        time += detectionEvery
      ) {
        motion.add(TimedPose(body(swing(time)), time));
        if (time < const Duration(seconds: 3)) continue;
        total += (xOf(motion.at(time + lead)) - swing(time + lead)).abs();
        count++;
      }
      return total / count;
    }

    test('a repeated movement is drawn closer than by speed alone', () {
      final byRhythm = averageError(rhythmic);
      final bySpeed = averageError(const PoseMotionConfig());

      expect(byRhythm, lessThan(bySpeed / 2));
    });

    test('a repeated movement is followed, at its rep length', () {
      final motion = PoseMotion(config: rhythmic);
      for (var i = 0; i < 60; i++) {
        motion.add(
          TimedPose(body(swing(detectionEvery * i)), detectionEvery * i),
        );
      }

      expect(motion.isFollowingRhythm, isTrue);
      expect(motion.rhythmRep!.inMilliseconds, closeTo(800, 40));
    });

    test('a lost body lets the rhythm go', () {
      final motion = PoseMotion(config: rhythmic);
      for (var i = 0; i < 60; i++) {
        motion.add(
          TimedPose(body(swing(detectionEvery * i)), detectionEvery * i),
        );
      }

      motion.markLost(detectionEvery * 60);

      expect(motion.isFollowingRhythm, isFalse);
    });

    test('off by default', () {
      final motion = fed([
        for (var i = 0; i < 60; i++) swing(detectionEvery * i),
      ]);

      expect(motion.isFollowingRhythm, isFalse);
      expect(motion.rhythmRep, isNull);
    });
  });

  test('a hand lost for a frame is held where last seen, then let go', () {
    final motion = fed([0.4, 0.4, 0.4]);
    final seen = xOf(motion.at(at(2)));

    motion.add(TimedPose(body(0.4, isWristSeen: false), at(3)));
    final held = motion.at(at(3))![wrist];
    expect(held.isVisible, isTrue);
    expect(held.x, seen);

    const hold = PoseMotionConfig();
    final later = at(3) + hold.holdFor + step;
    motion.add(TimedPose(body(0.4, isWristSeen: false), later));
    expect(motion.at(later)![wrist].isVisible, isFalse);
  });

  test('a body lost for a moment is held, then hidden', () {
    final motion = fed([0.4, 0.4]);
    const hold = PoseMotionConfig();

    motion.markLost(at(2));

    expect(motion.at(at(2) + hold.holdFor ~/ 2), isNotNull);
    expect(motion.at(at(2) + hold.holdFor + step), isNull);
  });

  test('a body found again after being lost is shown at once', () {
    final motion = fed([0.4]);
    motion.markLost(at(1));
    motion.add(TimedPose(body(0.6), at(10)));

    expect(motion.at(at(10)), isNotNull);
  });

  test('an older pose arriving late is ignored', () {
    final motion = fed([0.4, 0.5]);
    final before = xOf(motion.at(at(1)));

    motion.add(TimedPose(body(0.9), at(0)));

    expect(xOf(motion.at(at(1))), before);
  });

  test('clear forgets everything', () {
    final motion = fed([0.4, 0.5])..clear();

    expect(motion.at(at(1)), isNull);
  });
}
