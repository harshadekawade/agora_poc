import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/joint_angles.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// A pose with the left arm at the given points; every other joint at
  /// the shoulder, so no other angle can be measured.
  BodyPose arm({
    required PicturePoint shoulder,
    required PicturePoint elbow,
    required PicturePoint wrist,
    int width = 100,
    int height = 100,
    bool isWristSeen = true,
  }) {
    PosePoint at(PicturePoint p, {bool isSeen = true}) =>
        PosePoint(x: p.x, y: p.y, z: 0, visibility: isSeen ? 0.9 : 0.1);
    return BodyPose(
      imageWidth: width,
      imageHeight: height,
      points: [
        for (final landmark in BodyLandmark.values)
          switch (landmark) {
            BodyLandmark.leftElbow => at(elbow),
            BodyLandmark.leftWrist => at(wrist, isSeen: isWristSeen),
            _ => at(shoulder),
          },
      ],
    );
  }

  test('a right angle measures 90°', () {
    final pose = arm(
      shoulder: (x: 0.5, y: 0.3),
      elbow: (x: 0.5, y: 0.5),
      wrist: (x: 0.7, y: 0.5),
    );

    expect(BodyAngle.leftElbow.degreesIn(pose), closeTo(90, 1e-9));
  });

  test('a straight arm measures 180°', () {
    final pose = arm(
      shoulder: (x: 0.5, y: 0.3),
      elbow: (x: 0.5, y: 0.5),
      wrist: (x: 0.5, y: 0.7),
    );

    expect(BodyAngle.leftElbow.degreesIn(pose), closeTo(180, 1e-9));
  });

  test('the picture shape is taken into account', () {
    // Equal steps in 0–1, but the picture is twice as tall as wide: the
    // forearm really is atan(20 px / 40 px) ≈ 26.6° from the upper arm,
    // not 45°.
    final pose = arm(
      shoulder: (x: 0.5, y: 0.3),
      elbow: (x: 0.5, y: 0.5),
      wrist: (x: 0.7, y: 0.3),
      width: 100,
      height: 200,
    );

    expect(BodyAngle.leftElbow.degreesIn(pose), closeTo(26.565, 0.01));
  });

  test('no angle when a joint is not visible', () {
    final pose = arm(
      shoulder: (x: 0.5, y: 0.3),
      elbow: (x: 0.5, y: 0.5),
      wrist: (x: 0.7, y: 0.5),
      isWristSeen: false,
    );

    expect(BodyAngle.leftElbow.degreesIn(pose), isNull);
  });

  test('no angle when two joints coincide', () {
    final pose = arm(
      shoulder: (x: 0.5, y: 0.3),
      elbow: (x: 0.5, y: 0.5),
      wrist: (x: 0.7, y: 0.5),
    );

    // Its hip sits on its shoulder.
    expect(BodyAngle.leftShoulder.degreesIn(pose), isNull);
  });
}
