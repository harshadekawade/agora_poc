import 'package:flutter/material.dart';

import '../../domain/body_pose.dart';

/// Draws [pose] over a video tile. Shared by our own tile and other
/// people's tiles, so both look and line up the same.
class SkeletonView extends StatelessWidget {
  const SkeletonView({super.key, required this.pose, required this.isMirrored});

  final BodyPose pose;

  /// True when the video under it is shown mirrored (our front camera).
  final bool isMirrored;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SkeletonPainter(
          pose: pose,
          isMirrored: isMirrored,
          lineColor: scheme.primary,
          jointColor: scheme.onPrimary,
        ),
      ),
    );
  }
}

/// Maps the model's 0–1 coordinates onto the tile. The video fills the
/// tile and is cropped to fit ("cover"), so the same crop is applied here.
class _SkeletonPainter extends CustomPainter {
  _SkeletonPainter({
    required this.pose,
    required this.isMirrored,
    required this.lineColor,
    required this.jointColor,
  });

  /// Below this the model is guessing (e.g. a joint out of frame).
  static const _minVisibility = 0.5;
  static const _lineWidth = 4.0;
  static const _jointRadius = 4.0;

  final BodyPose pose;
  final bool isMirrored;
  final Color lineColor;
  final Color jointColor;

  @override
  void paint(Canvas canvas, Size size) {
    final imageWidth = pose.imageWidth.toDouble();
    final imageHeight = pose.imageHeight.toDouble();
    if (imageWidth <= 0 || imageHeight <= 0) return;
    final scale = [
      size.width / imageWidth,
      size.height / imageHeight,
    ].reduce((a, b) => a > b ? a : b);
    final dx = (size.width - imageWidth * scale) / 2;
    final dy = (size.height - imageHeight * scale) / 2;

    Offset? toCanvas(BodyLandmark landmark) {
      final point = pose[landmark];
      if (point.visibility < _minVisibility) return null;
      final x = point.x * imageWidth * scale + dx;
      final y = point.y * imageHeight * scale + dy;
      return Offset(isMirrored ? size.width - x : x, y);
    }

    final line = Paint()
      ..color = lineColor
      ..strokeWidth = _lineWidth
      ..strokeCap = StrokeCap.round;
    final joint = Paint()..color = jointColor;
    final drawn = <BodyLandmark>{};
    for (final (from, to) in BodyPose.skeleton) {
      final a = toCanvas(from);
      final b = toCanvas(to);
      if (a == null || b == null) continue;
      canvas.drawLine(a, b, line);
      drawn
        ..add(from)
        ..add(to);
    }
    for (final landmark in drawn) {
      final at = toCanvas(landmark);
      if (at != null) canvas.drawCircle(at, _jointRadius, joint);
    }
  }

  @override
  bool shouldRepaint(_SkeletonPainter old) =>
      old.pose != pose || old.isMirrored != isMirrored;
}
