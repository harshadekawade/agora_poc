import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../pose/domain/body_pose.dart';
import '../../pose/domain/joint_angles.dart';
import 'reference_track.dart';

/// What was drawn over the clip at one moment of the live pass.
@immutable
class PoseScoreSample {
  const PoseScoreSample({required this.videoTime, required this.shown});

  /// The clip's position on screen at that moment.
  final Duration videoTime;

  /// The skeleton drawn then; null when none was.
  final BodyPose? shown;
}

/// How well a drawn skeleton followed the body in a clip. Distances are in
/// pixels of the clip, angles in degrees.
@immutable
class TrackingScore {
  const TrackingScore({
    required this.samples,
    required this.handErrorPx,
    required this.handErrorP95Px,
    required this.bodyErrorPx,
    required this.handsWithinTolerance,
    required this.lagMs,
    this.angleErrorDeg,
    this.angleErrorP95Deg,
    this.timingCheck,
  });

  /// Moments compared (where both the drawing and the reference had the
  /// joint).
  final int samples;

  /// Average distance of the drawn wrists from the real ones.
  final double handErrorPx;

  /// 95th percentile: the bad moments, without one-off outliers.
  final double handErrorP95Px;

  /// Average over the main body joints (shoulders to ankles).
  final double bodyErrorPx;

  /// 0–1 of wrist positions within the tolerance.
  final double handsWithinTolerance;

  /// How far behind the video the drawn skeleton effectively was: the
  /// shift of the reference that matches the drawing best. Negative means
  /// ahead (prediction overshooting).
  final int lagMs;

  /// Average difference of the drawn [BodyAngle]s from the real ones; null
  /// when no angle could be compared (e.g. legs out of frame all along).
  final double? angleErrorDeg;

  /// 95th percentile of the angle differences.
  final double? angleErrorP95Deg;

  /// A wider search for what goes wrong when a clip scores badly.
  final TimingCheck? timingCheck;
}

/// Tells a timing problem from a position or size problem: the reference
/// is shifted much further than [TrackingScore.lagMs] looks, and at the
/// best shift the drawn body is compared with the real one in place and
/// in size.
@immutable
class TimingCheck {
  const TimingCheck({
    required this.bestShiftMs,
    required this.handsWithinTolerance,
    required this.handErrorPx,
    required this.offsetXPx,
    required this.offsetYPx,
    this.sizeRatio,
  });

  /// The shift of the reference that matches the drawn wrists best.
  /// Positive: the drawing is behind the video.
  final int bestShiftMs;

  /// 0–1 of wrists on target at [bestShiftMs]. High while the plain score
  /// is low: the drawing follows the body, but at the wrong time.
  final double handsWithinTolerance;

  /// Average wrist distance at [bestShiftMs].
  final double handErrorPx;

  /// Average signed gap of the drawn body joints from the real ones at
  /// [bestShiftMs] (positive: right of / below the body). Far from 0: the
  /// drawing sits in the wrong place (crop or fit).
  final double offsetXPx;
  final double offsetYPx;

  /// Drawn body size ÷ real (the joints' spread around their centre) at
  /// [bestShiftMs]. Far from 1: the drawing is scaled wrong. Null when the
  /// body had no spread to compare.
  final double? sizeRatio;
}

/// Scores a live pass against the [ReferenceTrack] of the same clip.
/// Pure, so it is unit-tested and can score smoothed and raw drawings of
/// one run side by side.
class PoseScorer {
  const PoseScorer({
    this.toleranceShareOfHeight = 0.03,
    this.minLag = const Duration(milliseconds: -100),
    this.maxLag = const Duration(milliseconds: 400),
    this.lagStep = const Duration(milliseconds: 10),
    this.timingCheckRange = const Duration(milliseconds: 1500),
    this.timingCheckStep = const Duration(milliseconds: 20),
  });

  static const hands = [BodyLandmark.leftWrist, BodyLandmark.rightWrist];
  static const body = [
    BodyLandmark.leftShoulder,
    BodyLandmark.rightShoulder,
    BodyLandmark.leftElbow,
    BodyLandmark.rightElbow,
    BodyLandmark.leftWrist,
    BodyLandmark.rightWrist,
    BodyLandmark.leftHip,
    BodyLandmark.rightHip,
    BodyLandmark.leftKnee,
    BodyLandmark.rightKnee,
    BodyLandmark.leftAnkle,
    BodyLandmark.rightAnkle,
  ];

  /// A wrist within this share of the clip's height counts as on target
  /// (3% ≈ 38 px on a 1280-px-tall clip).
  final double toleranceShareOfHeight;
  final Duration minLag;
  final Duration maxLag;
  final Duration lagStep;

  /// [TimingCheck] looks this far either way: about two jumping-jack
  /// cycles, so an offset of up to a whole cycle shows.
  final Duration timingCheckRange;
  final Duration timingCheckStep;

