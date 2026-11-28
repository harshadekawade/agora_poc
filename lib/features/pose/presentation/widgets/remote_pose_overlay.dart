import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/pose_providers.dart';
import 'skeleton_view.dart';

/// Skeleton of another participant, drawn over their video from the pose
/// their phone sends. Draws nothing when they send none.
class RemotePoseOverlay extends ConsumerWidget {
  const RemotePoseOverlay({super.key, required this.uid});

  final int uid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pose = ref.watch(remotePoseProvider.select((poses) => poses[uid]));
    if (pose == null) return const SizedBox.shrink();
    // Video from others arrives unmirrored, like the frames the pose came
    // from, so no flip is needed here.
    return SkeletonView(pose: pose, isMirrored: false);
  }
}
