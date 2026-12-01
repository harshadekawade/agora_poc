import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'body_pose.dart';

/// Tuning for [PoseRhythm]. Coordinates are 0–1 of the picture.
@immutable
class PoseRhythmConfig {
  const PoseRhythmConfig({
    this.history = const Duration(seconds: 5),
    this.shortestRep = const Duration(milliseconds: 400),
    this.longestRep = const Duration(milliseconds: 2500),
    this.gridStep = const Duration(milliseconds: 40),
    this.lockAt = 0.8,
    this.unlockBelow = 0.6,
    this.minMovement = 0.02,
    this.maxLead = const Duration(milliseconds: 250),
    this.easeIn = const Duration(milliseconds: 300),
  });

  /// How much movement is kept. A rep is only looked for when at least two
  /// of it fit, so this also caps the longest rep found.
  final Duration history;

  /// Rep lengths looked for.
  final Duration shortestRep;
  final Duration longestRep;

  /// Detections come at uneven times; they are resampled to this grid before
  /// they are compared.
  final Duration gridStep;

  /// How alike two reps must be (0–1, a correlation) to start following
  /// the rhythm, and below which it stops. The gap keeps it from flickering.
  final double lockAt;
  final double unlockBelow;

  /// A joint that moves less than this (spread of its position) is left out
  /// of the rep search, so jitter on a still body never looks like a rhythm.
  final double minMovement;

  /// Predict at most this far past the latest detection. Further than speed
  /// prediction allows, since the last rep shows the turns ahead.
  final Duration maxLead;

  /// After locking on, the rhythm takes over from speed prediction
  /// gradually over this long, so the skeleton does not jump.
  final Duration easeIn;
}

/// Follows a repeated movement (jumping jacks, high knees) and predicts each
/// joint from what it did one rep earlier.
///
/// Speed-based prediction overshoots every turn of a fast back-and-forth
/// move: it learns of a turn only a detection after it happened. The
/// previous rep already shows the turn, so the change a joint made over the
/// same stretch one rep ago is added to its latest detection:
///
///   now ≈ latest + (one rep before now − one rep before latest)
///
/// The rep length is found by comparing the recent movement of the limbs
/// with itself shifted in time (autocorrelation). Nothing is predicted until
/// two similar reps are seen; see [isLocked].
class PoseRhythm {
  PoseRhythm([this.config = const PoseRhythmConfig()]);

  final PoseRhythmConfig config;

  /// The limbs, which carry the rhythm; the face and torso barely move.
  static const _limbs = [
    BodyLandmark.leftElbow,
    BodyLandmark.rightElbow,
    BodyLandmark.leftWrist,
    BodyLandmark.rightWrist,
    BodyLandmark.leftKnee,
    BodyLandmark.rightKnee,
    BodyLandmark.leftAnkle,
    BodyLandmark.rightAnkle,
  ];

  /// Of the strongest match, how close a shorter rep length must come to be
  /// preferred: a rhythm of one rep also matches at two reps.
  static const _shortestPeakShare = 0.9;

  /// Between no shift and one rep, a real back-and-forth goes out of step
  /// with itself (its match falls below this); a slow, smooth move only
  /// fades a little, and must not pass for a short rep.
  static const _outOfStepBelow = 0.3;

  /// Oldest first.
  final _samples = <({Duration at, List<PosePoint> points})>[];
  Duration? _rep;
  double _match = 0;
  Duration? _lockedAt;

  /// Whether the movement repeats clearly enough to predict from.
  bool get isLocked => _lockedAt != null;

  /// The rep length found by the latest search, locked on or not.
  Duration? get rep => _rep;

  /// How alike the last two reps were (0–1); 0 when none was found.
  double get match => _match;

  /// Records the body seen at [at]. Bodies must come in time order; an
  /// older one is ignored.
  void add(BodyPose pose, Duration at) {
    if (_samples.isNotEmpty && at <= _samples.last.at) return;
    _samples.add((at: at, points: pose.points));
    final oldest = at - config.history;
    final firstKept = _samples.indexWhere((sample) => sample.at >= oldest);
    if (firstKept > 0) _samples.removeRange(0, firstKept);
    _update(at);
  }

  /// Forgets everything, e.g. when the body is lost.
  void clear() {
    _samples.clear();
    _rep = null;
    _match = 0;
    _lockedAt = null;
  }

  /// How much the rhythm should count at [now]: 0 when not locked, rising
  /// to 1 over [PoseRhythmConfig.easeIn] after locking on.
  double weightAt(Duration now) {
    final lockedAt = _lockedAt;
    if (lockedAt == null) return 0;
    final easeIn = config.easeIn;
    if (easeIn <= Duration.zero) return 1;
    return ((now - lockedAt).inMicroseconds / easeIn.inMicroseconds).clamp(
      0.0,
      1.0,
    );
  }

  /// Every joint of [latest] (seen at [latestAt]) moved on to [now] the way
  /// it moved one rep earlier; null when not locked.
  List<PosePoint>? predict(BodyPose latest, Duration latestAt, Duration now) {
    final rep = _rep;
    if (!isLocked || rep == null) return null;
    final lead = now - latestAt;
    final target =
        latestAt +
        (lead < Duration.zero
            ? Duration.zero
            : (lead > config.maxLead ? config.maxLead : lead));
    final from = latestAt - rep;
    final to = target - rep;
    return [
      for (var i = 0; i < latest.points.length; i++)
        _moved(latest.points[i], i, from, to),
    ];
  }

