import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'body_pose.dart';
import 'pose_rhythm.dart';

/// Tuning for [PoseMotion]. Coordinates are 0–1 of the picture, so speeds
/// are "picture widths per second".
@immutable
class PoseMotionConfig {
  const PoseMotionConfig({
    this.minCutoffHz = 1.5,
    this.speedCoefficient = 8,
    this.speedCutoffHz = 3,
    this.maxLead = const Duration(milliseconds: 150),
    this.maxShift = 0.1,
    this.holdFor = const Duration(milliseconds: 200),
    this.turnCooldown = Duration.zero,
    this.brakeWhenSlowing = false,
    this.rangeWindow = Duration.zero,
    this.rangeMargin = 0.02,
    this.rhythm,
  });

  /// Smoothing while still: lower hides more jitter but drags more.
  final double minCutoffHz;

  /// How fast smoothing relaxes with speed, so fast moves are not dragged.
  final double speedCoefficient;

  /// Smoothing of the speed estimate itself.
  final double speedCutoffHz;

  /// Predict at most this far past the frame (about one detection's delay):
  /// further guesses overshoot more than they help.
  final Duration maxLead;

  /// Never move a predicted joint further than this from where it was seen.
  final double maxShift;

  /// A joint (or the whole body) that drops out is kept where it was last
  /// seen this long: a blurred frame during a fast move should not make the
  /// skeleton flicker.
  final Duration holdFor;

  /// After a joint changes direction, prediction is off, then eases back in
  /// over this long (zero: never held back). Prediction helps steady moves
  /// but overshoots back-and-forth ones whose direction flips every few
  /// hundred milliseconds. Off by default: in the pose lab (Samsung M05,
  /// 9 clips, 30 Nov 2026) a 400 ms cool-down only helped portrait jumping
  /// jacks (236 → 227 px; raw 197) and was equal or slightly worse on the
  /// rest (high knees 25 → 27 px). At ~8 checks a second fast turns cannot
  /// be predicted; only more checks help there.
  final Duration turnCooldown;

  /// When a joint is slowing down, predict it slowing at the same rate and
  /// stopping, instead of carrying on at full speed past its turn.
  /// Back-and-forth moves (jumping jacks) slow into every turn, so this
  /// acts before the turn, where [turnCooldown] only acts after it.
  final bool brakeWhenSlowing;

  /// Never predict a joint past the furthest it went within this recent
  /// window (plus [rangeMargin]); zero: no cap. In a repeated move a hand
  /// is not drawn beyond where it reached in the last reps.
  final Duration rangeWindow;

  /// How far past its recent range a joint may still be predicted (0–1 of
  /// the picture), so a move that grows a little is not held back.
  final double rangeMargin;

  /// Follow repeated movements ([PoseRhythm]): once two similar reps are
  /// seen, joints are predicted from the previous rep instead of from their
  /// speed. Null: off.
  final PoseRhythmConfig? rhythm;
}

/// Turns the poses found a few times a second into a skeleton that can be
/// drawn every screen frame, close to where the body is now.
///
/// - Smooths each joint with a One Euro filter (Casiez et al., CHI 2012):
///   strong when still, almost none when moving fast, so it removes jitter
///   without adding drag.
/// - Predicts from each joint's speed how far it moved since its frame
///   (capped by [PoseMotionConfig.maxLead] and [PoseMotionConfig.maxShift]),
///   which hides the model's delay. A joint that reverses direction stops
///   predicting at once, so the skeleton does not shoot past a turning hand,
///   and (with [PoseMotionConfig.turnCooldown]) eases back in only once the
///   movement is steady again. Optionally a slowing joint is predicted to
///   stop ([PoseMotionConfig.brakeWhenSlowing]) and no joint is predicted
///   past its recent range ([PoseMotionConfig.rangeWindow]).
/// - Optionally ([PoseMotionConfig.rhythm]) follows a repeated movement and
///   predicts from the previous rep, which shows the turns ahead.
/// - Holds joints, and the whole body, that drop out briefly.
class PoseMotion {
  PoseMotion({this.config = const PoseMotionConfig()})
    : _joints = [for (final _ in BodyLandmark.values) _Joint(config)],
      _rhythm = switch (config.rhythm) {
        final PoseRhythmConfig rhythm => PoseRhythm(rhythm),
        null => null,
      };

  final PoseMotionConfig config;
  final List<_Joint> _joints;
  final PoseRhythm? _rhythm;

  /// Whether a repeated movement is being followed (see
  /// [PoseMotionConfig.rhythm]).
  bool get isFollowingRhythm => _rhythm?.isLocked ?? false;

  /// The rep length being followed, if any.
  Duration? get rhythmRep => isFollowingRhythm ? _rhythm?.rep : null;

  BodyPose? _latest;
  Duration? _latestAt;
  Duration? _lostAt;

