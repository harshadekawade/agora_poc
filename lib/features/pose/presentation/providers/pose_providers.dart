import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mediapipe_pose/mediapipe_pose.dart';

import '../../data/mediapipe_pose_detector.dart';
import '../../domain/pose_detector.dart';
import '../controllers/pose_settings_controller.dart';
import '../controllers/pose_tracking_controller.dart';
import '../controllers/pose_tracking_state.dart';
import '../controllers/remote_pose_controller.dart';
import '../controllers/tracked_pose_controller.dart';
import '../../domain/body_pose.dart';

/// The one timeline all pose times are on (see [TimedPose]). Overridden in
/// tests.
final poseClockProvider = Provider<PoseClock>((ref) {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
});

final poseDetectorFactoryProvider = Provider<PoseDetectorFactory>(
  (ref) =>
      (processor, model) => MediaPipePoseDetector(
        delegate: switch (processor) {
          PoseProcessor.gpu => MediaPipeDelegate.gpu,
          PoseProcessor.cpu => MediaPipeDelegate.cpu,
        },
        model: model,
      ),
);

/// Whether this platform can run pose tracking at all (Android and iOS),
/// without loading a model.
final isPoseSupportedProvider = Provider<bool>(
  (ref) => ref
      .watch(poseDetectorFactoryProvider)(PoseProcessor.cpu, PoseModel.lite)
      .isSupported,
);

final poseSettingsProvider =
    NotifierProvider<PoseSettingsController, PoseSettings>(
      PoseSettingsController.new,
    );

final poseTrackingControllerProvider =
    NotifierProvider<PoseTrackingController, PoseTrackingState>(
      PoseTrackingController.new,
    );

/// Doctor side: the pose of the person whose movement we track, found in
/// their video on this phone.
final trackedPoseProvider =
    NotifierProvider<TrackedPoseController, PoseTrackingState>(
      TrackedPoseController.new,
    );

/// Other participants' latest poses (uid → pose), for drawing over their
/// video.
final remotePoseProvider =
    NotifierProvider<RemotePoseController, Map<int, TimedPose>>(
      RemotePoseController.new,
    );

/// A remote pose not refreshed within this is hidden (the sender sends up
/// to 8 a second, so this allows several lost messages). Overridden in
/// tests.
final remotePoseStaleAfterProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 1500),
);

/// How often our pose is sent to the others. Each message is about 0.5 KB,
/// so 8 a second is about 4 KB/s: inside Agora's data-stream budget (6 KB/s
/// per user, shared with chat and presence). The receiver predicts between
/// messages, so more would cost budget for little gain. Overridden in tests.
final poseSendIntervalProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 125),
);
