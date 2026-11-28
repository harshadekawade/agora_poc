import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../controllers/pose_tracking_state.dart';
import '../providers/pose_providers.dart';
import 'skeleton_view.dart';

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
    return SkeletonView(pose: pose, isMirrored: isMirrored);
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
