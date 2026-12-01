import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/exercise_video.dart';
import '../providers/video_share_providers.dart';

@immutable
class ExerciseLibraryState {
  const ExerciseLibraryState({
    this.query = '',
    this.videos = const [],
    this.page = 0,
    this.hasMore = false,
    this.total = 0,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasError = false,
  });

  final String query;
  final List<ExerciseVideo> videos;

  /// Last page loaded (1-based); 0 before the first.
  final int page;
  final bool hasMore;
  final int total;

  /// Loading the first page (new search or first open).
  final bool isLoading;
  final bool isLoadingMore;

  /// The last request failed; offer a retry.
  final bool hasError;

  bool get isEmpty => !isLoading && !hasError && videos.isEmpty && page > 0;
}

/// The doctor's searchable, paged view of the exercise video library.
///
/// Loads one page at a time as the list scrolls, so a library of hundreds
/// of videos opens fast. A slow answer to an older search never overwrites
/// a newer one.
class ExerciseLibraryController extends Notifier<ExerciseLibraryState> {
  Timer? _searchDebounce;

  /// Increases with every new first-page request; older answers are dropped.
  int _generation = 0;

  @override
  ExerciseLibraryState build() {
    ref.onDispose(() => _searchDebounce?.cancel());
    return const ExerciseLibraryState();
  }

  /// Loads the first page unless it is already there.
  Future<void> open() async {
    if (state.page > 0 && !state.hasError) return;
    await _loadFirstPage(state.query);
  }

  Future<void> retry() =>
      state.videos.isEmpty ? _loadFirstPage(state.query) : loadMore();

  /// Waits for a pause in typing before asking the server.
  void search(String query) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      ref.read(librarySearchDebounceProvider),
      () => unawaited(_loadFirstPage(query.trim())),
    );
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoading || state.isLoadingMore) return;
    final generation = _generation;
    state = _copy(isLoadingMore: true, hasError: false);
    try {
      final next = await ref
          .read(exerciseVideoLibraryProvider)
          .fetch(page: state.page + 1, query: state.query);
      if (!ref.mounted || generation != _generation) return;
      state = ExerciseLibraryState(
        query: state.query,
        videos: [...state.videos, ...next.videos],
        page: next.page,
        hasMore: next.hasMore,
        total: next.total,
      );
    } on ExerciseLibraryException {
      if (!ref.mounted || generation != _generation) return;
      state = _copy(isLoadingMore: false, hasError: true);
    }
  }

  Future<void> _loadFirstPage(String query) async {
    final generation = ++_generation;
    state = ExerciseLibraryState(query: query, isLoading: true);
    try {
      final first = await ref
          .read(exerciseVideoLibraryProvider)
          .fetch(page: 1, query: query);
      if (!ref.mounted || generation != _generation) return;
      state = ExerciseLibraryState(
        query: query,
        videos: first.videos,
        page: first.page,
        hasMore: first.hasMore,
        total: first.total,
      );
    } on ExerciseLibraryException {
      if (!ref.mounted || generation != _generation) return;
      state = ExerciseLibraryState(query: query, hasError: true);
    }
  }

  ExerciseLibraryState _copy({
    required bool isLoadingMore,
    required bool hasError,
  }) => ExerciseLibraryState(
    query: state.query,
    videos: state.videos,
    page: state.page,
    hasMore: state.hasMore,
    total: state.total,
    isLoadingMore: isLoadingMore,
    hasError: hasError,
  );
}
