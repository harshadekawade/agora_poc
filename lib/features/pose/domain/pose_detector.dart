import '../../call/domain/camera_frames.dart';
import 'body_pose.dart';

/// Where the model runs.
enum PoseProcessor { gpu, cpu }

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

/// Makes a detector for [processor] (Factory), so the caller can fall back
/// from GPU to CPU on phones whose GPU cannot run the model.
typedef PoseDetectorFactory = PoseDetector Function(PoseProcessor processor);
