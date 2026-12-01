import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../call/domain/camera_frames.dart';
import 'body_pose.dart';
import 'pose_detector.dart';

/// What the loop measured since the last [PoseDetectionLoop.takeReport].
/// Reports add up ([+]), so a longer window can be logged.
@immutable
class PoseLoopReport {
  const PoseLoopReport({
    this.detections = 0,
    this.totalInferenceMs = 0,
    this.totalConvertMs = 0,
    this.totalLatencyMs = 0,
    this.bodyMissing = 0,
    this.handsMissing = 0,
    this.totalFrameWaitMs = 0,
    this.frameWaits = 0,
    this.totalHeldBackMs = 0,
    this.totalCycleMs = 0,
    this.cycles = 0,
    this.frameWidth = 0,
    this.frameHeight = 0,
    this.totalQueuedMs = 0,
  });

  final int detections;

  /// Conversion plus model, as timed on the device.
  final int totalInferenceMs;
  final int totalConvertMs;

  /// From the frame reaching us to its points being ready: time queued,
  /// conversion, model, and passing the frame to the model and back.
  final int totalLatencyMs;

  /// Frames kept while a detection ran waited this long before being read.
  final int totalQueuedMs;

  /// Detections that found no body.
  final int bodyMissing;

  /// Detections with a body but at least one wrist not visible (blurred or
  /// out of frame): the first thing fast movement loses.
  final int handsMissing;

  /// From asking for the next frame to it arriving: the source's frame
  /// interval plus restarting the source after a pause.
  final int totalFrameWaitMs;
  final int frameWaits;

  /// Waited on purpose so detections stay under the chosen rate.
  final int totalHeldBackMs;

  /// From one detection's frame to the next one's: what sets the rate.
  final int totalCycleMs;
  final int cycles;

  /// Size of the last frame read (0 × 0 before any).
  final int frameWidth;
  final int frameHeight;

  double get averageInferenceMs => _average(totalInferenceMs, detections);
  double get averageConvertMs => _average(totalConvertMs, detections);
  double get averageLatencyMs => _average(totalLatencyMs, detections);
  double get averageFrameWaitMs => _average(totalFrameWaitMs, frameWaits);
  double get averageHeldBackMs => _average(totalHeldBackMs, detections);
  double get averageCycleMs => _average(totalCycleMs, cycles);
  double get averageQueuedMs => _average(totalQueuedMs, detections);

  /// Passing the frame to the model and the points back (the part of
  /// [averageLatencyMs] not spent queued or on the device's conversion
  /// and model).
  double get averageHandOffMs =>
      math.max(0, averageLatencyMs - averageQueuedMs - averageInferenceMs);

  /// 0–1 of all detections.
  double get bodyMissingShare => _average(bodyMissing, detections);

  /// 0–1 of the detections that found a body.
  double get handsMissingShare =>
      _average(handsMissing, detections - bodyMissing);

  PoseLoopReport operator +(PoseLoopReport other) => PoseLoopReport(
    detections: detections + other.detections,
    totalInferenceMs: totalInferenceMs + other.totalInferenceMs,
    totalConvertMs: totalConvertMs + other.totalConvertMs,
    totalLatencyMs: totalLatencyMs + other.totalLatencyMs,
    bodyMissing: bodyMissing + other.bodyMissing,
    handsMissing: handsMissing + other.handsMissing,
    totalFrameWaitMs: totalFrameWaitMs + other.totalFrameWaitMs,
    frameWaits: frameWaits + other.frameWaits,
    totalHeldBackMs: totalHeldBackMs + other.totalHeldBackMs,
    totalCycleMs: totalCycleMs + other.totalCycleMs,
    cycles: cycles + other.cycles,
    frameWidth: other.frameWidth > 0 ? other.frameWidth : frameWidth,
    frameHeight: other.frameHeight > 0 ? other.frameHeight : frameHeight,
    totalQueuedMs: totalQueuedMs + other.totalQueuedMs,
  );

  static double _average(int total, int count) =>
      count <= 0 ? 0 : total / count;
}

/// Runs a pose model over a stream of video frames: one frame at a time,
/// and no more often than [minInterval].
///
/// The stream keeps flowing while a detection runs, and only the newest
/// frame is kept: the next detection starts the moment the last one ends,
/// on a frame at most one frame interval old, and a slow phone gets fewer
/// detections instead of a backlog. Pausing the source between detections
/// instead (see [CameraFrameSource.frames]) copies fewer frames but costs
/// 10–30 ms a cycle restarting it, so it is done only when the rate limit
/// holds detections back for longer than [pauseHoldBackFrom].
///
/// Shared by tracking our own camera and the doctor tracking someone else's
/// video, so both pace, time and count detections the same way.
class PoseDetectionLoop {
  PoseDetectionLoop({
    required Stream<CameraFrame> frames,
    required PoseDetector detector,
    required Duration minInterval,
    required PoseClock clock,
    required void Function(PoseDetection detection, Duration frameAt)
    onDetection,
    required void Function(Object error) onError,
  }) : _detector = detector,
       _minInterval = minInterval,
       _clock = clock,
       _onDetection = onDetection,
       _onError = onError {
    _frames = frames.listen(_onFrame);
  }

