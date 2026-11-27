import '../../call/domain/camera_frames.dart';
import 'body_pose.dart';

/// Finds a body in camera frames. The model behind it (MediaPipe today) is
/// a detail of the data layer, so it can be swapped without touching
/// callers (Strategy pattern).
abstract interface class PoseDetector {
  /// False where this device or platform cannot run the detector.
  bool get isSupported;

  /// Loads the model. Call once before [detect].
  Future<void> open();

  /// Runs on one frame. Callers send one frame at a time.
  Future<PoseDetection> detect(CameraFrame frame);

  Future<void> close();
}
