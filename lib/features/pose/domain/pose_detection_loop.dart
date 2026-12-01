import 'dart:async';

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
  });

  final int detections;

  /// Conversion plus model, as timed on the device.
  final int totalInferenceMs;
  final int totalConvertMs;

  /// From the frame reaching us to its points being ready: conversion,
  /// model, and passing the frame to the model and back.
  final int totalLatencyMs;

  /// Detections that found no body.
  final int bodyMissing;

  /// Detections with a body but at least one wrist not visible (blurred or
  /// out of frame): the first thing fast movement loses.
  final int handsMissing;

  double get averageInferenceMs => _average(totalInferenceMs, detections);
  double get averageConvertMs => _average(totalConvertMs, detections);
  double get averageLatencyMs => _average(totalLatencyMs, detections);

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
  );

  static double _average(int total, int count) =>
      count <= 0 ? 0 : total / count;
}

/// Runs a pose model over a stream of video frames: one frame at a time,
/// and no more often than [minInterval].
///
/// Between detections the frame stream is paused, which stops the frames at
/// their source (see [CameraFrameSource.frames]): only the frames the model
/// reads are copied out of the call engine, and a slow phone gets fewer
/// detections instead of a backlog.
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

  final PoseDetector _detector;
  final Duration _minInterval;
  final PoseClock _clock;
  final void Function(PoseDetection detection, Duration frameAt) _onDetection;
  final void Function(Object error) _onError;

  late final StreamSubscription<CameraFrame> _frames;
  Timer? _resumeTimer;
  bool _isCancelled = false;
  Duration _lastStart = Duration.zero;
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
    await _frames.cancel();
  }

  void _onFrame(CameraFrame frame) {
    // A frame can slip in while the source handles the pause.
    if (_frames.isPaused || _isCancelled) return;
    _frames.pause();
    _lastStart = _clock();
    unawaited(_detect(frame, _lastStart));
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
      _frames.resume();
      return;
    }
    _resumeTimer = Timer(wait, () {
      if (!_isCancelled) _frames.resume();
    });
  }
}
