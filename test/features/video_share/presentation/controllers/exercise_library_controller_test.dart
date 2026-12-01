import 'dart:async';

import 'package:agora_poc/features/video_share/domain/exercise_video.dart';
import 'package:agora_poc/features/video_share/presentation/controllers/exercise_library_controller.dart';
import 'package:agora_poc/features/video_share/presentation/providers/video_share_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pages of [pageSize] over [total] numbered videos; titles contain their
/// number, and a query keeps only titles containing it.
class FakeLibrary implements ExerciseVideoLibrary {
  FakeLibrary({this.total = 45, this.pageSize = 20});

  final int total;
  final int pageSize;
  final requests = <String>[];
  bool fails = false;

  /// When set, the next fetch waits for it (to test out-of-order answers).
  Completer<void>? hold;

  @override
  Future<ExerciseVideoPage> fetch({
    required int page,
    String query = '',
  }) async {
    requests.add('$page:$query');
    final wait = hold;
    hold = null;
    await wait?.future;
    if (fails) throw const ExerciseLibraryException('down');
    final all = [
      for (var i = 1; i <= total; i++)
        if ('Exercise $i'.contains(query))
          ExerciseVideo(
            id: '$i',
            title: 'Exercise $i',
            videoUrl: Uri.parse('https://cdn.example/$i.mp4'),
          ),
    ];
    final pageCount = (all.length / pageSize).ceil();
    return ExerciseVideoPage(
      videos: all.skip((page - 1) * pageSize).take(pageSize).toList(),
      page: page,
      pageCount: pageCount,
      total: all.length,
    );
  }
}

void main() {
  late FakeLibrary library;
  late ProviderContainer container;

  ExerciseLibraryState state() =>
      container.read(exerciseLibraryControllerProvider);
  ExerciseLibraryController controller() =>
      container.read(exerciseLibraryControllerProvider.notifier);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    library = FakeLibrary();
    container = ProviderContainer.test(
      overrides: [
        exerciseVideoLibraryProvider.overrideWithValue(library),
        librarySearchDebounceProvider.overrideWithValue(Duration.zero),
      ],
    );
    container.listen(exerciseLibraryControllerProvider, (_, _) {});
  });

  test('opening loads the first page only', () async {
    await controller().open();

    expect(state().videos, hasLength(20));
    expect(state().total, 45);
    expect(state().hasMore, isTrue);
    expect(library.requests, ['1:']);
  });

  test('opening again keeps what is loaded', () async {
    await controller().open();
    await controller().open();

    expect(library.requests, ['1:']);
  });

  test('scrolling down appends pages until the end', () async {
    await controller().open();
    await controller().loadMore();
    await controller().loadMore();
    await controller().loadMore();

    expect(state().videos, hasLength(45));
    expect(state().hasMore, isFalse);
    expect(library.requests, ['1:', '2:', '3:']);
  });

  test('a search starts again from page 1 with the query', () async {
    await controller().open();
    controller().search(' 4 ');
    await Future<void>.delayed(const Duration(milliseconds: 5));

    expect(library.requests.last, '1:4');
    expect(state().query, '4');
    expect(state().videos.map((v) => v.title), [
      'Exercise 4',
      'Exercise 14',
      'Exercise 24',
      'Exercise 34',
      'Exercise 40',
      'Exercise 41',
      'Exercise 42',
      'Exercise 43',
      'Exercise 44',
      'Exercise 45',
    ]);
  });

  test('a search with no matches is empty, not an error', () async {
    controller().search('zzz');
    await Future<void>.delayed(const Duration(milliseconds: 5));

    expect(state().isEmpty, isTrue);
    expect(state().hasError, isFalse);
  });

  test('an older, slower answer never replaces a newer search', () async {
    final firstAnswer = library.hold = Completer<void>();
    final slow = controller().open();
    controller().search('7');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    firstAnswer.complete();
    await slow;

    expect(state().query, '7');
    expect(state().videos.map((v) => v.title), [
      'Exercise 7',
      'Exercise 17',
      'Exercise 27',
      'Exercise 37',
    ]);
  });

  test('a failure offers retry, which loads again', () async {
    library.fails = true;
    await controller().open();
    expect(state().hasError, isTrue);
    expect(state().videos, isEmpty);

    library.fails = false;
    await controller().retry();
    await settle();

    expect(state().hasError, isFalse);
    expect(state().videos, hasLength(20));
  });

  test('a failed next page keeps the list and retries that page', () async {
    await controller().open();
    library.fails = true;
    await controller().loadMore();
    expect(state().hasError, isTrue);
    expect(state().videos, hasLength(20));

    library.fails = false;
    await controller().retry();

    expect(state().videos, hasLength(40));
  });
}
