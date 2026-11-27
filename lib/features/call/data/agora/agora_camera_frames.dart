import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';

import '../../domain/camera_frames.dart';
import 'agora_engine_host.dart';

/// Our camera's frames from Agora's capture observer (Adapter pattern).
///
/// The observer is registered only while someone listens, because Agora
/// copies every captured frame into Dart while it is registered.
class AgoraCameraFrames implements CameraFrameSource {
  const AgoraCameraFrames(this._host);

  final AgoraEngineHost _host;

  @override
  Stream<CameraFrame> frames() {
    late final StreamController<CameraFrame> controller;
    late final VideoFrameObserver observer;
    observer = VideoFrameObserver(
      onCaptureVideoFrame: (sourceType, frame) {
        if (sourceType != VideoSourceType.videoSourceCameraPrimary) return;
        final converted = _toCameraFrame(frame);
        if (converted != null && !controller.isClosed) {
          controller.add(converted);
        }
      },
    );
    controller = StreamController<CameraFrame>(
      onListen: () =>
          _host.engine.getMediaEngine().registerVideoFrameObserver(observer),
      onCancel: () {
        if (_host.isInitialized) {
          _host.engine.getMediaEngine().unregisterVideoFrameObserver(observer);
        }
      },
    );
    return controller.stream;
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
