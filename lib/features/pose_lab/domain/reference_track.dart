import 'package:flutter/foundation.dart';

import '../../pose/domain/body_pose.dart';

/// The body found in one frame of a clip during the reference pass.
@immutable
class ReferenceFrame {
  const ReferenceFrame({required this.at, required this.pose});

  /// Position of the frame in the clip.
  final Duration at;

  /// Null when no body was found in that frame.
  final BodyPose? pose;
}

/// Where each joint really is throughout a clip: every frame analysed
/// without time pressure, so live tracking can be scored against it.
class ReferenceTrack {
  ReferenceTrack(List<ReferenceFrame> frames)
    : frames = List.unmodifiable(
        [...frames]..sort((a, b) => a.at.compareTo(b.at)),
      );

  final List<ReferenceFrame> frames;

  /// Size of the analysed pictures (0 × 0 when no body was ever found).
  ({int width, int height}) get imageSize {
    for (final frame in frames) {
      final pose = frame.pose;
      if (pose != null) {
        return (width: pose.imageWidth, height: pose.imageHeight);
      }
    }
    return (width: 0, height: 0);
  }

  /// Frames per second of the clip (0 with fewer than two frames).
  double get framesPerSecond {
    if (frames.length < 2) return 0;
    final span = frames.last.at - frames.first.at;
    return span <= Duration.zero
        ? 0
        : (frames.length - 1) *
              Duration.microsecondsPerSecond /
              span.inMicroseconds;
  }

  /// Share (0–1) of frames with a body: a clip the model mostly misses is
  /// no use as a test.
  double get bodyFoundShare => frames.isEmpty
      ? 0
      : frames.where((frame) => frame.pose != null).length / frames.length;

  /// Where [landmark] is at [time] (0–1 of the picture), interpolated
  /// between the frames around it; null where either frame did not see it.
  ({double x, double y})? positionOf(BodyLandmark landmark, Duration time) {
    if (frames.isEmpty) return null;
    final after = _firstIndexAtOrAfter(time);
    if (after == 0) return _visible(frames.first, landmark);
    if (after == frames.length) return _visible(frames.last, landmark);
    final next = frames[after];
    final previous = frames[after - 1];
    final a = _visible(previous, landmark);
    final b = _visible(next, landmark);
    if (a == null || b == null) return null;
    final span = (next.at - previous.at).inMicroseconds;
    final t = span <= 0 ? 0.0 : (time - previous.at).inMicroseconds / span;
    return (x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t);
  }

  int _firstIndexAtOrAfter(Duration time) {
    var low = 0;
    var high = frames.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (frames[middle].at < time) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  static ({double x, double y})? _visible(
    ReferenceFrame frame,
    BodyLandmark landmark,
  ) {
    final point = frame.pose?[landmark];
    if (point == null || !point.isVisible) return null;
    return (x: point.x, y: point.y);
  }
}
