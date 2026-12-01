import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_message_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  BodyPose poseWith(PosePoint point) => BodyPose(
    imageWidth: 180,
    imageHeight: 320,
    points: [for (final _ in BodyLandmark.values) point],
  );

  test('round trip keeps positions to a thousandth, drops depth', () {
    final message = PoseMessageMapper.toMessage(
      poseWith(const PosePoint(x: 0.1234, y: 0.8766, z: 0.3, visibility: 0.91)),
    );
    final back = PoseMessageMapper.fromMessage(message)!;

    expect(back.imageWidth, 180);
    expect(back.imageHeight, 320);
    final point = back[BodyLandmark.leftKnee];
    expect(point.x, closeTo(0.123, 0.0005));
    expect(point.y, closeTo(0.877, 0.0005));
    expect(point.visibility, closeTo(0.91, 0.005));
    expect(point.z, 0);
  });

  test('joints far outside the frame are clamped, not sent as-is', () {
    final message = PoseMessageMapper.toMessage(
      poseWith(const PosePoint(x: -9, y: 9, z: 0, visibility: 2)),
    );
    final back = PoseMessageMapper.fromMessage(message)!;

    expect(back[BodyLandmark.nose].x, -0.5);
    expect(back[BodyLandmark.nose].y, 1.5);
    expect(back[BodyLandmark.nose].visibility, 1.0);
  });

  test('the age travels with the pose', () {
    final message = PoseMessageMapper.toMessage(
      poseWith(const PosePoint(x: 0.5, y: 0.5, z: 0, visibility: 0.9)),
      ageMs: 90,
    );

    expect(message.ageMs, 90);
  });

  test('a cleared message means no body', () {
    expect(PoseMessageMapper.fromMessage(PoseMessageMapper.cleared), isNull);
  });
}
