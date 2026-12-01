import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import '../../domain/call_engine.dart';
import 'agora_engine_host.dart';

/// Shares a video with Agora's media player, published on its own
/// connection as a third uid (the approach of Agora's "send multi video
/// stream" example). The camera call is untouched, and the video gets its
/// own encoder settings.
class AgoraVideoShare implements VideoShare {
  AgoraVideoShare(this._host);

  // An exercise has to be followed by eye, so motion and detail matter:
  // up to 1080p at 30 fps. The encoder never upscales (a 720p file goes out
  // as 720p) and follows the file's orientation. The cap keeps camera plus
  // video within a good mobile upload; Agora lowers it further when the
  // network is weaker, trading resolution and frame rate evenly.
  static const _dimensions = VideoDimensions(width: 1920, height: 1080);
  static const _frameRate = 30;
  static const _maxBitrateKbps = 2500;
  static const _fromStartMs = 0;
  static const _unusedCanvasUid = 0;

  final AgoraEngineHost _host;

  /// Created once and reused for every share: destroying it while a video
  /// view still shows it is not safe, and creating one is slow.
  MediaPlayerController? _player;
  int _durationMs = 0;

  /// Last status reported, so each change is reported once (Agora reports
  /// the end twice: "completed" and "all loops completed").
  VideoShareStatus? _lastStatus;

  /// Agora's media player runs on Android and iOS.
  @override
  bool get isSupported => true;

  RtcConnection _connection(String channelId, int shareUid) =>
      RtcConnection(channelId: channelId, localUid: shareUid);

  @override
  Future<void> start({
    required String channelId,
    required int shareUid,
    required String token,
    required String url,
  }) async {
    final current = _player;
    if (current != null && _host.videoShareUid == shareUid) {
      await _switchTo(current, url);
      return;
    }
    if (_host.videoShareUid != null) await stop();
    // Set before joining so the camera connection ignores our own video.
    _host.startedVideoShare(shareUid);
    try {
      final player = await _playerOrCreate();
      _durationMs = 0;
      _lastStatus = null;
      await _join(channelId, shareUid, token, player.getMediaPlayerId());
      // Playback starts once the video is open (see _onPlayerState).
      await player.open(url: url, startPos: _fromStartMs);
    } catch (_) {
      await stop();
      rethrow;
    }
  }

  /// Another video on the same connection: the others' tile stays, and only
  /// the picture changes.
  Future<void> _switchTo(MediaPlayerController player, String url) async {
    await player.stop();
    _durationMs = 0;
    _lastStatus = null;
    await player.open(url: url, startPos: _fromStartMs);
  }

  Future<MediaPlayerController> _playerOrCreate() async {
    final existing = _player;
    if (existing != null) return existing;
    final player = MediaPlayerController(
      rtcEngine: _host.engine,
      // A Flutter texture rescales the last frame on every resize; the native
      // view only re-lays-out on a new frame, so a paused or ended video kept
      // its old small size after being pinned.
      useFlutterTexture: true,
      canvas: const VideoCanvas(
        // Unused (the texture binds to the player's own id), but Agora's
        // texture setup null-checks it and throws without one.
        uid: _unusedCanvasUid,
        sourceType: VideoSourceType.videoSourceMediaPlayer,
        // Letterbox: cropping an exercise video could cut off a limb.
        renderMode: RenderModeType.renderModeFit,
      ),
    );
    await player.initialize();
    player.registerPlayerSourceObserver(
      MediaPlayerSourceObserver(
        onPlayerSourceStateChanged: _onPlayerState,
        onPositionChanged: (positionMs, _) => _host.emit(
          VideoShareProgress(
            position: Duration(milliseconds: positionMs),
            duration: Duration(milliseconds: _durationMs),
          ),
        ),
      ),
    );
    _player = player;
    _host.videoSharePlayer = player;
    return player;
  }

