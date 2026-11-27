import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the model runs.
enum MediaPipeDelegate { cpu, gpu }

/// One image frame in I420 (YUV 4:2:0, three planes).
@immutable
class I420Frame {
  const I420Frame({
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

/// Result of one detection. Landmark coordinates are normalised (0–1) to
/// the upright image of [imageWidth] × [imageHeight].
@immutable
class MediaPipePoseResult {
  const MediaPipePoseResult({
    required this.imageWidth,
    required this.imageHeight,
    required this.inferenceMs,
    required this.landmarks,
  });

  static const landmarkCount = 33;

  /// Values per landmark in [landmarks]: x, y, z, visibility.
  static const valuesPerLandmark = 4;

  final int imageWidth;
  final int imageHeight;

  /// Time spent converting the frame and running the model, natively.
  final int inferenceMs;

  /// 33 × (x, y, z, visibility), or null when no body was found.
  final Float32List? landmarks;
}

/// Google MediaPipe Pose Landmarker (BlazePose) through a method channel.
class MediaPipePose {
  MediaPipePose._(this._handle);

  static const _channel = MethodChannel('qispine/mediapipe_pose');
  static const _modelAsset =
      'packages/mediapipe_pose/assets/pose_landmarker_lite.task';

  final int _handle;
  bool _isClosed = false;

  /// Only Android is wired up so far (see README).
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Loads the model. Throws [UnsupportedError] where [isSupported] is
  /// false, and [PlatformException] if the model cannot be created.
  static Future<MediaPipePose> open({
    MediaPipeDelegate delegate = MediaPipeDelegate.cpu,
    double minConfidence = 0.5,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('MediaPipe pose is Android-only for now');
    }
    final handle = await _channel.invokeMethod<int>('open', {
      'modelAsset': _modelAsset,
      'delegate': delegate.name,
      'minConfidence': minConfidence,
    });
    if (handle == null) {
      throw PlatformException(code: 'open-failed', message: 'No handle');
    }
    return MediaPipePose._(handle);
  }

  /// Runs the model on [frame]. Call one frame at a time.
  Future<MediaPipePoseResult> detect(I420Frame frame) async {
    if (_isClosed) throw StateError('MediaPipePose is closed');
    final reply = await _channel.invokeMapMethod<String, Object?>('detect', {
      'handle': _handle,
      'width': frame.width,
      'height': frame.height,
      'y': frame.y,
      'u': frame.u,
      'v': frame.v,
      'yStride': frame.yStride,
      'uStride': frame.uStride,
      'vStride': frame.vStride,
      'rotation': frame.rotationDegrees,
      'timestampMs': frame.timestampMs,
    });
    if (reply == null) {
      throw PlatformException(code: 'detect-failed', message: 'No reply');
    }
    return MediaPipePoseResult(
      imageWidth: reply['imageWidth']! as int,
      imageHeight: reply['imageHeight']! as int,
      inferenceMs: reply['inferenceMs']! as int,
      landmarks: reply['landmarks'] as Float32List?,
    );
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await _channel.invokeMethod<void>('close', {'handle': _handle});
  }
}
