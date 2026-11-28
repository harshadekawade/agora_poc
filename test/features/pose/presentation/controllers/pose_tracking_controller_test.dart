import 'dart:async';
import 'dart:typed_data';

import 'package:agora_poc/features/call/domain/call_engine.dart';
import 'package:agora_poc/features/call/domain/call_message.dart';
import 'package:agora_poc/features/call/domain/camera_frames.dart';
import 'package:agora_poc/features/call/presentation/providers/call_providers.dart';
import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_detector.dart';
import 'package:agora_poc/features/pose/presentation/controllers/pose_tracking_state.dart';
import 'package:agora_poc/features/pose/presentation/providers/pose_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/call_fakes.dart';

class FakeFrameSource implements CameraFrameSource {
  StreamController<CameraFrame>? controller;

  bool get isListening => controller?.hasListener ?? false;

  @override
  Stream<CameraFrame> frames() {
    final next = StreamController<CameraFrame>();
    controller = next;
    return next.stream;
  }

  void emit() => controller?.add(_frame);

  static final _frame = CameraFrame(
    width: 4,
    height: 4,
    y: Uint8List(16),
    u: Uint8List(4),
    v: Uint8List(4),
    yStride: 4,
    uStride: 2,
    vStride: 2,
    rotationDegrees: 0,
    timestampMs: 1,
  );
}

class FakeDetector implements PoseDetector {
  FakeDetector({this.isSupported = true, this.failingProcessors = const {}});

  @override
  final bool isSupported;

  /// Processors whose open() throws (e.g. a GPU that cannot run the model).
  final Set<PoseProcessor> failingProcessors;
  final requested = <PoseProcessor>[];
  int opens = 0;
  int closes = 0;
  int detections = 0;

  /// When set, detect() waits on it (a slow model).
  Completer<void>? gate;
  BodyPose? nextPose;

  @override
  Future<void> open() async {
    if (failingProcessors.contains(requested.last)) {
      throw StateError('${requested.last.name} unavailable');
    }
    opens++;
  }

  @override
  Future<PoseDetection> detect(CameraFrame frame) async {
    detections++;
    await gate?.future;
    return PoseDetection(pose: nextPose, inferenceMs: 20);
  }

  @override
  Future<void> close() async => closes++;
}

BodyPose standingPose() => BodyPose(
  imageWidth: 180,
  imageHeight: 320,
  points: [
    for (final _ in BodyLandmark.values)
      const PosePoint(x: 0.5, y: 0.5, z: 0, visibility: 0.9),
  ],
);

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
        poseDetectorFactoryProvider.overrideWithValue((processor) {
          detector.requested.add(processor);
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

  test('a slow model drops frames instead of queueing them', () async {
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
    frames.emit();
    await settle();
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

  test('in a call: our pose is sent to the others, throttled', () async {
    setUpWith(FakeDetector()..nextPose = standingPose());
    await joinCall();
    await toggle();

    // Two detections well inside one send interval (200 ms).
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