  /// Null when nothing could be compared (no body drawn or found).
  TrackingScore? score(
    ReferenceTrack reference,
    List<PoseScoreSample> samples, {
    required int clipWidth,
    required int clipHeight,
  }) {
    double distance(({double x, double y}) a, ({double x, double y}) b) {
      final dx = (a.x - b.x) * clipWidth;
      final dy = (a.y - b.y) * clipHeight;
      return math.sqrt(dx * dx + dy * dy);
    }

    List<double> errors(List<BodyLandmark> landmarks, Duration shift) => [
      for (final sample in samples)
        for (final landmark in landmarks)
          if (_drawn(sample.shown, landmark) case final drawn?)
            if (reference.positionOf(landmark, sample.videoTime - shift)
                case final real?)
              distance(drawn, real),
    ];

    // Angles are measured in clip pixels, so the picture's shape counts.
    final width = clipWidth.toDouble();
    final height = clipHeight.toDouble();
    final angleErrors = [
      for (final sample in samples)
        for (final angle in BodyAngle.values)
          if (angle.measure(
                (landmark) => _drawn(sample.shown, landmark),
                width: width,
                height: height,
              )
              case final drawn?)
            if (angle.measure(
                  (landmark) =>
                      reference.positionOf(landmark, sample.videoTime),
                  width: width,
                  height: height,
                )
                case final real?)
              (drawn - real).abs(),
    ];

    final handErrors = errors(hands, Duration.zero);
    if (handErrors.isEmpty) return null;
    final tolerancePx = toleranceShareOfHeight * clipHeight;
    return TrackingScore(
      samples: handErrors.length,
      handErrorPx: _mean(handErrors),
      handErrorP95Px: _percentile(handErrors, 0.95),
      bodyErrorPx: _mean(errors(body, Duration.zero)),
      handsWithinTolerance:
          handErrors.where((error) => error <= tolerancePx).length /
          handErrors.length,
      lagMs: _bestShift(
        (shift) => _mean(errors(hands, shift)),
        from: minLag,
        to: maxLag,
        step: lagStep,
      ).inMilliseconds,
      angleErrorDeg: angleErrors.isEmpty ? null : _mean(angleErrors),
      angleErrorP95Deg: angleErrors.isEmpty
          ? null
          : _percentile(angleErrors, 0.95),
      timingCheck: _timingCheck(
        reference,
        samples,
        handErrorsAt: (shift) => errors(hands, shift),
        tolerancePx: tolerancePx,
        clipWidth: clipWidth,
        clipHeight: clipHeight,
      ),
    );
  }

  TimingCheck _timingCheck(
    ReferenceTrack reference,
    List<PoseScoreSample> samples, {
    required List<double> Function(Duration shift) handErrorsAt,
    required double tolerancePx,
    required int clipWidth,
    required int clipHeight,
  }) {
    final shift = _bestShift(
      (shift) => _mean(handErrorsAt(shift)),
      from: -timingCheckRange,
      to: timingCheckRange,
      step: timingCheckStep,
    );
    final handErrors = handErrorsAt(shift);

    // The body joints seen in both, per moment, in clip pixels.
    ({double x, double y}) inPixels(({double x, double y}) point) =>
        (x: point.x * clipWidth, y: point.y * clipHeight);
    final moments = [
      for (final sample in samples)
        [
          for (final landmark in body)
            if (_drawn(sample.shown, landmark) case final drawn?)
              if (reference.positionOf(landmark, sample.videoTime - shift)
                  case final real?)
                (drawn: inPixels(drawn), real: inPixels(real)),
        ],
    ];
    final pairs = moments.expand((pairs) => pairs).toList();
    final sizeRatios = [
      for (final pairs in moments)
        if (pairs.length >= 2)
          if (_spread([for (final p in pairs) p.real]) case final real
              when real > 0)
            _spread([for (final p in pairs) p.drawn]) / real,
    ];

    return TimingCheck(
      bestShiftMs: shift.inMilliseconds,
      handsWithinTolerance: handErrors.isEmpty
          ? 0
          : handErrors.where((error) => error <= tolerancePx).length /
                handErrors.length,
      handErrorPx: _mean(handErrors),
      offsetXPx: _mean([for (final p in pairs) p.drawn.x - p.real.x]),
      offsetYPx: _mean([for (final p in pairs) p.drawn.y - p.real.y]),
      sizeRatio: sizeRatios.isEmpty ? null : _mean(sizeRatios),
    );
  }

  /// Average distance of [points] from their centre.
  static double _spread(List<({double x, double y})> points) {
    final centreX = _mean([for (final p in points) p.x]);
    final centreY = _mean([for (final p in points) p.y]);
    return _mean([
      for (final p in points)
        math.sqrt(math.pow(p.x - centreX, 2) + math.pow(p.y - centreY, 2)),
    ]);
  }

  Duration _bestShift(
    double Function(Duration shift) errorAt, {
    required Duration from,
    required Duration to,
    required Duration step,
  }) {
    // No shift unless another one is really better (a tie stays at zero).
    var best = Duration.zero;
    var bestError = from <= Duration.zero && Duration.zero <= to
        ? errorAt(Duration.zero)
        : double.infinity;
    for (var shift = from; shift <= to; shift += step) {
      final error = errorAt(shift);
      if (error < bestError) {
        bestError = error;
        best = shift;
      }
    }
    return best;
  }

  static ({double x, double y})? _drawn(BodyPose? pose, BodyLandmark landmark) {
    final point = pose?[landmark];
    if (point == null || !point.isVisible) return null;
    return (x: point.x, y: point.y);
  }

  static double _mean(List<double> values) =>
      values.isEmpty ? 0 : values.reduce((a, b) => a + b) / values.length;

  static double _percentile(List<double> values, double share) {
    final sorted = [...values]..sort();
    final index = ((sorted.length - 1) * share).round();
    return sorted[index];
  }
}
