import '../../domain/pose_detection_loop.dart';

/// The event-log line for a window of detections, shared by tracking our
/// own camera and tracking someone else's video, so both read the same:
/// rate, frame → points delay (with its conversion and model parts), and
/// how often the body or the hands were lost (fast movement, blur).
String poseRatesLogLine(PoseLoopReport report, {required Duration window}) {
  final seconds = window.inMilliseconds / Duration.millisecondsPerSecond;
  final perSecond = seconds <= 0 ? 0 : report.detections / seconds;
  final modelMs = report.averageInferenceMs - report.averageConvertMs;
  return '${perSecond.toStringAsFixed(1)}/s, '
      'frame→points ${report.averageLatencyMs.round()} ms '
      '(queued ${report.averageQueuedMs.round()}, '
      'convert ${report.averageConvertMs.round()}, '
      'model ${modelMs.round()}, '
      'hand-off ${report.averageHandOffMs.round()}), '
      'cycle ${report.averageCycleMs.round()} ms '
      '(waiting for a frame ${report.averageFrameWaitMs.round()}, '
      'held back ${report.averageHeldBackMs.round()}), '
      'frames ${report.frameWidth}×${report.frameHeight}, '
      'body lost ${_percent(report.bodyMissingShare)}, '
      'hands lost ${_percent(report.handsMissingShare)}';
}

String _percent(double share) => '${(share * 100).round()}%';
