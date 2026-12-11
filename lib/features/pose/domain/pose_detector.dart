import '../../call/domain/camera_frames.dart';
import 'body_pose.dart';

/// Where the model runs.
enum PoseProcessor { gpu, cpu }

/// Which model size runs: bigger is more accurate on hard angles but slower
/// per frame. Unlike [PoseProcessor], there is no fallback between them.
enum PoseModel { lite, full, heavy }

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

/// Makes a detector running [model] on [processor] (Factory), so the caller
/// can fall back from GPU to CPU on phones whose GPU cannot run the model.
typedef PoseDetectorFactory =
    PoseDetector Function(PoseProcessor processor, PoseModel model);

/// Opens [model] on [preferred], falling back to the CPU when that
/// processor cannot run the model on this phone. [onFailed] hears about
/// each processor that failed; if none works, the last error is rethrown.
Future<(PoseDetector, PoseProcessor)> openPoseDetector(
  PoseDetectorFactory factory,
  PoseProcessor preferred, {
  required PoseModel model,
  required void Function(PoseProcessor processor, Object error) onFailed,
}) async {
  final order = [
    preferred,
    if (preferred != PoseProcessor.cpu) PoseProcessor.cpu,
  ];
  Object? lastError;
  for (final processor in order) {
    final detector = factory(processor, model);
    try {
      await detector.open();
      return (detector, processor);
    } catch (error) {
      lastError = error;
      onFailed(processor, error);
    }
  }
  throw lastError ?? StateError('No pose processor to try');
}
