import 'package:flutter/foundation.dart';

import '../../domain/body_pose.dart';
import '../../domain/pose_detector.dart';

enum PoseTrackingStatus { off, starting, on, unsupported, failed }

@immutable
class PoseTrackingState {
  const PoseTrackingState({
    this.status = PoseTrackingStatus.off,
    this.pose,
    this.detectionsPerSecond = 0,
    this.cameraFramesPerSecond = 0,
    this.averageInferenceMs = 0,
    this.failureDetail,
    this.processor,
  });

  final PoseTrackingStatus status;

  /// Latest body found, or null when none is in view.
  final BodyPose? pose;

  /// How often the model actually ran over the last second.
  final double detectionsPerSecond;

  /// How many camera frames arrived over the last second (most are skipped
  /// on purpose; see PoseTrackingController).
  final double cameraFramesPerSecond;
  final double averageInferenceMs;
  final String? failureDetail;

  /// Where the model is running (after any GPU → CPU fallback).
  final PoseProcessor? processor;

  bool get isActive =>
      status == PoseTrackingStatus.on || status == PoseTrackingStatus.starting;

  PoseTrackingState copyWith({
    PoseTrackingStatus? status,
    ValueGetter<BodyPose?>? pose,
    double? detectionsPerSecond,
    double? cameraFramesPerSecond,
    double? averageInferenceMs,
    PoseProcessor? processor,
  }) => PoseTrackingState(
    status: status ?? this.status,
    pose: pose != null ? pose() : this.pose,
    detectionsPerSecond: detectionsPerSecond ?? this.detectionsPerSecond,
    cameraFramesPerSecond: cameraFramesPerSecond ?? this.cameraFramesPerSecond,
    averageInferenceMs: averageInferenceMs ?? this.averageInferenceMs,
    failureDetail: failureDetail,
    processor: processor ?? this.processor,
  );
}
