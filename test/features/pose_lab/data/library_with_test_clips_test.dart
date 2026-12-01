import 'package:agora_poc/features/pose_lab/data/library_with_test_clips.dart';
import 'package:agora_poc/features/pose_lab/domain/pose_test_clip.dart';
import 'package:agora_poc/features/video_share/domain/exercise_video.dart';
import 'package:flutter_test/flutter_test.dart';

class _OneVideoLibrary implements ExerciseVideoLibrary {
  @override
  Future<ExerciseVideoPage> fetch({
    required int page,
    String query = '',
  }) async => ExerciseVideoPage(
    videos: [
      ExerciseVideo(
        id: 'cms-$page',
        title: 'Cat-cow',
        videoUrl: Uri.parse('https://cms/$page.mp4'),
      ),
    ],
    page: page,
    pageCount: 2,
    total: 2,
  );
}

class _Clips implements PoseTestClipCatalog {
  @override
  final clips = [
    PoseTestClip(
      id: 'squats',
      title: 'Squats at home',
      tests: 'Moderate pace',
      videoUrl: Uri.parse('https://clips/squats.mp4'),
      sourcePage: Uri.parse('https://clips/squats'),
    ),
  ];
}

void main() {
  final library = LibraryWithTestClips(_OneVideoLibrary(), _Clips());

  test('test clips come first on the first page', () async {
    final page = await library.fetch(page: 1);

    expect(page.videos.map((video) => video.id), ['test-squats', 'cms-1']);
    expect(page.videos.first.title, 'Test · Squats at home');
    expect(page.total, 3);
    expect(page.pageCount, 2);
  });

  test('later pages are the library unchanged', () async {
    final page = await library.fetch(page: 2);

    expect(page.videos.map((video) => video.id), ['cms-2']);
  });

  test('a search shows only matching clips', () async {
    final hit = await library.fetch(page: 1, query: 'squat');
    final miss = await library.fetch(page: 1, query: 'bridge');

    expect(hit.videos.first.id, 'test-squats');
    expect(miss.videos.map((video) => video.id), ['cms-1']);
  });
}
