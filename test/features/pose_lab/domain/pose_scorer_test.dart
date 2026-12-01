import 'dart:math' as math;

import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose_lab/domain/pose_scorer.dart';
import 'package:agora_poc/features/pose_lab/domain/reference_track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const clipWidth = 1000;
  const clipHeight = 1000;
  const frameStep = Duration(milliseconds: 40);

  /// Every joint at ([x], [y]).
  BodyPose body(double x, {bool isSeen = true, double y = 0.5}) => BodyPose(
    imageWidth: 500,
    imageHeight: 500,
    points: [
      for (final _ in BodyLandmark.values)
        PosePoint(x: x, y: y, z: 0, visibility: isSeen ? 0.9 : 0.1),
    ],
  );

  /// The body moves right at 0.5 picture widths a second for 2 s.
  double realX(Duration at) => 0.2 + 0.5 * at.inMicroseconds / 1e6;

  final reference = ReferenceTrack([
    for (var i = 0; i <= 50; i++)
      ReferenceFrame(at: frameStep * i, pose: body(realX(frameStep * i))),
  ]);

  /// What a drawing shows over the clip, [delay] behind it.
  List<PoseScoreSample> drawnBehind(Duration delay) => [
    for (var ms = 300; ms <= 1700; ms += 16)
      PoseScoreSample(
        videoTime: Duration(milliseconds: ms),
        shown: body(realX(Duration(milliseconds: ms) - delay)),
      ),
  ];

  TrackingScore score(List<PoseScoreSample> samples) => const PoseScorer()
      .score(reference, samples, clipWidth: clipWidth, clipHeight: clipHeight)!;

  group('reference track', () {
    test("knows the clip's frame rate", () {
      // A frame every 40 ms.
      expect(reference.framesPerSecond, closeTo(25, 1e-9));
      expect(ReferenceTrack(const []).framesPerSecond, 0);
    });

    test('a joint between two frames is interpolated', () {
      final at = reference.positionOf(
        BodyLandmark.leftWrist,
        const Duration(milliseconds: 20),
      )!;

      expect(at.x, closeTo(realX(const Duration(milliseconds: 20)), 1e-9));
    });

    test('a joint the reference did not see has no position', () {
      final track = ReferenceTrack([
        ReferenceFrame(at: Duration.zero, pose: body(0.5, isSeen: false)),
        ReferenceFrame(at: frameStep, pose: body(0.5)),
      ]);

      expect(track.positionOf(BodyLandmark.leftWrist, frameStep ~/ 2), isNull);
    });

    test('says how much of the clip had a body', () {
      final track = ReferenceTrack([
        ReferenceFrame(at: Duration.zero, pose: body(0.5)),
        const ReferenceFrame(at: frameStep, pose: null),
      ]);

      expect(track.bodyFoundShare, 0.5);
    });
  });

  test('a drawing exactly on the body scores no error and no lag', () {
    final result = score(drawnBehind(Duration.zero));

    expect(result.handErrorPx, closeTo(0, 1e-6));
    expect(result.handsWithinTolerance, 1);
    expect(result.lagMs, 0);
  });

  test('a drawing 150 ms behind shows that lag and its error', () {
    final result = score(drawnBehind(const Duration(milliseconds: 150)));

    expect(result.lagMs, 150);
    // 0.5 widths/s × 0.15 s × 1000 px.
    expect(result.handErrorPx, closeTo(75, 1));
    expect(result.handsWithinTolerance, 0);
  });

  test('a drawing ahead of the video shows a negative lag', () {
    final result = score(drawnBehind(const Duration(milliseconds: -50)));

    expect(result.lagMs, -50);
  });

  group('angles', () {
    /// The left elbow bent [degrees] (forearm from straight up); every
    /// other joint on the shoulder, so no other angle can be measured.
    BodyPose bentArm(double degrees) {
      final radians = degrees * math.pi / 180;
      const shoulder = (x: 0.5, y: 0.3);
      const elbow = (x: 0.5, y: 0.5);
      final wrist = (
        x: elbow.x + 0.2 * math.sin(radians),
        y: elbow.y - 0.2 * math.cos(radians),
      );
      PosePoint at(({double x, double y}) p) =>
          PosePoint(x: p.x, y: p.y, z: 0, visibility: 0.9);
      return BodyPose(
        imageWidth: 500,
        imageHeight: 500,
        points: [
          for (final landmark in BodyLandmark.values)
            switch (landmark) {
              BodyLandmark.leftElbow => at(elbow),
              BodyLandmark.leftWrist => at(wrist),
              _ => at(shoulder),
            },
        ],
      );
    }

    final armReference = ReferenceTrack([
      for (var i = 0; i <= 50; i++)
        ReferenceFrame(at: frameStep * i, pose: bentArm(90)),
    ]);

    TrackingScore scoreArm(double drawnDegrees) => const PoseScorer().score(
      armReference,
      [
        for (var ms = 300; ms <= 1700; ms += 16)
          PoseScoreSample(
            videoTime: Duration(milliseconds: ms),
            shown: bentArm(drawnDegrees),
          ),
      ],
      clipWidth: clipWidth,
      clipHeight: clipHeight,
    )!;

    test('a drawing with the real angle scores no angle error', () {
      expect(scoreArm(90).angleErrorDeg, closeTo(0, 1e-6));
    });

    test('a drawing bent 10° more scores 10°', () {
      final result = scoreArm(100);

      expect(result.angleErrorDeg, closeTo(10, 1e-6));
      expect(result.angleErrorP95Deg, closeTo(10, 1e-6));
    });

    test('no angle to compare: no angle score', () {
      // Every joint on one spot: no angle can be measured.
      expect(score(drawnBehind(Duration.zero)).angleErrorDeg, isNull);
    });
  });

  group('timing check', () {
    /// Like [drawnBehind], starting late enough that the reference has the
    /// moment [delay] earlier.
    List<PoseScoreSample> drawnFrom(
      int startMs,
      Duration delay, {
      double dy = 0,
    }) => [
      for (var ms = startMs; ms <= 1700; ms += 16)
        PoseScoreSample(
          videoTime: Duration(milliseconds: ms),
          shown: body(realX(Duration(milliseconds: ms) - delay), y: 0.5 + dy),
        ),
    ];

    test('finds an offset far beyond the lag window', () {
      final result = score(drawnFrom(700, const Duration(milliseconds: 600)));
      final check = result.timingCheck!;

      // The plain score sees only a bad drawing at its widest lag.
      expect(result.lagMs, 400);
      expect(result.handsWithinTolerance, 0);
      // The check sees a good drawing at the wrong time.
      expect(check.bestShiftMs, 600);
      expect(check.handsWithinTolerance, 1);
      expect(check.handErrorPx, closeTo(0, 1e-6));
      expect(check.offsetXPx, closeTo(0, 1e-6));
      expect(check.offsetYPx, closeTo(0, 1e-6));
      // Every joint on one spot: no size to compare.
      expect(check.sizeRatio, isNull);
    });

    test('a drawing in the wrong place shows as an offset, not a shift', () {
      final check = score(drawnFrom(300, Duration.zero, dy: 0.03)).timingCheck!;

      expect(check.bestShiftMs, 0);
      expect(check.offsetXPx, closeTo(0, 1e-6));
      // 0.03 of a 1000-px-tall clip, below the body.
      expect(check.offsetYPx, closeTo(30, 1e-6));
    });

    test('a drawing at the wrong size shows as a size ratio', () {
      /// A still body with its joints spread around (0.5, 0.5).
      BodyPose spreadBody(double scale) => BodyPose(
        imageWidth: 500,
        imageHeight: 500,
        points: [
          for (final landmark in BodyLandmark.values)
            PosePoint(
              x: 0.5 + ((landmark.index % 5) - 2) * 0.02 * scale,
              y: 0.5 + ((landmark.index % 3) - 1) * 0.02 * scale,
              z: 0,
              visibility: 0.9,
            ),
        ],
      );
      final still = ReferenceTrack([
        for (var i = 0; i <= 50; i++)
          ReferenceFrame(at: frameStep * i, pose: spreadBody(1)),
      ]);

      final check = const PoseScorer()
          .score(
            still,
            [
              for (var ms = 300; ms <= 1700; ms += 16)
                PoseScoreSample(
                  videoTime: Duration(milliseconds: ms),
                  shown: spreadBody(2),
                ),
            ],
            clipWidth: clipWidth,
            clipHeight: clipHeight,
          )!
          .timingCheck!;

      expect(check.sizeRatio, closeTo(2, 1e-6));
      // A still body matches equally at every shift: no shift is claimed.
      expect(check.bestShiftMs, 0);
    });
  });

  test('nothing drawn: nothing to score', () {
    final result = const PoseScorer().score(
      reference,
      [const PoseScoreSample(videoTime: Duration.zero, shown: null)],
      clipWidth: clipWidth,
      clipHeight: clipHeight,
    );

    expect(result, isNull);
  });
}
