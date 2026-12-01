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

  Map<int, TimedPose> poses() => h.container.read(remotePoseProvider);
  var now = const Duration(seconds: 10);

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
        poseClockProvider.overrideWithValue(() => now),
      ],
    );
    h.keepAlive(remotePoseProvider);
  });

  Future<void> receive(BodyPose? body, {int ageMs = 0}) async {
    h.engine.emitMessage(
      patientUid,
      body == null
          ? PoseMessageMapper.cleared
          : PoseMessageMapper.toMessage(body, ageMs: ageMs),
    );
    await settle();
  }

  test('a received pose is kept for that person', () async {
    await receive(pose);

    expect(poses().keys, [patientUid]);
    expect(poses()[patientUid]!.pose.imageHeight, 320);
  });

  test('timed by when their camera saw it, not when it arrived', () async {
    now = const Duration(seconds: 10);
    await receive(pose, ageMs: 120);

    expect(
      poses()[patientUid]!.takenAt,
      const Duration(seconds: 10) - const Duration(milliseconds: 120),
    );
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
