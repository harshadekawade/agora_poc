import 'package:agora_poc/features/call/domain/call_engine.dart';
import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_message_mapper.dart';
import 'package:agora_poc/features/pose/presentation/providers/pose_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/call_fakes.dart';

void main() {
  const staleAfter = Duration(milliseconds: 30);
  const patientUid = 5;
  late CallTestHarness h;

  Map<int, BodyPose> poses() => h.container.read(remotePoseProvider);

  final pose = BodyPose(
    imageWidth: 180,
    imageHeight: 320,
    points: [
      for (final _ in BodyLandmark.values)
        const PosePoint(x: 0.5, y: 0.5, z: 0, visibility: 0.9),
    ],
  );

  setUp(() {
    h = CallTestHarness(
      extraOverrides: [
        remotePoseStaleAfterProvider.overrideWithValue(staleAfter),
      ],
    );
    h.keepAlive(remotePoseProvider);
  });

  Future<void> receive(BodyPose? body) async {
    h.engine.emitMessage(
      patientUid,
      body == null
          ? PoseMessageMapper.cleared
          : PoseMessageMapper.toMessage(body),
    );
    await settle();
  }

  test('a received pose is kept for that person', () async {
    await receive(pose);

    expect(poses().keys, [patientUid]);
    expect(poses()[patientUid]!.imageHeight, 320);
  });

  test('a cleared pose removes their skeleton at once', () async {
    await receive(pose);
    await receive(null);

    expect(poses(), isEmpty);
  });

  test('a pose that stops arriving is hidden (no frozen skeleton)', () async {
    await receive(pose);
    await Future<void>.delayed(staleAfter * 2);

    expect(poses(), isEmpty);
  });

  test('someone leaving removes their skeleton', () async {
    await receive(pose);
    h.engine.emit(const RemoteUserLeft(uid: patientUid, reason: 'quit'));
    await settle();

    expect(poses(), isEmpty);
  });
}