  /// Feeds the next pose found. Poses must come in the order they were
  /// taken; an older one is ignored.
  void add(TimedPose sample) {
    final latestAt = _latestAt;
    if (latestAt != null && sample.takenAt < latestAt) return;
    final pose = sample.pose;
    final latest = _latest;
    if (latest != null &&
        (latest.imageWidth != pose.imageWidth ||
            latest.imageHeight != pose.imageHeight)) {
      _resetJoints();
    }
    final seen = BodyPose(
      imageWidth: pose.imageWidth,
      imageHeight: pose.imageHeight,
      points: [
        for (var i = 0; i < _joints.length; i++)
          _joints[i].take(pose.points[i], sample.takenAt),
      ],
    );
    _rhythm?.add(seen, sample.takenAt);
    _latest = seen;
    _latestAt = sample.takenAt;
    _lostAt = null;
  }

  /// No body in the latest frame, taken [at]. A rhythm is let go: the
  /// movement during the gap is unknown.
  void markLost(Duration at) {
    _lostAt ??= at;
    _rhythm?.clear();
  }

  /// Forgets everything, e.g. when the tracked person changes.
  void clear() {
    _latest = null;
    _latestAt = null;
    _lostAt = null;
    _resetJoints();
  }

  /// The body as it most likely is at [now], or null when there is none to
  /// show.
  BodyPose? at(Duration now) {
    final latest = _latest;
    final latestAt = _latestAt;
    if (latest == null || latestAt == null) return null;
    final lostAt = _lostAt;
    if (lostAt != null) {
      // Held still where last seen, then gone.
      return now - lostAt <= config.holdFor ? latest : null;
    }
    final lead = _seconds(
      _clamp(now - latestAt, Duration.zero, config.maxLead),
    );
    final bySpeed = lead == 0
        ? latest
        : BodyPose(
            imageWidth: latest.imageWidth,
            imageHeight: latest.imageHeight,
            points: [
              for (var i = 0; i < _joints.length; i++)
                _joints[i].predict(latest.points[i], lead, now),
            ],
          );
    return _byRhythm(bySpeed, latest, latestAt, now) ?? bySpeed;
  }

  /// [bySpeed] moved toward the rhythm's prediction as the rhythm takes
  /// over; null when no rhythm is followed. Held or unseen joints keep
  /// [bySpeed], which leaves them where they were seen.
  BodyPose? _byRhythm(
    BodyPose bySpeed,
    BodyPose latest,
    Duration latestAt,
    Duration now,
  ) {
    final rhythm = _rhythm;
    final points = rhythm?.predict(latest, latestAt, now);
    if (rhythm == null || points == null) return null;
    final weight = rhythm.weightAt(now);
    return BodyPose(
      imageWidth: latest.imageWidth,
      imageHeight: latest.imageHeight,
      points: [
        for (var i = 0; i < _joints.length; i++)
          _joints[i]._isHeld || !latest.points[i].isVisible
              ? bySpeed.points[i]
              : _mix(bySpeed.points[i], points[i], weight),
      ],
    );
  }

  static PosePoint _mix(PosePoint from, PosePoint to, double weight) =>
      PosePoint(
        x: from.x + (to.x - from.x) * weight,
        y: from.y + (to.y - from.y) * weight,
        z: from.z,
        visibility: from.visibility,
      );

  void _resetJoints() {
    for (final joint in _joints) {
      joint.reset();
    }
    _rhythm?.clear();
  }

  static Duration _clamp(Duration value, Duration low, Duration high) =>
      value < low ? low : (value > high ? high : value);
}

double _seconds(Duration duration) =>
    duration.inMicroseconds / Duration.microsecondsPerSecond;

/// One joint: its x and y filters, and the last place it was seen.
class _Joint {
  _Joint(this.config)
    : _x = _OneEuroFilter(config),
      _y = _OneEuroFilter(config),
      _xRange = _RecentRange(config.rangeWindow),
      _yRange = _RecentRange(config.rangeWindow);

  final PoseMotionConfig config;
  final _OneEuroFilter _x;
  final _OneEuroFilter _y;
  final _RecentRange _xRange;
  final _RecentRange _yRange;

  PosePoint? _lastSeen;
  Duration? _lastSeenAt;

  /// Held (not seen in the latest frame), so it must not be predicted.
  bool _isHeld = false;

  PosePoint take(PosePoint point, Duration at) {
    if (point.isVisible) {
      _isHeld = false;
      final seen = PosePoint(
        x: _x.filter(point.x, at),
        y: _y.filter(point.y, at),
        z: point.z,
        visibility: point.visibility,
      );
      _xRange.add(seen.x, at);
      _yRange.add(seen.y, at);
      _lastSeen = seen;
      _lastSeenAt = at;
      return seen;
    }
    final lastSeen = _lastSeen;
    final lastSeenAt = _lastSeenAt;
    if (lastSeen != null &&
        lastSeenAt != null &&
        at - lastSeenAt <= config.holdFor) {
      _isHeld = true;
      return lastSeen;
    }
    reset();
    return point;
  }

  PosePoint predict(PosePoint point, double leadSeconds, Duration now) {
    if (_isHeld || !point.isVisible) return point;
    return PosePoint(
      x: _predictAxis(_x, _xRange, point.x, leadSeconds, now),
      y: _predictAxis(_y, _yRange, point.y, leadSeconds, now),
      z: point.z,
      visibility: point.visibility,
    );
  }