  Future<void> _join(
    String channelId,
    int shareUid,
    String token,
    int playerId,
  ) async {
    final engine = _host.engine;
    await engine.joinChannelEx(
      token: token,
      connection: _connection(channelId, shareUid),
      options: ChannelMediaOptions(
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        publishMediaPlayerVideoTrack: true,
        publishMediaPlayerAudioTrack: true,
        publishMediaPlayerId: playerId,
        publishCameraTrack: false,
        publishMicrophoneTrack: false,
        autoSubscribeAudio: false,
        autoSubscribeVideo: false,
      ),
    );
    await engine.setVideoEncoderConfigurationEx(
      config: const VideoEncoderConfiguration(
        dimensions: _dimensions,
        frameRate: _frameRate,
        bitrate: _maxBitrateKbps,
        degradationPreference: DegradationPreference.maintainBalanced,
      ),
      connection: _connection(channelId, shareUid),
    );
  }

  void _onPlayerState(MediaPlayerState state, MediaPlayerReason reason) {
    if (_host.videoShareUid == null) return;
    if (state == MediaPlayerState.playerStateOpenCompleted) {
      unawaited(_playOpenedFile());
      return;
    }
    final status = switch (state) {
      MediaPlayerState.playerStateOpening => VideoShareStatus.opening,
      MediaPlayerState.playerStatePlaying => VideoShareStatus.playing,
      MediaPlayerState.playerStatePaused ||
      MediaPlayerState.playerStatePausingInternal => VideoShareStatus.paused,
      MediaPlayerState.playerStatePlaybackCompleted ||
      MediaPlayerState.playerStatePlaybackAllLoopsCompleted =>
        VideoShareStatus.ended,
      MediaPlayerState.playerStateFailed => VideoShareStatus.failed,
      // Stopping is reported by stop() itself; the rest are transitions.
      _ => null,
    };
    if (status == null || status == _lastStatus) return;
    _lastStatus = status;
    _host.emit(VideoShareStateChanged(status: status, detail: reason.name));
  }

  Future<void> _playOpenedFile() async {
    final player = _player;
    if (player == null) return;
    try {
      _durationMs = await player.getDuration();
      await player.play();
    } catch (error) {
      _host.emit(
        VideoShareStateChanged(
          status: VideoShareStatus.failed,
          detail: 'play: $error',
        ),
      );
    }
  }

  @override
  Future<void> play() async {
    final player = _player;
    if (player == null || _host.videoShareUid == null) return;
    // After the end, a seek alone restarts playback (seen on device); an
    // extra play() then fails with -2 (invalid state).
    if (_lastStatus == VideoShareStatus.ended) {
      await player.seek(_fromStartMs);
      return;
    }
    await player.play();
  }

  @override
  Future<void> pause() async {
    if (_host.videoShareUid == null) return;
    await _player?.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_host.videoShareUid == null) return;
    await _player?.seek(position.inMilliseconds);
  }

  @override
  Future<void> stop() async {
    final shareUid = _host.videoShareUid;
    final channelId = _host.channelId;
    if (shareUid == null) return;
    // Always forget the share, even if Agora errors (e.g. it never fully
    // joined), so the next share starts clean.
    try {
      await _player?.stop();
      if (channelId != null) {
        await _host.engine.leaveChannelEx(
          connection: _connection(channelId, shareUid),
        );
      }
    } finally {
      _host.stoppedVideoShare();
      _lastStatus = null;
      _host.emit(
        const VideoShareStateChanged(status: VideoShareStatus.stopped),
      );
    }
  }

  @override
  Future<void> renewToken(String token) async {
    final shareUid = _host.videoShareUid;
    final channelId = _host.channelId;
    if (shareUid == null || channelId == null) return;
    await _host.engine.updateChannelMediaOptionsEx(
      options: ChannelMediaOptions(token: token),
      connection: _connection(channelId, shareUid),
    );
  }
}
