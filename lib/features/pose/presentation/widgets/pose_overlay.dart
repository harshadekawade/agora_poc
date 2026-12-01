import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../../call/presentation/providers/call_providers.dart';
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
    final isActive = ref.watch(
      poseTrackingControllerProvider.select((s) => s.isActive),
    );
    if (!isActive) return const SizedBox.shrink();
    // Kept mounted with no body while tracking runs, so a body lost for a
    // moment is held rather than flickering.
    return SkeletonView(
      sample: ref.watch(poseTrackingControllerProvider.select((s) => s.sample)),
      clock: ref.watch(poseClockProvider),
      isMirrored: isMirrored,
      isSmoothed: ref.watch(poseSettingsProvider.select((s) => s.isSmoothed)),
      areAnglesShown: ref.watch(
        poseSettingsProvider.select((s) => s.areAnglesShown),
      ),
    );
  }
}

/// Live pose rates on a big tile: our own camera's, or (with [trackedUid])
/// those of the person we track. Sits in the tile's label column (above
/// the name), so the call's top bar never covers it.
class PoseStatsChip extends ConsumerWidget {
  const PoseStatsChip({super.key, this.trackedUid});

  /// The tile's person, when it is not our own camera.
  final int? trackedUid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = trackedUid;
    final isTracked =
        uid != null &&
        ref.watch(
          callControllerProvider.select((call) => call.trackedUid == uid),
        );
    if (uid != null && !isTracked) return const SizedBox.shrink();
    final tracking = ref.watch(
      isTracked ? trackedPoseProvider : poseTrackingControllerProvider,
    );
    if (!tracking.isActive) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final text = switch (tracking.status) {
      PoseTrackingStatus.starting => PocStrings.poseLoading,
      _ when isTracked => PocStrings.trackingStats(
        processor: tracking.processor?.name.toUpperCase() ?? '',
        perSecond: tracking.detectionsPerSecond,
        inferenceMs: tracking.averageInferenceMs.round(),
        latencyMs: tracking.averageLatencyMs.round(),
        isBodyFound: tracking.pose != null,
      ),
      _ => PocStrings.poseStats(
        processor: tracking.processor?.name.toUpperCase() ?? '',
        perSecond: tracking.detectionsPerSecond,
        inferenceMs: tracking.averageInferenceMs.round(),
        latencyMs: tracking.averageLatencyMs.round(),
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