  double _predictAxis(
    _OneEuroFilter axis,
    _RecentRange range,
    double seen,
    double leadSeconds,
    Duration now,
  ) {
    final shift = _travel(
      axis,
      leadSeconds,
    ).clamp(-config.maxShift, config.maxShift);
    final predicted = seen + shift * _steadiness(axis.lastTurnAt, now);
    return range.clamp(predicted, config.rangeMargin);
  }

  /// How far the joint moves in [seconds]: at its current speed, or, when
  /// braking and it is slowing down, slowing at the same rate until it
  /// stops (never past the stop, never backwards).
  double _travel(_OneEuroFilter axis, double seconds) {
    final speed = axis.speed;
    final acceleration = axis.acceleration;
    if (!config.brakeWhenSlowing || speed * acceleration >= 0) {
      return speed * seconds;
    }
    final untilStop = math.min(seconds, -speed / acceleration);
    return speed * untilStop + acceleration * untilStop * untilStop / 2;
  }

  /// 0 just after a turn, rising to 1 over the cool-down.
  double _steadiness(Duration? lastTurnAt, Duration now) {
    final cooldown = config.turnCooldown;
    if (cooldown <= Duration.zero || lastTurnAt == null) return 1;
    return ((now - lastTurnAt).inMicroseconds / cooldown.inMicroseconds).clamp(
      0.0,
      1.0,
    );
  }

  void reset() {
    _x.reset();
    _y.reset();
    _xRange.reset();
    _yRange.reset();
    _lastSeen = null;
    _lastSeenAt = null;
    _isHeld = false;
  }
}

/// One Euro filter for one coordinate, also exposing its smoothed speed.
class _OneEuroFilter {
  _OneEuroFilter(this.config);

  final PoseMotionConfig config;
  double? _value;
  Duration? _at;
  double _speed = 0;
  Duration? _lastTurnAt;

  /// The unsmoothed speed between the last two values, for [acceleration].
  double? _rawSpeed;
  double _acceleration = 0;

  /// Units per second, smoothed.
  double get speed => _speed;

  /// Units per second², smoothed like [speed]. Unlike [speed] it is not
  /// reset at a turn: slowing into a turn is what it is there to show.
  double get acceleration => _acceleration;

  /// When the movement last changed direction, if it has.
  Duration? get lastTurnAt => _lastTurnAt;

  double filter(double value, Duration at) {
    final previous = _value;
    final previousAt = _at;
    _at = at;
    if (previous == null || previousAt == null || at <= previousAt) {
      _value = value;
      _speed = 0;
      _rawSpeed = null;
      _acceleration = 0;
      return value;
    }
    final seconds = _seconds(at - previousAt);
    final rawSpeed = (value - previous) / seconds;
    final previousRawSpeed = _rawSpeed;
    if (previousRawSpeed != null) {
      final rawAcceleration = (rawSpeed - previousRawSpeed) / seconds;
      _acceleration +=
          _alpha(config.speedCutoffHz, seconds) *
          (rawAcceleration - _acceleration);
    }
    _rawSpeed = rawSpeed;
    // Turned round: the old speed would push the skeleton the wrong way.
    if (rawSpeed * _speed < 0) {
      _speed = 0;
      _lastTurnAt = at;
    }
    _speed += _alpha(config.speedCutoffHz, seconds) * (rawSpeed - _speed);
    final cutoff = config.minCutoffHz + config.speedCoefficient * _speed.abs();
    final smoothed = previous + _alpha(cutoff, seconds) * (value - previous);
    _value = smoothed;
    return smoothed;
  }

  void reset() {
    _value = null;
    _at = null;
    _speed = 0;
    _lastTurnAt = null;
    _rawSpeed = null;
    _acceleration = 0;
  }

  /// Weight of a new value for a low-pass filter at [cutoffHz].
  static double _alpha(double cutoffHz, double seconds) {
    final timeConstant = 1 / (2 * math.pi * cutoffHz);
    return 1 / (1 + timeConstant / seconds);
  }
}

/// The lowest and highest one coordinate went within a recent window.
class _RecentRange {
  _RecentRange(this.window);

  /// Zero or less: nothing is kept and nothing is capped.
  final Duration window;
  final _seen = Queue<(Duration, double)>();
  double _low = double.infinity;
  double _high = double.negativeInfinity;

  void add(double value, Duration at) {
    if (window <= Duration.zero) return;
    _seen.addLast((at, value));
    while (at - _seen.first.$1 > window) {
      _seen.removeFirst();
    }
    // Recomputed per detection (a few dozen values), not per drawn frame.
    _low = double.infinity;
    _high = double.negativeInfinity;
    for (final (_, seen) in _seen) {
      _low = math.min(_low, seen);
      _high = math.max(_high, seen);
    }
  }

  /// [value] kept within the range, widened by [margin]; unchanged when
  /// nothing was seen.
  double clamp(double value, double margin) =>
      _seen.isEmpty ? value : value.clamp(_low - margin, _high + margin);

  void reset() {
    _seen.clear();
    _low = double.infinity;
    _high = double.negativeInfinity;
  }
}
