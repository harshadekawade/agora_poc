import 'dart:async';
import 'dart:typed_data';

import 'package:agora_poc/features/call/domain/camera_frames.dart';
import 'package:agora_poc/features/pose/domain/body_pose.dart';
import 'package:agora_poc/features/pose/domain/pose_detector.dart';

/// Like the real source: a paused reader gets nothing (frames are not
/// queued for it).
class FakeFrameSource implements CameraFrameSource, RemoteVideoFrameSource {
  StreamController<CameraFrame>? controller;

  /// Whose video was asked for last ([framesOf]); null for our camera.
  int? remoteUid;

  bool get isListening => controller?.hasListener ?? false;
  bool get isPaused => controller?.isPaused ?? false;

  @override
  Stream<CameraFrame> frames() {
    remoteUid = null;
    return _open();
  }

  @override
  Stream<CameraFrame> framesOf(int uid) {
    remoteUid = uid;
    return _open();
  }

  Stream<CameraFrame> _open() {
    final next = StreamController<CameraFrame>(sync: true);
    controller = next;
    return next.stream;
  }

  void emit() {
    final current = controller;
    if (current == null || current.isPaused) return;
    current.add(_frame);
  }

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
  final requestedModels = <PoseModel>[];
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
