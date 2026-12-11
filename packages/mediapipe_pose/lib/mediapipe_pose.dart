import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the model runs.
enum MediaPipeDelegate { cpu, gpu }

/// Google's three BlazePose models, all bundled. They find the same 33
/// landmarks; bigger is more accurate on hard angles but slower per frame.
enum MediaPipeModel {
  /// ~5.8 MB: fastest, made for live video on phones.
  lite('pose_landmarker_lite.task'),

  /// ~9.4 MB: better on side views and partly hidden limbs.
  full('pose_landmarker_full.task'),

  /// ~30.7 MB: most accurate, usually too slow for live video.
  heavy('pose_landmarker_heavy.task');

  const MediaPipeModel(this._fileName);

  final String _fileName;

  String get _asset => 'packages/mediapipe_pose/assets/$_fileName';
}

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
    this.convertMs = 0,
  });

  static const landmarkCount = 33;

  /// Values per landmark in [landmarks]: x, y, z, visibility.
  static const valuesPerLandmark = 4;

  final int imageWidth;
  final int imageHeight;

  /// Time spent converting the frame and running the model, natively.
  final int inferenceMs;

  /// The part of [inferenceMs] spent converting the frame.
  final int convertMs;

  /// 33 × (x, y, z, visibility), or null when no body was found.
  final Float32List? landmarks;
}

/// Google MediaPipe Pose Landmarker (BlazePose) through a method channel.
class MediaPipePose {
  MediaPipePose._(this._handle);

  static const _channel = MethodChannel('qispine/mediapipe_pose');

  final int _handle;
  bool _isClosed = false;

  /// Android and iOS (see README for the iOS setup).
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Loads the model. Throws [UnsupportedError] where [isSupported] is
  /// false, and [PlatformException] if the model cannot be created.
  static Future<MediaPipePose> open({
    MediaPipeDelegate delegate = MediaPipeDelegate.cpu,
    MediaPipeModel model = MediaPipeModel.lite,
    double minConfidence = 0.5,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('MediaPipe pose runs on Android and iOS only');
    }
    final handle = await _channel.invokeMethod<int>('open', {
      'modelAsset': model._asset,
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
      convertMs: reply['convertMs'] as int? ?? 0,
      landmarks: reply['landmarks'] as Float32List?,
    );
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await _channel.invokeMethod<void>('close', {'handle': _handle});
  }
}

/// One frame of a video analysed by [MediaPipeVideoAnalysis].
@immutable
class MediaPipeVideoFrame {
  const MediaPipeVideoFrame({
    required this.timeMs,
    required this.imageWidth,
    required this.imageHeight,
    required this.landmarks,
  });

  /// Position of the frame in the video.
  final int timeMs;
  final int imageWidth;
  final int imageHeight;

  /// 33 × (x, y, z, visibility), or null when no body was found.
  final Float32List? landmarks;
}

/// Every frame of a local video file, analysed one by one (slow; for a
/// reference to score live tracking against). Uses its own model instance.
class MediaPipeVideoAnalysis {
  MediaPipeVideoAnalysis._(this._handle, this.frameCount, this.durationMs);

  static const _channel = MethodChannel('qispine/mediapipe_pose');

  final int _handle;
  final int frameCount;
  final int durationMs;
  bool _isClosed = false;

  /// Opens [path] (a local video file). Throws [UnsupportedError] where
  /// [MediaPipePose.isSupported] is false.
  static Future<MediaPipeVideoAnalysis> open(
    String path, {
    MediaPipeDelegate delegate = MediaPipeDelegate.cpu,
    MediaPipeModel model = MediaPipeModel.lite,
    double minConfidence = 0.5,
  }) async {
    if (!MediaPipePose.isSupported) {
      throw UnsupportedError('MediaPipe pose runs on Android and iOS only');
    }
    final reply = await _channel.invokeMapMethod<String, Object?>('openVideo', {
      'path': path,
      'modelAsset': model._asset,
      'delegate': delegate.name,
      'minConfidence': minConfidence,
    });
    if (reply == null) {
      throw PlatformException(code: 'open-video-failed', message: 'No reply');
    }
    return MediaPipeVideoAnalysis._(
      reply['handle']! as int,
      reply['frameCount']! as int,
      reply['durationMs']! as int,
    );
  }

  /// Analyses frames [start] to [start] + [count] (fewer at the end).
  Future<List<MediaPipeVideoFrame>> analyse(int start, int count) async {
    if (_isClosed) throw StateError('MediaPipeVideoAnalysis is closed');
    final reply = await _channel.invokeListMethod<Object?>('analyseFrames', {
      'handle': _handle,
      'start': start,
      'count': count,
    });
    return [
      for (final row in reply ?? const <Object?>[])
        if (row is Map)
          MediaPipeVideoFrame(
            timeMs: row['timeMs']! as int,
            imageWidth: row['imageWidth']! as int,
            imageHeight: row['imageHeight']! as int,
            landmarks: row['landmarks'] as Float32List?,
          ),
    ];
  }

  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await _channel.invokeMethod<void>('closeVideo', {'handle': _handle});
  }
}
