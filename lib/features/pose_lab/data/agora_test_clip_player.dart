import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter/foundation.dart';

import '../../call/data/agora/agora_camera_frames.dart';
import '../../call/data/agora/agora_engine_host.dart';
import '../../call/domain/camera_frames.dart';
import '../domain/pose_lab_sources.dart';

/// Plays a test clip with Agora's media player, only on this phone (it
/// joins no channel), and hands out its decoded frames through the media
/// player's frame observer: the same kind of frames the call gives pose
/// tracking (Adapter pattern).
class AgoraTestClipPlayer implements TestClipPlayer {
  AgoraTestClipPlayer(this._host);

  static const _fromStartMs = 0;
  static const _unusedCanvasUid = 0;

  final AgoraEngineHost _host;
  final _statuses = StreamController<TestClipStatus>.broadcast();
  MediaPlayerController? _player;
  TestClipStatus? _lastStatus;

  /// Frames that were not I420 (the observer then yields nothing).
  int _unusableFrames = 0;

  @override
  Stream<TestClipStatus> get statuses => _statuses.stream;

  @override
  Future<void> play(String source) async {
    final player = await _playerOrCreate();
    _lastStatus = null;
    await player.stop();
    await player.open(url: source, startPos: _fromStartMs);
  }

  @override
  Stream<CameraFrame> frames() {
    late final MediaPlayerVideoFrameObserver observer;
    final frames = AgoraFrameStream(
      attach: () {
        final player = _player;
        if (player == null) return false;
        player.registerVideoFrameObserver(observer);
        return true;
      },
      detach: () => _player?.unregisterVideoFrameObserver(observer),
    );
    observer = MediaPlayerVideoFrameObserver(
      onFrame: (frame) {
        if (frames.deliver(frame) || _unusableFrames++ > 0) return;
        // Once: tracking would otherwise just see no frames.
        debugPrint(
          '[AgoraPOC] Pose lab: clip frames are ${frame.type}, '
          'not I420; nothing to track',
        );
      },
    );
    return frames.stream;
  }

  @override
  Future<Duration> position() async {
    final player = _player;
    if (player == null) return Duration.zero;
    return Duration(milliseconds: await player.getPlayPosition());
  }

  @override
  Future<void> stop() async {
    await _player?.stop();
  }

  Future<MediaPlayerController> _playerOrCreate() async {
    final existing = _player;
    if (existing != null) return existing;
    final player = MediaPlayerController(
      rtcEngine: _host.engine,
      // See AgoraVideoShare: a texture rescales without new frames.
      useFlutterTexture: true,
      canvas: const VideoCanvas(
        // Unused (the texture binds to the player's own id), but Agora's
        // texture setup null-checks it.
        uid: _unusedCanvasUid,
        sourceType: VideoSourceType.videoSourceMediaPlayer,
        // The whole picture, so the skeleton can be checked on every limb.
        renderMode: RenderModeType.renderModeFit,
      ),
    );
    await player.initialize();
    player.registerPlayerSourceObserver(
      MediaPlayerSourceObserver(onPlayerSourceStateChanged: _onState),
    );
    _player = player;
    _host.testClipPlayer = player;
    return player;
  }

  /// Muting only works on an opened clip (before, Agora answers -3, not
  /// ready). Stock clips often carry music; the test needs none.
  Future<void> _playOpened() async {
    final player = _player;
    if (player == null) return;
    try {
      await player.mute(true);
      await player.play();
    } catch (_) {
      _lastStatus = TestClipStatus.failed;
      _statuses.add(TestClipStatus.failed);
    }
  }

  void _onState(MediaPlayerState state, MediaPlayerReason reason) {
    if (state == MediaPlayerState.playerStateOpenCompleted) {
      unawaited(_playOpened());
    }
    final status = switch (state) {
      MediaPlayerState.playerStateOpening => TestClipStatus.opening,
      MediaPlayerState.playerStatePlaying => TestClipStatus.playing,
      MediaPlayerState.playerStatePlaybackCompleted ||
      MediaPlayerState.playerStatePlaybackAllLoopsCompleted =>
        TestClipStatus.ended,
      MediaPlayerState.playerStateFailed => TestClipStatus.failed,
      _ => null,
    };
    if (status == null || status == _lastStatus) return;
    _lastStatus = status;
    _statuses.add(status);
  }
}
