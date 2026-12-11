import '../../call/domain/camera_frames.dart';
import '../../pose/domain/pose_detector.dart';
import 'reference_track.dart';

/// Where a test clip is in its playback.
enum TestClipStatus { opening, playing, ended, failed }

/// Plays a test clip on this phone (not sent anywhere) and hands out its
/// frames like a camera, so the same tracking runs on it.
abstract interface class TestClipPlayer {
  /// Opens [source] (a URL or a local file path) and starts playing it,
  /// muted, from the start.
  Future<void> play(String source);

  /// Same contract as [CameraFrameSource.frames], for the playing clip.
  Stream<CameraFrame> frames();

  /// Where playback is now.
  Future<Duration> position();

  Stream<TestClipStatus> get statuses;

  Future<void> stop();
}

/// Keeps test clips on the phone, so they are downloaded once and both
/// passes read the very same frames.
abstract interface class TestClipFiles {
  /// A local path for [video], downloading it the first time.
  Future<String> localPathFor(Uri video);
}

/// The reference pass: every frame of a local clip analysed without time
/// pressure.
abstract interface class PoseVideoAnalyser {
  /// [onProgress] gets 0–1. Stops early (returning what it has) once
  /// [isCancelled] says so.
  Future<ReferenceTrack> analyse(
    String path, {
    required PoseProcessor processor,
    required PoseModel model,
    required void Function(double progress) onProgress,
    required bool Function() isCancelled,
  });
}
