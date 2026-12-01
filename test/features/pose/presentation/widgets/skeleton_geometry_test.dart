import 'dart:math' as math;

import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/presentation/widgets/skeleton_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('arms and legs are limbs; torso and feet are not', () {
    expect(
      limbBones.contains((BodyLandmark.leftKnee, BodyLandmark.leftAnkle)),
      isTrue,
    );
    expect(
      limbBones.contains((BodyLandmark.leftShoulder, BodyLandmark.leftHip)),
      isFalse,
    );
    expect(
      limbBones.contains((BodyLandmark.leftAnkle, BodyLandmark.leftHeel)),
      isFalse,
    );
    // Every limb is a drawn bone.
    expect(BodyPose.skeleton.toSet().containsAll(limbBones), isTrue);
  });

  group('angle label', () {
    test('sits opposite the bend', () {
      // A right angle opening up and to the right: the label goes down-left.
      final centre = angleLabelCentre(
        const Offset(100, 0),
        const Offset(100, 100),
        const Offset(200, 100),
        distance: 10,
        middleX: 0,
      );

      expect(centre.dx, closeTo(100 - 10 / math.sqrt2, 1e-9));
      expect(centre.dy, closeTo(100 + 10 / math.sqrt2, 1e-9));
    });

    test('a straight limb right of the middle has its label to the right', () {
      final centre = angleLabelCentre(
        const Offset(150, 0),
        const Offset(150, 100),
        const Offset(150, 200),
        distance: 10,
        middleX: 100,
      );

      expect(centre, const Offset(160, 100));
    });

    test('a straight limb left of the middle has its label to the left', () {
      final centre = angleLabelCentre(
        const Offset(50, 0),
        const Offset(50, 100),
        const Offset(50, 200),
        distance: 10,
        middleX: 100,
      );

      expect(centre, const Offset(40, 100));
    });
  });

  group('arc', () {
    test('sweeps the short way between the two bones', () {
      // Bones to the right (0) and straight down (π/2 on canvas).
      final arc = arcBetween(
        const Offset(10, 0),
        Offset.zero,
        const Offset(0, 10),
      );

      expect(arc.start, closeTo(0, 1e-9));
      expect(arc.sweep, closeTo(math.pi / 2, 1e-9));
    });

    test('never sweeps more than half a turn', () {
      // From just above the left to just below it: 20°, not 340°.
      final above = Offset(
        -math.cos(10 * math.pi / 180),
        -math.sin(10 * math.pi / 180),
      );
      final below = Offset(above.dx, -above.dy);
      final arc = arcBetween(above, Offset.zero, below);

      expect(arc.sweep.abs(), closeTo(20 * math.pi / 180, 1e-9));
    });
  });
}
