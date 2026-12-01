import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../call/presentation/providers/call_providers.dart';
import '../../data/agora_test_clip_player.dart';
import '../../data/http_test_clip_files.dart';
import '../../data/mediapipe_video_analyser.dart';
import '../../data/pexels_test_clips.dart';
import '../../domain/pose_lab_sources.dart';
import '../../domain/pose_scorer.dart';
import '../../domain/pose_test_clip.dart';
import '../../domain/reference_track.dart';
import '../controllers/pose_lab_controller.dart';
import '../controllers/pose_lab_state.dart';

final poseTestClipCatalogProvider = Provider<PoseTestClipCatalog>(
  (ref) => const PexelsTestClips(),
);

final testClipPlayerProvider = Provider<TestClipPlayer>(
  (ref) => AgoraTestClipPlayer(ref.watch(agoraEngineHostProvider)),
);

final testClipFilesProvider = Provider<TestClipFiles>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return HttpTestClipFiles(client);
});

final poseVideoAnalyserProvider = Provider<PoseVideoAnalyser>(
  (ref) => const MediaPipeVideoAnalyser(),
);

final poseScorerProvider = Provider<PoseScorer>((ref) => const PoseScorer());

/// Reference passes by "clip id/processor": slow to make, so kept for the
/// app's lifetime (a few hundred small poses per clip).
final referenceTrackCacheProvider = Provider<Map<String, ReferenceTrack>>(
  (ref) => {},
);

/// Lives with the lab screen: leaving it stops the test.
final poseLabControllerProvider =
    NotifierProvider.autoDispose<PoseLabController, PoseLabState>(
      PoseLabController.new,
    );
