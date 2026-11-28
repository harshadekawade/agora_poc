import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../domain/body_pose.dart';
import '../controllers/pose_tracking_state.dart';
import '../providers/pose_providers.dart';

/// Skeleton drawn over our own camera tile. Draws nothing while pose
/// tracking is off or no body is in view.
class PoseOverlay extends ConsumerWidget {
  const PoseOverlay({super.key, required this.isMirrored});

  /// The local preview of a front camera is mirrored, so the skeleton must
  /// be too.
  final bool isMirrored;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pose = ref.watch(
      poseTrackingControllerProvider.select((s) => s.isActive ? s.pose : null),
    );
    if (pose == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: CustomPaint(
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

/// Live pose rates for our own big tile. Sits in the tile's label column
/// (above the name), so the call's top bar never covers it.
class PoseStatsChip extends ConsumerWidget {
  const PoseStatsChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracking = ref.watch(poseTrackingControllerProvider);
    if (!tracking.isActive) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = switch (tracking.status) {
      PoseTrackingStatus.starting => PocStrings.poseLoading,
      _ => PocStrings.poseStats(
        processor: tracking.processor?.name.toUpperCase() ?? '',
        perSecond: tracking.detectionsPerSecond,
        inferenceMs: tracking.averageInferenceMs.round(),
        isBodyFound: tracking.pose != null,
      ),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          text,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: scheme.onSurface),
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
