import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/presentation/providers/call_providers.dart';
import '../providers/pose_providers.dart';
import 'skeleton_view.dart';

/// Skeleton of another participant, drawn over their video: found here if
/// we track their movement, otherwise from the pose their phone sends.
/// Draws nothing when there is none.
class RemotePoseOverlay extends ConsumerWidget {
  const RemotePoseOverlay({
    super.key,
    required this.uid,
    this.fit = BoxFit.cover,
  });

  final int uid;

  /// How the video under it fills the tile.
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isTracked = ref.watch(
      callControllerProvider.select((call) => call.trackedUid == uid),
    );
    final sample = isTracked
        ? ref.watch(trackedPoseProvider.select((s) => s.sample))
        : ref.watch(remotePoseProvider.select((poses) => poses[uid]));
    final isSmoothed = ref.watch(
      poseSettingsProvider.select((s) => s.isSmoothed),
    );
    // Video from others arrives unmirrored, like the frames the pose came
    // from, so no flip is needed here. Kept mounted with no body, so a body
    // lost for a moment is held rather than flickering.
    return SkeletonView(
      // A new source (tracked here ↔ sent by them) starts a fresh motion.
      key: ValueKey(isTracked),
      sample: sample,
      clock: ref.watch(poseClockProvider),
      isMirrored: false,
      isSmoothed: isSmoothed,
      areAnglesShown: ref.watch(
        poseSettingsProvider.select((s) => s.areAnglesShown),
      ),
      fit: fit,
    );
  }
}
