import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mediapipe_pose/mediapipe_pose.dart';

import '../../data/mediapipe_pose_detector.dart';
import '../../domain/pose_detector.dart';
import '../controllers/pose_settings_controller.dart';
import '../controllers/pose_tracking_controller.dart';
import '../controllers/pose_tracking_state.dart';
import '../controllers/remote_pose_controller.dart';
import '../../domain/body_pose.dart';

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

/// Other participants' latest poses (uid → pose), for drawing over their
/// video.
final remotePoseProvider =
    NotifierProvider<RemotePoseController, Map<int, BodyPose>>(
      RemotePoseController.new,
    );

/// A remote pose not refreshed within this is hidden (the sender sends up
/// to 5 a second, so this allows a few lost messages). Overridden in tests.
final remotePoseStaleAfterProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 1500),
);

/// How often our pose is sent to the others: often enough to look live,
/// well inside Agora's data-stream budget (6 KB/s per user, with chat and
/// presence sharing it). Overridden in tests.
final poseSendIntervalProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 200),
);
