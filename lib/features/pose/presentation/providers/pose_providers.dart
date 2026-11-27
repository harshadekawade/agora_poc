import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mediapipe_pose_detector.dart';
import '../../domain/pose_detector.dart';
import '../controllers/pose_tracking_controller.dart';
import '../controllers/pose_tracking_state.dart';

final poseDetectorProvider = Provider<PoseDetector>(
  (ref) => MediaPipePoseDetector(),
);

/// At most ~10 detections a second: enough for exercise movements, and
/// leaves CPU for the call itself. Overridden in tests.
final poseMinDetectionIntervalProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 100),
);

final poseTrackingControllerProvider =
    NotifierProvider<PoseTrackingController, PoseTrackingState>(
      PoseTrackingController.new,
    );
