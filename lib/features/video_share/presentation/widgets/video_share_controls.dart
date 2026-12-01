import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../controllers/video_share_state.dart';
import '../providers/video_share_providers.dart';

/// The sharer's strip under the top bar: what is shared, play/pause, a
/// progress slider and Stop. Also says when a video could not be shared.
/// Draws nothing otherwise.
class VideoShareControls extends ConsumerWidget {
  const VideoShareControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final share = ref.watch(videoShareControllerProvider);
    if (share.hasFailed) return const _FailedStrip();
    if (!share.isSharing) return const SizedBox.shrink();
    return _ControlsStrip(share: share);
  }
}

class _ControlsStrip extends ConsumerWidget {
  const _ControlsStrip({required this.share});

  final VideoShareState share;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final controller = ref.read(videoShareControllerProvider.notifier);
    final foreground = scheme.onPrimaryContainer;
    final isOpen = share.duration > Duration.zero;
    final title = isOpen
        ? share.video?.title ?? PocStrings.exerciseVideo
        : PocStrings.openingVideo;

    return _Strip(
      background: scheme.primaryContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.video_library, size: 18, color: foreground),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: foreground),
                ),
              ),
              IconButton(
                tooltip: share.isPlaying
                    ? PocStrings.pauseVideo
                    : PocStrings.playVideo,
                color: foreground,
                onPressed: isOpen ? controller.togglePlay : null,
                icon: Icon(share.isPlaying ? Icons.pause : Icons.play_arrow),
              ),
              TextButton(
                onPressed: controller.stop,
                child: const Text(PocStrings.stopSharing),
              ),
            ],
          ),
          if (isOpen)
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: share.position.inMilliseconds
                        .clamp(0, share.duration.inMilliseconds)
                        .toDouble(),
                    max: share.duration.inMilliseconds.toDouble(),
                    onChanged: (value) =>
                        controller.seek(Duration(milliseconds: value.round())),
                  ),
                ),
                Text(
                  PocStrings.videoProgress(share.position, share.duration),
                  style: textTheme.labelSmall?.copyWith(color: foreground),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _FailedStrip extends ConsumerWidget {
  const _FailedStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = scheme.onErrorContainer;
    return _Strip(
      background: scheme.errorContainer,
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 18, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              PocStrings.videoShareFailed,
              style: TextStyle(color: foreground),
            ),
          ),
          TextButton(
            onPressed: ref
                .read(videoShareControllerProvider.notifier)
                .dismissFailure,
            child: const Text(PocStrings.dismiss),
          ),
        ],
      ),
    );
  }
}

/// Same shape as the call's other banners.
class _Strip extends StatelessWidget {
  const _Strip({required this.background, required this.child});

  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: child,
        ),
      ),
    );
  }
}
