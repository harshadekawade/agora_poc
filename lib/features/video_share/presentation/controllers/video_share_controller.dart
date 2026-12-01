import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../call/domain/call_engine.dart';
import '../../../call/presentation/providers/call_providers.dart';
import '../../../call/presentation/state/call_state.dart';
import '../../domain/exercise_video.dart';
import 'video_share_state.dart';

/// The doctor's side of sharing an exercise video: share one from the
/// library, switch to another, play, pause, seek or stop.
///
/// The call-wide effects (announcing the share, lowering the camera,
/// stopping on leave) belong to CallController, which sees the same
/// [VideoShareStateChanged] events. This controller only tracks what the
/// sharer's controls show.
class VideoShareController extends Notifier<VideoShareState> {
  late VideoShare _share;

  /// A start is in flight (token request, joining): ignore repeat taps.
  bool _isStarting = false;

  @override
  VideoShareState build() {
    _share = ref.watch(videoShareProvider);
    final events = ref.watch(callEngineProvider).events.listen(_onEvent);
    ref.onDispose(events.cancel);
    ref.listen<CallState>(callControllerProvider, (previous, next) {
      if (previous?.isLive == true && !next.isLive) {
        state = const VideoShareState();
      }
    });
    return const VideoShareState();
  }

  /// Only the doctor (host) shares exercise videos.
  bool get canShare {
    final call = ref.read(callControllerProvider);
    return _share.isSupported && call.isLive && call.isHost;
  }

  /// Shares [video], or switches to it if another one is being shared.
  Future<void> share(ExerciseVideo video) async {
    final session = ref.read(callControllerProvider).session;
    if (!canShare || session == null || _isStarting) return;
    if (state.video == video && state.isSharing) return;
    _isStarting = true;
    _log('Video share: "${video.title}" as uid ${session.videoShareUid}');
    state = VideoShareState(status: VideoShareStatus.opening, video: video);
    try {
      final token = await ref
          .read(tokenProviderProvider)
          .rtcToken(channelId: session.channelId, uid: session.videoShareUid);
      if (!ref.mounted) return;
      await _share.start(
        channelId: session.channelId,
        shareUid: session.videoShareUid,
        token: token,
        url: video.videoUrl.toString(),
      );
    } catch (error) {
      if (!ref.mounted) return;
      _log('Video share error: $error');
      state = const VideoShareState(hasFailed: true);
    } finally {
      _isStarting = false;
    }
  }

  Future<void> togglePlay() =>
      _control('play/pause', state.isPlaying ? _share.pause : _share.play);

  Future<void> seek(Duration position) {
    // Moves the slider at once; the player confirms within a second.
    state = state.copyWith(position: position);
    return _control('seek', () => _share.seek(position));
  }

  Future<void> stop() => _control('stop', _share.stop);

  /// Clears the "could not share" notice.
  void dismissFailure() => state = const VideoShareState();

  Future<void> _control(String label, Future<void> Function() action) async {
    if (!state.isSharing) return;
    try {
      await action();
    } catch (error) {
      if (!ref.mounted) return;
      _log('Video share $label failed: $error');
    }
  }

  void _onEvent(CallEvent event) {
    if (!ref.mounted) return;
    switch (event) {
      case VideoShareStateChanged(:final status):
        state = switch (status) {
          VideoShareStatus.stopped => const VideoShareState(),
          VideoShareStatus.failed => const VideoShareState(hasFailed: true),
          // A new video starts from zero (also when switching videos).
          VideoShareStatus.opening => VideoShareState(
            status: status,
            video: state.video,
          ),
          _ => state.copyWith(status: status),
        };
      case VideoShareProgress(:final position, :final duration):
        if (!state.isSharing) return;
        state = state.copyWith(position: position, duration: duration);
      default:
        break;
    }
  }

  void _log(String message) {
    if (!ref.mounted) return;
    ref.read(callLogProvider.notifier).add(message);
  }
}
