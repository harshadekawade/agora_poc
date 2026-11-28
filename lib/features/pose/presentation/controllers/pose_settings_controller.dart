import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pose_detector.dart';

/// Test knobs for pose tracking, kept apart from the tracking state so they
/// survive turning pose off and on.
@immutable
class PoseSettings {
  const PoseSettings({
    this.processor = PoseProcessor.gpu,
    this.maxDetectionsPerSecond = defaultRate,
  });

  /// Rates offered in the quality sheet.
  static const rates = [1, 5, 10];
  static const defaultRate = 10;

  /// GPU by default: on the SM-M055F it took the app from ~108% CPU to
  /// ~225%, against ~415% on the CPU (2026-11-28).
  final PoseProcessor processor;
  final int maxDetectionsPerSecond;

  Duration get minDetectionInterval => Duration(
    microseconds: Duration.microsecondsPerSecond ~/ maxDetectionsPerSecond,
  );

  PoseSettings copyWith({
    PoseProcessor? processor,
    int? maxDetectionsPerSecond,
  }) => PoseSettings(
    processor: processor ?? this.processor,
    maxDetectionsPerSecond:
        maxDetectionsPerSecond ?? this.maxDetectionsPerSecond,
  );

  @override
  bool operator ==(Object other) =>
      other is PoseSettings &&
      other.processor == processor &&
      other.maxDetectionsPerSecond == maxDetectionsPerSecond;

  @override
  int get hashCode => Object.hash(processor, maxDetectionsPerSecond);
}

class PoseSettingsController extends Notifier<PoseSettings> {
  @override
  PoseSettings build() => const PoseSettings();

  void setProcessor(PoseProcessor processor) =>
      state = state.copyWith(processor: processor);

  void setMaxDetectionsPerSecond(int rate) {
    if (rate <= 0) throw ArgumentError.value(rate, 'rate', 'must be > 0');
    state = state.copyWith(maxDetectionsPerSecond: rate);
  }
}
