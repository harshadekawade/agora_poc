import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import '../../domain/camera_frames.dart';
import 'agora_engine_host.dart';

/// Raw frames from Agora's video frame observer (Adapter pattern): our own
/// camera as captured, or someone else's video just before it is drawn.
///
/// The observer is registered only while a listener is active and not
/// paused. While registered, Agora copies every frame into Dart (for a
/// remote one: every person's frames, a 1080p shared video included), so a
/// reader that pauses between the frames it uses avoids most of the copies.
class AgoraCameraFrames implements CameraFrameSource, RemoteVideoFrameSource {
  const AgoraCameraFrames(this._host);

  final AgoraEngineHost _host;

  @override
  Stream<CameraFrame> frames() => _observe(
    (deliver) => VideoFrameObserver(
      onCaptureVideoFrame: (sourceType, frame) {
        if (sourceType == VideoSourceType.videoSourceCameraPrimary) {
          deliver(frame);
        }
      },
    ),
  );

  @override
  Stream<CameraFrame> framesOf(int uid) => _observe(
    (deliver) => VideoFrameObserver(
      onRenderVideoFrame: (_, remoteUid, frame) {
        if (remoteUid == uid) deliver(frame);
      },
    ),
  );

  Stream<CameraFrame> _observe(
    VideoFrameObserver Function(void Function(VideoFrame) deliver) build,
  ) {
    late final VideoFrameObserver observer;
    final frames = AgoraFrameStream(
      attach: () {
        if (!_host.isInitialized) return false;
        _host.engine.getMediaEngine().registerVideoFrameObserver(observer);
        return true;
      },
      detach: () {
        if (_host.isInitialized) {
          _host.engine.getMediaEngine().unregisterVideoFrameObserver(observer);
        }
      },
    );
    observer = build(frames.deliver);
    return frames.stream;
  }
}

/// Agora video frames as a [CameraFrame] stream that keeps the contract of
/// [CameraFrameSource.frames]: the source observer is attached only while
/// someone listens and has not paused, and a frame already on its way when
/// the reader paused is dropped, not buffered (it would be stale by the
/// time the reader resumes). Shared by every Agora frame source.
class AgoraFrameStream {
  /// [attach] returns false when the source is not ready (nothing
  /// attached).
  AgoraFrameStream({
    required bool Function() attach,
    required void Function() detach,
  }) {
    void register() {
      if (_isAttached) return;
      _isAttached = attach();
    }

    void unregister() {
      if (!_isAttached) return;
      _isAttached = false;
      detach();
    }

    // Synchronous, so a frame reaches the reader at once and a pause takes
    // effect before the next one: nothing queues up to arrive stale.
    _controller = StreamController<CameraFrame>(
      sync: true,
      onListen: register,
      onPause: unregister,
      onResume: register,
      onCancel: unregister,
    );
  }

  late final StreamController<CameraFrame> _controller;
  bool _isAttached = false;

  Stream<CameraFrame> get stream => _controller.stream;

  /// Hands one Agora frame to the reader (ignored while paused or closed).
  /// Returns false for a frame that could not be used (not I420).
  bool deliver(VideoFrame frame) {
    if (_controller.isClosed || _controller.isPaused) return true;
    final converted = _toCameraFrame(frame);
    if (converted == null) return false;
    _controller.add(converted);
    return true;
  }

  static CameraFrame? _toCameraFrame(VideoFrame frame) {
    final y = frame.yBuffer;
    final u = frame.uBuffer;
    final v = frame.vBuffer;
    final width = frame.width;
    final height = frame.height;
    if (frame.type != VideoPixelFormat.videoPixelI420 ||
        y == null ||
        u == null ||
        v == null ||
        width == null ||
        height == null) {
      return null;
    }
    return CameraFrame(
      width: width,
      height: height,
      y: y,
      u: u,
      v: v,
      yStride: frame.yStride ?? width,
      uStride: frame.uStride ?? width ~/ 2,
      vStride: frame.vStride ?? width ~/ 2,
      rotationDegrees: frame.rotation ?? 0,
      timestampMs: frame.renderTimeMs ?? DateTime.now().millisecondsSinceEpoch,
    );
  }
}
