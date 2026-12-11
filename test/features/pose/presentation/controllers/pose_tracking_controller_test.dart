import 'dart:async';

import 'package:agora_poc/features/call/domain/call_engine.dart';
import 'package:agora_poc/features/call/domain/call_message.dart';
import 'package:agora_poc/features/call/presentation/providers/call_providers.dart';
import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_detector.dart';
import 'package:agora_poc/features/pose/presentation/controllers/pose_tracking_state.dart';
import 'package:agora_poc/features/pose/presentation/providers/pose_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/call_fakes.dart';
import '../../../../support/pose_fakes.dart';

void main() {
  late CallTestHarness h;
  late FakeFrameSource frames;
  late FakeDetector detector;

  PoseTrackingState state() => h.container.read(poseTrackingControllerProvider);
  Future<void> toggle() =>
      h.container.read(poseTrackingControllerProvider.notifier).toggle();

  void setUpWith(FakeDetector fake) {
    frames = FakeFrameSource();
    detector = fake;
    h = CallTestHarness(
      extraOverrides: [
        cameraFrameSourceProvider.overrideWithValue(frames),
        poseDetectorFactoryProvider.overrideWithValue((processor, model) {
          detector.requested.add(processor);
          detector.requestedModels.add(model);
          return detector;
        }),
      ],
    );
    h.keepAlive(poseTrackingControllerProvider);
    // Effectively no rate limit, so tests control timing with their frames.
    h.container
        .read(poseSettingsProvider.notifier)
        .setMaxDetectionsPerSecond(Duration.microsecondsPerSecond);
  }

  Future<void> joinCall() async {
    h.keepAlive(callControllerProvider);
    await h.container.read(callControllerProvider.notifier).join(testSession());
    h.engine.emit(const CallJoined(localUid: myUid, elapsedMs: 100));
    await settle();
  }

  test('unsupported platform: says so and never touches the camera', () async {
    setUpWith(FakeDetector(isSupported: false));

    await toggle();

    expect(state().status, PoseTrackingStatus.unsupported);
    expect(detector.opens, 0);
    expect(frames.controller, isNull);
  });

  test('on: loads the model, then reads camera frames', () async {
    setUpWith(FakeDetector()..nextPose = standingPose());

    await toggle();
    frames.emit();
    await settle();
    await settle();

    expect(state().status, PoseTrackingStatus.on);
    expect(detector.opens, 1);
    expect(state().pose, isNotNull);
  });

  test('the feed keeps flowing while the model runs', () async {
    // Restarting the feed after each detection cost 10–30 ms a cycle.
    setUpWith(FakeDetector()..gate = Completer<void>());

    await toggle();
    frames.emit();
    await settle();
    expect(frames.isListening, isTrue);
    expect(frames.isPaused, isFalse);
  });

  test('our camera is sent smoother while pose tracking runs', () async {
    setUpWith(FakeDetector());
    await joinCall();

    await toggle();
    await settle();
    expect(h.engine.calls.last, 'videoQuality:standard:motion');

    await toggle();
    await settle();
    expect(h.engine.calls.last, 'videoQuality:standard');
  });

  test('a slow model reads only the newest frame, never a queue', () async {
    setUpWith(FakeDetector()..gate = Completer<void>());

    await toggle();
    frames
      ..emit()
      ..emit()
      ..emit();
    await settle();
    expect(detector.detections, 1);

    detector.gate!.complete();
    await settle();
    await settle();
    // The two frames that came meanwhile make one detection, not two.
    expect(detector.detections, 2);
  });

  test('off: stops the camera feed and frees the model', () async {
    setUpWith(FakeDetector());

    await toggle();
    expect(frames.isListening, isTrue);

    await toggle();
    expect(state().status, PoseTrackingStatus.off);
    expect(frames.isListening, isFalse);
    expect(detector.closes, 1);
  });

  test('turns itself off when the call ends', () async {
    setUpWith(FakeDetector());
    await joinCall();
    await toggle();

    await h.container.read(callControllerProvider.notifier).leave();
    await settle();

    expect(state().status, PoseTrackingStatus.off);
    expect(detector.closes, 1);
  });

  test('GPU first; falls back to CPU when the GPU cannot run it', () async {
    setUpWith(FakeDetector(failingProcessors: {PoseProcessor.gpu}));

    await toggle();

    // (The first request is only the platform-support check.)
    expect(detector.requested.skip(1), [PoseProcessor.gpu, PoseProcessor.cpu]);
    expect(state().status, PoseTrackingStatus.on);
    expect(state().processor, PoseProcessor.cpu);
  });

  test('neither processor works: reports failure', () async {
    setUpWith(
      FakeDetector(failingProcessors: {PoseProcessor.gpu, PoseProcessor.cpu}),
    );

    await toggle();

    expect(state().status, PoseTrackingStatus.failed);
    expect(frames.controller, isNull);
  });

  test('changing the processor while on restarts with it', () async {
    setUpWith(FakeDetector());
    await toggle();
    expect(state().processor, PoseProcessor.gpu);

    h.container
        .read(poseSettingsProvider.notifier)
        .setProcessor(PoseProcessor.cpu);
    await settle();
    await settle();

    expect(detector.requested.last, PoseProcessor.cpu);
    expect(state().status, PoseTrackingStatus.on);
    expect(state().processor, PoseProcessor.cpu);
  });

  test('loads the lite model by default', () async {
    setUpWith(FakeDetector());
    await toggle();

    expect(detector.requestedModels.last, PoseModel.lite);
    expect(state().model, PoseModel.lite);
  });

  test('changing the model while on restarts with it', () async {
    setUpWith(FakeDetector());
    await toggle();

    h.container.read(poseSettingsProvider.notifier).setModel(PoseModel.heavy);
    await settle();
    await settle();

    expect(detector.closes, 1);
    expect(detector.requestedModels.last, PoseModel.heavy);
    expect(state().status, PoseTrackingStatus.on);
    expect(state().model, PoseModel.heavy);
  });

  test('switching smoothing only changes the drawing: the model keeps '
      'running', () async {
    setUpWith(FakeDetector());
    await toggle();

    h.container.read(poseSettingsProvider.notifier).setSmoothed(false);
    await settle();
    await settle();

    expect(detector.opens, 1);
    expect(detector.closes, 0);
    expect(state().status, PoseTrackingStatus.on);
  });

  test('angles are off by default; showing them keeps the model '
      'running', () async {
    setUpWith(FakeDetector());
    await toggle();
    expect(h.container.read(poseSettingsProvider).areAnglesShown, isFalse);

    h.container.read(poseSettingsProvider.notifier).setAnglesShown(true);
    await settle();
    await settle();

    expect(h.container.read(poseSettingsProvider).areAnglesShown, isTrue);
    expect(detector.opens, 1);
    expect(detector.closes, 0);
    expect(state().status, PoseTrackingStatus.on);
  });

  test('in a call: our pose is sent to the others, throttled', () async {
    setUpWith(FakeDetector()..nextPose = standingPose());
    await joinCall();
    await toggle();

    // Two detections well inside one send interval (125 ms).
    for (var i = 0; i < 2; i++) {
      frames.emit();
      await settle();
      await settle();
    }

    final sent = h.messaging.sent.whereType<PoseMessage>().toList();
    expect(sent, hasLength(1));
    expect(sent.single.values, hasLength(33 * 3));
  });

  test('turning pose off tells the others to hide our skeleton', () async {
    setUpWith(FakeDetector()..nextPose = standingPose());
    await joinCall();
    await toggle();
    frames.emit();
    await settle();
    await settle();

    await toggle();

    final last = h.messaging.sent.whereType<PoseMessage>().last;
    expect(last.values, isNull);
  });

  test('not in a call: nothing is sent', () async {
    setUpWith(FakeDetector()..nextPose = standingPose());
    await toggle();
    frames.emit();
    await settle();
    await settle();

    expect(h.messaging.sent.whereType<PoseMessage>(), isEmpty);
  });

  test('a pose must have all 33 landmarks', () {
    expect(
      () => BodyPose(imageWidth: 1, imageHeight: 1, points: const []),
      throwsArgumentError,
    );
  });
}
