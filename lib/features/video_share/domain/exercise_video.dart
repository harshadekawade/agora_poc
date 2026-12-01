import 'package:flutter/foundation.dart';

/// An exercise video from the clinic's library, played from its URL (never
/// stored on the phone).
@immutable
class ExerciseVideo {
  const ExerciseVideo({
    required this.id,
    required this.title,
    required this.videoUrl,
    this.thumbnailUrl,
  });

  final String id;
  final String title;

  /// A streamable https video (MP4 or HLS).
  final Uri videoUrl;
  final Uri? thumbnailUrl;

  @override
  bool operator ==(Object other) => other is ExerciseVideo && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// One page of library results.
@immutable
class ExerciseVideoPage {
  const ExerciseVideoPage({
    required this.videos,
    required this.page,
    required this.pageCount,
    required this.total,
  });

  final List<ExerciseVideo> videos;

  /// 1-based.
  final int page;
  final int pageCount;
  final int total;

  bool get hasMore => page < pageCount;
}

/// The library could not be loaded (network, server, or bad data).
class ExerciseLibraryException implements Exception {
  const ExerciseLibraryException(this.message);

  final String message;

  @override
  String toString() => 'ExerciseLibraryException: $message';
}

/// Searchable, paged list of exercise videos a doctor can share (Repository
/// pattern: the call never knows which backend serves it).
abstract interface class ExerciseVideoLibrary {
  /// [page] is 1-based. An empty [query] lists everything. Throws
  /// [ExerciseLibraryException].
  Future<ExerciseVideoPage> fetch({required int page, String query = ''});
}
