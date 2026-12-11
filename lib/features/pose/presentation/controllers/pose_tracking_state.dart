import 'package:flutter/foundation.dart';

import '../../domain/body_pose.dart';
import '../../domain/pose_detector.dart';

enum PoseTrackingStatus { off, starting, on, unsupported, failed }

@immutable
class PoseTrackingState {
  const PoseTrackingState({
    this.status = PoseTrackingStatus.off,
    this.sample,
    this.detectionsPerSecond = 0,
    this.averageInferenceMs = 0,
    this.averageLatencyMs = 0,
    this.failureDetail,
    this.processor,
    this.model,
  });

  final PoseTrackingStatus status;

  /// Latest body found and when its frame arrived, or null when none is in
  /// view. Kept as one object, so a widget can tell a new body from a
  /// state change that left it alone.
  final TimedPose? sample;

  /// How often the model actually ran over the last second.
  final double detectionsPerSecond;

  final double averageInferenceMs;

  /// From a frame arriving to its points being ready, over the last second.
  final double averageLatencyMs;
  final String? failureDetail;

  /// Where the model is running (after any GPU → CPU fallback).
  final PoseProcessor? processor;

  /// The model loaded, shown beside [processor] so testers can compare.
  final PoseModel? model;

  BodyPose? get pose => sample?.pose;

  bool get isActive =>
      status == PoseTrackingStatus.on || status == PoseTrackingStatus.starting;

  PoseTrackingState copyWith({
    PoseTrackingStatus? status,
    ValueGetter<TimedPose?>? sample,
    double? detectionsPerSecond,
    double? averageInferenceMs,
    double? averageLatencyMs,
    PoseProcessor? processor,
    PoseModel? model,
  }) => PoseTrackingState(
    status: status ?? this.status,
    sample: sample != null ? sample() : this.sample,
    detectionsPerSecond: detectionsPerSecond ?? this.detectionsPerSecond,
    averageInferenceMs: averageInferenceMs ?? this.averageInferenceMs,
    averageLatencyMs: averageLatencyMs ?? this.averageLatencyMs,
    failureDetail: failureDetail,
    processor: processor ?? this.processor,
    model: model ?? this.model,
  );
}
