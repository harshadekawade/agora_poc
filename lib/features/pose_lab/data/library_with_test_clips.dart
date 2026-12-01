import '../../video_share/domain/exercise_video.dart';
import '../domain/pose_test_clip.dart';

/// The exercise library with the pose test clips listed first (Decorator
/// pattern), so a doctor can share a clip into a call and track its
/// movement: a two-phone test of tracking with no person in front of a
/// camera. Clips are filtered by the same search text.
class LibraryWithTestClips implements ExerciseVideoLibrary {
  const LibraryWithTestClips(this._library, this._catalog);

  static const _idPrefix = 'test-';
  static const _titlePrefix = 'Test · ';

  final ExerciseVideoLibrary _library;
  final PoseTestClipCatalog _catalog;

  @override
  Future<ExerciseVideoPage> fetch({
    required int page,
    String query = '',
  }) async {
    final inner = await _library.fetch(page: page, query: query);
    if (page != 1) return inner;
    final clips = _matching(query);
    return ExerciseVideoPage(
      videos: [...clips, ...inner.videos],
      page: inner.page,
      pageCount: inner.pageCount,
      total: inner.total + clips.length,
    );
  }

  List<ExerciseVideo> _matching(String query) {
    final words = query.trim().toLowerCase();
    return [
      for (final clip in _catalog.clips)
        if (words.isEmpty || clip.title.toLowerCase().contains(words))
          ExerciseVideo(
            id: '$_idPrefix${clip.id}',
            title: '$_titlePrefix${clip.title}',
            videoUrl: clip.videoUrl,
          ),
    ];
  }
}
