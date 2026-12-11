import 'package:agora_poc/features/call/domain/call_engine.dart';
import 'package:agora_poc/features/call/domain/call_message.dart';
import 'package:agora_poc/features/call/domain/call_session.dart';
import 'package:agora_poc/features/call/presentation/controllers/call_controller.dart';
import 'package:agora_poc/features/call/presentation/providers/call_providers.dart';
import 'package:agora_poc/features/pose/domain/pose_detector.dart';
import 'package:agora_poc/features/pose/presentation/controllers/pose_tracking_state.dart';
import 'package:agora_poc/features/pose/presentation/providers/pose_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/call_fakes.dart';
import '../../../../support/pose_fakes.dart';

void main() {
  const patientUid = 5;
  const otherPatientUid = 6;

  late CallTestHarness h;
  late FakeFrameSource frames;
  late FakeDetector detector;

  PoseTrackingState tracked() => h.container.read(trackedPoseProvider);
  CallController call() => h.container.read(callControllerProvider.notifier);

  /// Model loads and frame reads are a few microtasks deep.
  Future<void> settleAll() async {
    for (var i = 0; i < 5; i++) {
      await settle();
    }
  }

  void setUpWith(FakeDetector fake) {
    frames = FakeFrameSource();
    detector = fake;
    h = CallTestHarness(
      extraOverrides: [
        remoteVideoFrameSourceProvider.overrideWithValue(frames),
        poseDetectorFactoryProvider.overrideWithValue((processor, model) {
          detector.requested.add(processor);
          detector.requestedModels.add(model);
          return detector;
        }),
      ],
    );
    h.keepAlive(callControllerProvider);
    h.keepAlive(trackedPoseProvider);
    // Effectively no rate limit, so tests control timing with their frames.
    h.container
        .read(poseSettingsProvider.notifier)
        .setMaxDetectionsPerSecond(Duration.microsecondsPerSecond);
  }

  Future<void> joinAsDoctorWithPatients() async {
    await call().join(testSession(role: ParticipantRole.host));
    h.engine.emit(const CallJoined(localUid: myUid, elapsedMs: 100));
    for (final uid in [patientUid, otherPatientUid]) {
      h.engine
        ..emit(RemoteUserJoined(uid))
        ..emitMessage(
          uid,
          const PresenceMessage(
            name: 'Patient',
            role: ParticipantRole.guest,
            isHandRaised: false,
          ),
        );
    }
    await settle();
  }

  test('off until the doctor picks someone', () async {
    setUpWith(FakeDetector());
    await joinAsDoctorWithPatients();

    expect(tracked().status, PoseTrackingStatus.off);
    expect(frames.controller, isNull);
    expect(detector.opens, 0);
  });

  test('picking a patient reads their video and finds their body', () async {
    setUpWith(FakeDetector()..nextPose = standingPose());
    await joinAsDoctorWithPatients();

    call().trackMovement(patientUid);
    await settleAll();
    frames.emit();
    await settleAll();

    expect(frames.remoteUid, patientUid);
    expect(tracked().status, PoseTrackingStatus.on);
    expect(tracked().pose, isNotNull);
  });

  test('picking someone else switches to their video', () async {
    setUpWith(FakeDetector());
    await joinAsDoctorWithPatients();
    call().trackMovement(patientUid);
    await settleAll();
    final first = frames.controller;

    call().trackMovement(otherPatientUid);
    await settleAll();

    expect(first?.hasListener, isFalse);
    expect(frames.remoteUid, otherPatientUid);
    expect(tracked().status, PoseTrackingStatus.on);
  });

  test('stopping frees the video feed and the model', () async {
    setUpWith(FakeDetector());
    await joinAsDoctorWithPatients();
    call().trackMovement(patientUid);
    await settleAll();

    call().trackMovement(null);
    await settleAll();

    expect(tracked().status, PoseTrackingStatus.off);
    expect(frames.isListening, isFalse);
    expect(detector.closes, 1);
  });

  test('the tracked patient leaving stops it', () async {
    setUpWith(FakeDetector());
    await joinAsDoctorWithPatients();
    call().trackMovement(patientUid);
    await settleAll();

    h.engine.emit(const RemoteUserLeft(uid: patientUid, reason: 'quit'));
    await settleAll();

    expect(tracked().status, PoseTrackingStatus.off);
    expect(frames.isListening, isFalse);
  });

  test('the call ending stops it', () async {
    setUpWith(FakeDetector());
    await joinAsDoctorWithPatients();
    call().trackMovement(patientUid);
    await settleAll();

    await call().leave();
    await settleAll();

    expect(tracked().status, PoseTrackingStatus.off);
    expect(detector.closes, 1);
  });

  test('a phone that cannot run the model says so', () async {
    setUpWith(FakeDetector(isSupported: false));
    await joinAsDoctorWithPatients();

    call().trackMovement(patientUid);
    await settleAll();

    expect(tracked().status, PoseTrackingStatus.unsupported);
    expect(frames.controller, isNull);
  });

  test('GPU first; falls back to the CPU', () async {
    setUpWith(FakeDetector(failingProcessors: {PoseProcessor.gpu}));
    await joinAsDoctorWithPatients();

    call().trackMovement(patientUid);
    await settleAll();

    expect(tracked().status, PoseTrackingStatus.on);
    expect(tracked().processor, PoseProcessor.cpu);
  });
}