  static const _hands = [BodyLandmark.leftWrist, BodyLandmark.rightWrist];

  /// A hold-back this long (a few frames at 25–30 fps) is worth pausing the
  /// source for; shorter ones would only add its restart time.
  static const pauseHoldBackFrom = Duration(milliseconds: 100);

  final PoseDetector _detector;
  final Duration _minInterval;
  final PoseClock _clock;
  final void Function(PoseDetection detection, Duration frameAt) _onDetection;
  final void Function(Object error) _onError;

  late final StreamSubscription<CameraFrame> _frames;
  Timer? _resumeTimer;
  bool _isCancelled = false;
  Duration _lastStart = Duration.zero;

  /// True from a detection starting until the loop is ready for the next
  /// frame (after any hold-back).
  bool _isBusy = false;

  /// The newest frame that came while busy, and when it came.
  ({CameraFrame frame, Duration at})? _pending;

  /// When the loop became ready for the next frame; null while busy.
  Duration? _readyAt;
  Duration? _previousStart;
  PoseLoopReport _report = const PoseLoopReport();

  /// Counts since the last call, then starts counting again.
  PoseLoopReport takeReport() {
    final report = _report;
    _report = const PoseLoopReport();
    return report;
  }

  /// Stops reading frames. A detection still running is let finish, but its
  /// result is dropped. The detector stays open: its owner closes it.
  Future<void> cancel() async {
    _isCancelled = true;
    _resumeTimer?.cancel();
    _pending = null;
    await _frames.cancel();
  }

  void _onFrame(CameraFrame frame) {
    if (_isCancelled) return;
    final now = _clock();
    if (_isBusy) {
      // Replaces any older one: only the newest frame is worth reading.
      _pending = (frame: frame, at: now);
      return;
    }
    _start(frame, arrivedAt: now);
  }

  /// [arrivedAt] is the frame's time: what its points are timed from.
  void _start(CameraFrame frame, {required Duration arrivedAt}) {
    _isBusy = true;
    final now = _clock();
    _report += PoseLoopReport(totalQueuedMs: (now - arrivedAt).inMilliseconds);
    _timeCycle(frame, now);
    _lastStart = now;
    unawaited(_detect(frame, arrivedAt));
  }

  /// How long the frame took to come, and the time since the last one.
  void _timeCycle(CameraFrame frame, Duration now) {
    final readyAt = _readyAt;
    final previousStart = _previousStart;
    _readyAt = null;
    _previousStart = now;
    _report += PoseLoopReport(
      totalFrameWaitMs: readyAt == null ? 0 : (now - readyAt).inMilliseconds,
      frameWaits: readyAt == null ? 0 : 1,
      totalCycleMs: previousStart == null
          ? 0
          : (now - previousStart).inMilliseconds,
      cycles: previousStart == null ? 0 : 1,
      frameWidth: frame.width,
      frameHeight: frame.height,
    );
  }

  Future<void> _detect(CameraFrame frame, Duration frameAt) async {
    try {
      final detection = await _detector.detect(frame);
      if (_isCancelled) return;
      _count(detection, latency: _clock() - frameAt);
      _onDetection(detection, frameAt);
    } catch (error) {
      if (!_isCancelled) _onError(error);
    } finally {
      _scheduleNextFrame();
    }
  }

  void _count(PoseDetection detection, {required Duration latency}) {
    final pose = detection.pose;
    _report += PoseLoopReport(
      detections: 1,
      totalInferenceMs: detection.inferenceMs,
      totalConvertMs: detection.convertMs,
      totalLatencyMs: latency.inMilliseconds,
      bodyMissing: pose == null ? 1 : 0,
      handsMissing: pose != null && _hands.any((hand) => !pose[hand].isVisible)
          ? 1
          : 0,
    );
  }

  void _scheduleNextFrame() {
    if (_isCancelled) return;
    final wait = _minInterval - (_clock() - _lastStart);
    if (wait <= Duration.zero) {
      _readyForNextFrame();
      return;
    }
    _report += PoseLoopReport(totalHeldBackMs: wait.inMilliseconds);
    final isPausing = wait >= pauseHoldBackFrom;
    if (isPausing) {
      // Nothing is read for a while: stop the copies at the source, and
      // drop the frame kept so far (it would be stale by then).
      _frames.pause();
      _pending = null;
    }
    _resumeTimer = Timer(wait, () {
      if (_isCancelled) return;
      _readyForNextFrame();
      if (isPausing) _frames.resume();
    });
  }

  /// Reads the frame kept meanwhile at once, or the next one to come.
  void _readyForNextFrame() {
    _isBusy = false;
    _readyAt = _clock();
    final pending = _pending;
    _pending = null;
    if (pending != null) _start(pending.frame, arrivedAt: pending.at);
  }
}
