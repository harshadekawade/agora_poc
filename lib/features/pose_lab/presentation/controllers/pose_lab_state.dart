import 'package:flutter/foundation.dart';

import '../../../pose/domain/body_pose.dart';
import '../../../pose/domain/pose_detection_loop.dart';
import '../../../pose/domain/pose_detector.dart';
import '../../domain/pose_scorer.dart';
import '../../domain/pose_test_clip.dart';

enum PoseLabPhase {
  idle,

  /// Fetching the clip (first time only).
  downloading,

  /// Reference pass: every frame, no time pressure.
  analysing,

  /// Live pass: the clip plays and is tracked as a camera would be.
  playing,
  done,
  failed,
}

/// One way of drawing the detections, and how well it followed the body.
@immutable
class PoseLabDrawingScore {
  const PoseLabDrawingScore({required this.label, required this.score});

  final String label;

  /// Null when nothing could be compared.
  final TrackingScore? score;
}

/// Outcome of one test: the same detections drawn several ways (raw,
/// smoothed, predicted by different amounts), each scored against the
/// reference.
@immutable
class PoseLabResult {
  const PoseLabResult({
    required this.clip,
    required this.processor,
    required this.model,
    required this.drawings,
    required this.detections,
    required this.playedFor,
    required this.referenceBodyShare,
  });

  final PoseTestClip clip;
  final PoseProcessor processor;
  final PoseModel model;

  /// In the order they were set up; raw first.
  final List<PoseLabDrawingScore> drawings;

  /// The live detections over the whole clip.
  final PoseLoopReport detections;
  final Duration playedFor;

  /// 0–1 of the clip's frames where the reference found a body.
  final double referenceBodyShare;

  double get detectionsPerSecond => playedFor.inMilliseconds <= 0
      ? 0
      : detections.detections *
            Duration.millisecondsPerSecond /
            playedFor.inMilliseconds;
}

@immutable
class PoseLabState {
  const PoseLabState({
    this.phase = PoseLabPhase.idle,
    this.clip,
    this.progress = 0,
    this.sample,
    this.detectionsPerSecond = 0,
    this.averageLatencyMs = 0,
    this.result,
    this.failure,
  });

  final PoseLabPhase phase;
  final PoseTestClip? clip;

  /// 0–1 of the reference pass.
  final double progress;

  /// Latest body found in the playing clip, for the overlay.
  final TimedPose? sample;
  final double detectionsPerSecond;
  final double averageLatencyMs;
  final PoseLabResult? result;
  final String? failure;

  bool get isBusy =>
      phase == PoseLabPhase.downloading ||
      phase == PoseLabPhase.analysing ||
      phase == PoseLabPhase.playing;

  PoseLabState copyWith({
    PoseLabPhase? phase,
    double? progress,
    ValueGetter<TimedPose?>? sample,
    double? detectionsPerSecond,
    double? averageLatencyMs,
    PoseLabResult? result,
    String? failure,
  }) => PoseLabState(
    phase: phase ?? this.phase,
    clip: clip,
    progress: progress ?? this.progress,
    sample: sample != null ? sample() : this.sample,
    detectionsPerSecond: detectionsPerSecond ?? this.detectionsPerSecond,
    averageLatencyMs: averageLatencyMs ?? this.averageLatencyMs,
    result: result ?? this.result,
    failure: failure ?? this.failure,
  );
}
