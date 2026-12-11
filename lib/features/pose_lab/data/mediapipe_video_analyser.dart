import 'package:mediapipe_pose/mediapipe_pose.dart';

import '../../pose/data/mediapipe_pose_detector.dart';
import '../../pose/domain/body_pose.dart';
import '../../pose/domain/pose_detector.dart';
import '../domain/pose_lab_sources.dart';
import '../domain/reference_track.dart';

/// The reference pass on Google MediaPipe, through our plugin (Adapter).
class MediaPipeVideoAnalyser implements PoseVideoAnalyser {
  const MediaPipeVideoAnalyser();

  /// Frames per call: small enough for steady progress and a quick cancel.
  static const _batchSize = 15;

  @override
  Future<ReferenceTrack> analyse(
    String path, {
    required PoseProcessor processor,
    required PoseModel model,
    required void Function(double progress) onProgress,
    required bool Function() isCancelled,
  }) async {
    final analysis = await MediaPipeVideoAnalysis.open(
      path,
      delegate: switch (processor) {
        PoseProcessor.gpu => MediaPipeDelegate.gpu,
        PoseProcessor.cpu => MediaPipeDelegate.cpu,
      },
      model: mediaPipeModelFor(model),
    );
    final frames = <ReferenceFrame>[];
    try {
      final total = analysis.frameCount;
      for (var start = 0; start < total; start += _batchSize) {
        if (isCancelled()) break;
        for (final frame in await analysis.analyse(start, _batchSize)) {
          frames.add(
            ReferenceFrame(
              at: Duration(milliseconds: frame.timeMs),
              pose: _toBodyPose(frame),
            ),
          );
        }
        onProgress(total == 0 ? 1 : (start + _batchSize) / total);
      }
    } finally {
      await analysis.close();
    }
    return ReferenceTrack(frames);
  }

  static BodyPose? _toBodyPose(MediaPipeVideoFrame frame) {
    final values = frame.landmarks;
    if (values == null) return null;
    const stride = MediaPipePoseResult.valuesPerLandmark;
    return BodyPose(
      imageWidth: frame.imageWidth,
      imageHeight: frame.imageHeight,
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
