import 'package:agora_poc/core/theme/poc_theme.dart';
import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/presentation/widgets/skeleton_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// A standing body; the left arm half-seen (unsure), the right ankle
  /// hidden.
  BodyPose standing() {
    PosePoint at(double x, double y, [double visibility = 0.95]) =>
        PosePoint(x: x, y: y, z: 0, visibility: visibility);
    final points = {
      BodyLandmark.leftShoulder: at(0.6, 0.3),
      BodyLandmark.rightShoulder: at(0.4, 0.3),
      BodyLandmark.leftElbow: at(0.7, 0.4, 0.6),
      BodyLandmark.rightElbow: at(0.3, 0.4),
      BodyLandmark.leftWrist: at(0.7, 0.5, 0.6),
      BodyLandmark.rightWrist: at(0.3, 0.5),
      BodyLandmark.leftHip: at(0.55, 0.55),
      BodyLandmark.rightHip: at(0.45, 0.55),
      BodyLandmark.leftKnee: at(0.56, 0.7),
      BodyLandmark.rightKnee: at(0.44, 0.7),
      BodyLandmark.leftAnkle: at(0.56, 0.85),
      BodyLandmark.rightAnkle: at(0.44, 0.85, 0.1),
    };
    return BodyPose(
      imageWidth: 360,
      imageHeight: 640,
      points: [
        for (final landmark in BodyLandmark.values)
          points[landmark] ?? at(0.5, 0.2, 0.1),
      ],
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required bool areAnglesShown,
    bool isMirrored = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: PocTheme.dark(),
      home: SizedBox(
        width: 360,
        height: 640,
        child: SkeletonView(
          sample: TimedPose(standing(), Duration.zero),
          clock: () => Duration.zero,
          isMirrored: isMirrored,
          isSmoothed: false,
          areAnglesShown: areAnglesShown,
        ),
      ),
    ),
  );

  testWidgets('draws a body with unsure and hidden joints', (tester) async {
    await pump(tester, areAnglesShown: false);

    expect(tester.takeException(), isNull);
    expect(find.byType(SkeletonView), findsOneWidget);
  });

  testWidgets('draws the angle labels, mirrored too', (tester) async {
    await pump(tester, areAnglesShown: true, isMirrored: true);

    expect(tester.takeException(), isNull);
  });
}
