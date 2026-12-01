import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../pose_lab/data/library_with_test_clips.dart';
import '../../../pose_lab/presentation/providers/pose_lab_providers.dart';
import '../../data/strapi_exercise_video_library.dart';
import '../../domain/exercise_video.dart';
import '../controllers/exercise_library_controller.dart';
import '../controllers/video_share_controller.dart';
import '../controllers/video_share_state.dart';

/// Where the exercise library lives. Defaults to the demo CMS; another
/// environment is chosen at build time with
/// `--dart-define=EXERCISE_LIBRARY_URL=https://…`.
final exerciseLibraryBaseUrlProvider = Provider<Uri>(
  (ref) => Uri.parse(
    const String.fromEnvironment(
      'EXERCISE_LIBRARY_URL',
      defaultValue: 'https://demo-strapi.spineiq.in/',
    ),
  ),
);

/// The clinic's library, with the pose test clips listed first (POC only:
/// for testing movement tracking on a shared clip).
final exerciseVideoLibraryProvider = Provider<ExerciseVideoLibrary>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return LibraryWithTestClips(
    StrapiExerciseVideoLibrary(
      baseUrl: ref.watch(exerciseLibraryBaseUrlProvider),
      client: client,
    ),
    ref.watch(poseTestClipCatalogProvider),
  );
});

/// Pause in typing before a search is sent. Overridden in tests.
final librarySearchDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 350),
);

final exerciseLibraryControllerProvider =
    NotifierProvider<ExerciseLibraryController, ExerciseLibraryState>(
      ExerciseLibraryController.new,
    );

final videoShareControllerProvider =
    NotifierProvider<VideoShareController, VideoShareState>(
      VideoShareController.new,
    );
