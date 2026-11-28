import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mediapipe_pose/mediapipe_pose.dart';

import '../../data/mediapipe_pose_detector.dart';
import '../../domain/pose_detector.dart';
import '../controllers/pose_settings_controller.dart';
import '../controllers/pose_tracking_controller.dart';
import '../controllers/pose_tracking_state.dart';

final poseDetectorFactoryProvider = Provider<PoseDetectorFactory>(
  (ref) =>
      (processor) => MediaPipePoseDetector(
        delegate: switch (processor) {
          PoseProcessor.gpu => MediaPipeDelegate.gpu,
          PoseProcessor.cpu => MediaPipeDelegate.cpu,
        },
      ),
);

/// Whether this platform can run pose tracking at all (Android only, for
/// now), without loading a model.
final isPoseSupportedProvider = Provider<bool>(
  (ref) =>
      ref.watch(poseDetectorFactoryProvider)(PoseProcessor.cpu).isSupported,
);

final poseSettingsProvider =
    NotifierProvider<PoseSettingsController, PoseSettings>(
      PoseSettingsController.new,
    );

final poseTrackingControllerProvider =
    NotifierProvider<PoseTrackingController, PoseTrackingState>(
      PoseTrackingController.new,
    );
