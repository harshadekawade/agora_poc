import 'package:mediapipe_pose/mediapipe_pose.dart';

import '../../call/domain/camera_frames.dart';
import '../domain/body_pose.dart';
import '../domain/pose_detector.dart';

/// The plugin's model for [model], so the domain stays free of MediaPipe
/// types. Shared by the live detector and the Pose Lab reference pass.
MediaPipeModel mediaPipeModelFor(PoseModel model) => switch (model) {
  PoseModel.lite => MediaPipeModel.lite,
  PoseModel.full => MediaPipeModel.full,
  PoseModel.heavy => MediaPipeModel.heavy,
};

/// [PoseDetector] backed by Google's MediaPipe Pose Landmarker (BlazePose)
/// through the app-owned `mediapipe_pose` plugin (Adapter pattern).
class MediaPipePoseDetector implements PoseDetector {
  MediaPipePoseDetector({
    this.delegate = MediaPipeDelegate.cpu,
    this.model = PoseModel.lite,
  });

  final MediaPipeDelegate delegate;
  final PoseModel model;
  MediaPipePose? _pose;

  @override
  bool get isSupported => MediaPipePose.isSupported;

  @override
  Future<void> open() async {
    _pose ??= await MediaPipePose.open(
      delegate: delegate,
      model: mediaPipeModelFor(model),
    );
  }

  @override
  Future<PoseDetection> detect(CameraFrame frame) async {
    final pose = _pose;
    if (pose == null) throw StateError('Call open() before detect()');
    final result = await pose.detect(
      I420Frame(
        width: frame.width,
        height: frame.height,
        y: frame.y,
        u: frame.u,
        v: frame.v,
        yStride: frame.yStride,
        uStride: frame.uStride,
        vStride: frame.vStride,
        rotationDegrees: frame.rotationDegrees,
        timestampMs: frame.timestampMs,
      ),
    );
    return PoseDetection(
      pose: _toBodyPose(result),
      inferenceMs: result.inferenceMs,
      convertMs: result.convertMs,
    );
  }

  @override
  Future<void> close() async {
    final pose = _pose;
    _pose = null;
    await pose?.close();
  }

  static BodyPose? _toBodyPose(MediaPipePoseResult result) {
    final values = result.landmarks;
    if (values == null) return null;
    const stride = MediaPipePoseResult.valuesPerLandmark;
    return BodyPose(
      imageWidth: result.imageWidth,
      imageHeight: result.imageHeight,
      points: [
        for (var i = 0; i + stride <= values.length; i += stride)
          PosePoint(
            x: values[i],
            y: values[i + 1],
            z: values[i + 2],
            visibility: values[i + 3],
          ),
      ],
    );
  }
}
