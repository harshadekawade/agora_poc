import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pose_detector.dart';

/// Test knobs for pose tracking, kept apart from the tracking state so they
/// survive turning pose off and on.
@immutable
class PoseSettings {
  const PoseSettings({
    this.processor = PoseProcessor.gpu,
    this.model = PoseModel.lite,
    this.maxDetectionsPerSecond = defaultRate,
    this.isSmoothed = true,
    this.areAnglesShown = false,
  });

  /// Rates offered in the quality sheet.
  static const rates = [5, 10, 20, 30];

  /// The camera's own rate while tracked: in practice "as fast as the phone
  /// can", since one detection takes longer than a frame on most phones.
  static const defaultRate = 30;

  /// GPU by default: on the SM-M055F it took the app from ~108% CPU to
  /// ~225%, against ~415% on the CPU (2026-11-28).
  final PoseProcessor processor;

  /// Lite by default: the only one fast enough for live video on mid-range
  /// phones; full and heavy are here to compare accuracy against speed.
  final PoseModel model;
  final int maxDetectionsPerSecond;

  /// Smooth and predict the drawn skeleton (see PoseMotion). Off draws each
  /// detection as it comes, for comparing on the phone.
  final bool isSmoothed;

  /// Draw the joint angles (degrees) beside the skeleton. Off by default:
  /// the labels crowd a small tile.
  final bool areAnglesShown;

  Duration get minDetectionInterval => Duration(
    microseconds: Duration.microsecondsPerSecond ~/ maxDetectionsPerSecond,
  );

  /// Whether going from [other] to these settings needs the model and its
  /// frame loop restarted (drawing changes do not).
  bool needsRestartFrom(PoseSettings other) =>
      other.processor != processor ||
      other.model != model ||
      other.maxDetectionsPerSecond != maxDetectionsPerSecond;

  PoseSettings copyWith({
    PoseProcessor? processor,
    PoseModel? model,
    int? maxDetectionsPerSecond,
    bool? isSmoothed,
    bool? areAnglesShown,
  }) => PoseSettings(
    processor: processor ?? this.processor,
    model: model ?? this.model,
    maxDetectionsPerSecond:
        maxDetectionsPerSecond ?? this.maxDetectionsPerSecond,
    isSmoothed: isSmoothed ?? this.isSmoothed,
    areAnglesShown: areAnglesShown ?? this.areAnglesShown,
  );

  @override
  bool operator ==(Object other) =>
      other is PoseSettings &&
      other.processor == processor &&
      other.model == model &&
      other.maxDetectionsPerSecond == maxDetectionsPerSecond &&
      other.isSmoothed == isSmoothed &&
      other.areAnglesShown == areAnglesShown;

  @override
  int get hashCode => Object.hash(
    processor,
    model,
    maxDetectionsPerSecond,
    isSmoothed,
    areAnglesShown,
  );
}

class PoseSettingsController extends Notifier<PoseSettings> {
  @override
  PoseSettings build() => const PoseSettings();

  void setProcessor(PoseProcessor processor) =>
      state = state.copyWith(processor: processor);

  void setModel(PoseModel model) => state = state.copyWith(model: model);

  void setMaxDetectionsPerSecond(int rate) {
    if (rate <= 0) throw ArgumentError.value(rate, 'rate', 'must be > 0');
    state = state.copyWith(maxDetectionsPerSecond: rate);
  }

  void setSmoothed(bool isSmoothed) =>
      state = state.copyWith(isSmoothed: isSmoothed);

  void setAnglesShown(bool areAnglesShown) =>
      state = state.copyWith(areAnglesShown: areAnglesShown);
}
