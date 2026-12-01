import 'package:flutter/foundation.dart';

/// One raw video frame, in I420 (YUV 4:2:0, three planes): from our own
/// camera, or from someone else's video as it arrives.
/// Vendor-neutral, so features like pose tracking never import Agora.
@immutable
class CameraFrame {
  const CameraFrame({
    required this.width,
    required this.height,
    required this.y,
    required this.u,
    required this.v,
    required this.yStride,
    required this.uStride,
    required this.vStride,
    required this.rotationDegrees,
    required this.timestampMs,
  });

  final int width;
  final int height;
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;
  final int yStride;
  final int uStride;
  final int vStride;

  /// Clockwise rotation needed to show the frame upright (0/90/180/270).
  final int rotationDegrees;
  final int timestampMs;
}

/// Frames from the camera the call already owns (the call engine holds the
/// camera, so nothing else can open it).
abstract interface class CameraFrameSource {
  /// Listening starts delivery; cancelling stops it. Frames arrive at the
  /// camera's rate.
  ///
  /// Pausing the subscription stops the frames at their source (nothing is
  /// copied or buffered meanwhile), so a slow reader should pause between
  /// the frames it uses rather than drop the rest.
  Stream<CameraFrame> frames();
}

/// Frames of another participant's video, as decoded on this phone: the
/// picture we see, so anything computed from it lines up with it.
abstract interface class RemoteVideoFrameSource {
  /// Same contract as [CameraFrameSource.frames], for [uid]'s video.
  Stream<CameraFrame> framesOf(int uid);
}
