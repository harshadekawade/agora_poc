import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/presentation/providers/call_providers.dart';

/// The test clip as the lab plays it (whole picture, letterboxed). Empty
/// until the first clip has been opened.
class AgoraTestClipView extends ConsumerWidget {
  const AgoraTestClipView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(agoraEngineHostProvider).testClipPlayer;
    if (player == null) return const SizedBox.shrink();
    return AgoraVideoView(controller: player);
  }
}