  PosePoint _moved(PosePoint point, int joint, Duration from, Duration to) =>
      PosePoint(
        x:
            point.x +
            _valueAt(joint, isX: true, to) -
            _valueAt(joint, isX: true, from),
        y:
            point.y +
            _valueAt(joint, isX: false, to) -
            _valueAt(joint, isX: false, from),
        z: point.z,
        visibility: point.visibility,
      );

  void _update(Duration latestAt) {
    final found = _findRep(latestAt);
    _rep = found?.rep;
    _match = found?.match ?? 0;
    if (isLocked) {
      if (_match < config.unlockBelow) _lockedAt = null;
    } else if (_match >= config.lockAt) {
      _lockedAt = latestAt;
    }
  }

  /// The rep length whose shift makes the recent limb movement match itself
  /// best, and how well it matches.
  ({Duration rep, double match})? _findRep(Duration latestAt) {
    final step = config.gridStep.inMicroseconds;
    final span = (latestAt - _samples.first.at).inMicroseconds;
    final count = span ~/ step + 1;
    final shortest = (config.shortestRep.inMicroseconds / step).ceil();
    // At least two reps must fit in what was seen.
    final longest = math.min(
      config.longestRep.inMicroseconds ~/ step,
      (count - 1) ~/ 2,
    );
    if (longest <= shortest) return null;

    final start = latestAt - Duration(microseconds: step * (count - 1));
    final signals = <Float64List>[];
    for (final limb in _limbs) {
      for (final isX in const [true, false]) {
        final values = Float64List(count);
        for (var k = 0; k < count; k++) {
          values[k] = _valueAt(
            limb.index,
            isX: isX,
            start + Duration(microseconds: step * k),
          );
        }
        if (_removeTrend(values) >= config.minMovement) signals.add(values);
      }
    }
    if (signals.isEmpty) return null;

    final matches = Float64List(longest + 2);
    var best = 0.0;
    // From the smallest shift, to see the movement go out of step.
    for (var lag = 1; lag <= longest + 1; lag++) {
      matches[lag] = _matchAt(signals, lag);
      if (lag >= shortest && lag <= longest) {
        best = math.max(best, matches[lag]);
      }
    }
    if (best <= 0) return null;
    var lowest = double.infinity;
    for (var lag = 1; lag <= longest; lag++) {
      final match = matches[lag];
      lowest = math.min(lowest, match);
      if (lag < shortest) continue;
      // A real peak, not the edge of the range still falling from no shift.
      final isPeak = match > matches[lag - 1] && match >= matches[lag + 1];
      if (!isPeak ||
          lowest > _outOfStepBelow ||
          match < best * _shortestPeakShare) {
        continue;
      }
      return (
        rep: Duration(
          microseconds: (_refine(matches, lag, shortest) * step).round(),
        ),
        match: match,
      );
    }
    return null;
  }

  /// Correlation of every signal with itself [lag] grid steps later.
  static double _matchAt(List<Float64List> signals, int lag) {
    var product = 0.0;
    var early = 0.0;
    var late = 0.0;
    for (final values in signals) {
      for (var k = 0; k + lag < values.length; k++) {
        final a = values[k];
        final b = values[k + lag];
        product += a * b;
        early += a * a;
        late += b * b;
      }
    }
    return early <= 0 || late <= 0 ? 0 : product / math.sqrt(early * late);
  }

  /// The peak between grid steps, from a parabola through its neighbours.
  static double _refine(Float64List matches, int lag, int shortest) {
    if (lag <= shortest || lag + 1 >= matches.length) return lag.toDouble();
    final before = matches[lag - 1];
    final at = matches[lag];
    final after = matches[lag + 1];
    final curve = before - 2 * at + after;
    if (curve >= 0) return lag.toDouble();
    return lag + ((before - after) / (2 * curve)).clamp(-0.5, 0.5);
  }

  /// Takes the straight-line trend out of [values] (so drifting across the
  /// picture is not a rhythm) and returns the spread that is left.
  static double _removeTrend(Float64List values) {
    final count = values.length;
    final middle = (count - 1) / 2;
    var mean = 0.0;
    for (final value in values) {
      mean += value;
    }
    mean /= count;
    var slopeTop = 0.0;
    var slopeBottom = 0.0;
    for (var k = 0; k < count; k++) {
      slopeTop += (k - middle) * (values[k] - mean);
      slopeBottom += (k - middle) * (k - middle);
    }
    final slope = slopeBottom == 0 ? 0.0 : slopeTop / slopeBottom;
    var squares = 0.0;
    for (var k = 0; k < count; k++) {
      values[k] -= mean + slope * (k - middle);
      squares += values[k] * values[k];
    }
    return math.sqrt(squares / count);
  }

  /// [joint]'s x or y at [time], between the detections around it (the
  /// nearest one outside the recorded span).
  double _valueAt(int joint, Duration time, {required bool isX}) {
    double coordinate(int index) {
      final point = _samples[index].points[joint];
      return isX ? point.x : point.y;
    }

    if (time <= _samples.first.at) return coordinate(0);
    final last = _samples.length - 1;
    if (time >= _samples[last].at) return coordinate(last);
    var low = 0;
    var high = last;
    while (high - low > 1) {
      final middle = (low + high) ~/ 2;
      if (_samples[middle].at <= time) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final from = _samples[low].at;
    final span = (_samples[high].at - from).inMicroseconds;
    final share = (time - from).inMicroseconds / span;
    return coordinate(low) + (coordinate(high) - coordinate(low)) * share;
  }
}
