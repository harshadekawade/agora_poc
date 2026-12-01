import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/exercise_video.dart';

/// Reads the CMS's `home-exercises` collection (Strapi 5 REST) as the video
/// library (Adapter). Only exercises that have a video are listed.
///
/// Strapi returns `{data: [...], meta: {pagination: {page, pageCount,
/// total}}}`. Media is populated with explicit fields: a wildcard populate
/// on media fields is rejected by this Strapi (400).
class StrapiExerciseVideoLibrary implements ExerciseVideoLibrary {
  StrapiExerciseVideoLibrary({
    required Uri baseUrl,
    required http.Client client,
    this.locale = 'en',
    this.pageSize = defaultPageSize,
    this.timeout = defaultTimeout,
  }) : _baseUrl = baseUrl,
       _client = client;

  static const defaultPageSize = 20;
  static const defaultTimeout = Duration(seconds: 15);
  static const _collectionPath = 'api/home-exercises';
  static const _httpOk = 200;

  final Uri _baseUrl;
  final http.Client _client;
  final String locale;
  final int pageSize;
  final Duration timeout;

  @override
  Future<ExerciseVideoPage> fetch({
    required int page,
    String query = '',
  }) async {
    final http.Response response;
    try {
      response = await _client
          .get(requestUri(page: page, query: query))
          .timeout(timeout);
    } catch (error) {
      throw ExerciseLibraryException('Could not reach the library: $error');
    }
    if (response.statusCode != _httpOk) {
      throw ExerciseLibraryException('Library answered ${response.statusCode}');
    }
    return _parse(response.body);
  }

  /// Visible for tests.
  Uri requestUri({required int page, required String query}) {
    final search = query.trim();
    return _baseUrl
        .resolve(_collectionPath)
        .replace(
          queryParameters: {
            'locale': locale,
            'sort': 'exercise_name:asc',
            'pagination[page]': '$page',
            'pagination[pageSize]': '$pageSize',
            'fields[0]': 'exercise_name',
            'populate[exercise_video][fields][0]': 'url',
            'populate[thumbnail][fields][0]': 'url',
            'populate[thumbnail][fields][1]': 'formats',
            'filters[exercise_video][id][\$notNull]': 'true',
            if (search.isNotEmpty)
              'filters[exercise_name][\$containsi]': search,
          },
        );
  }

  static ExerciseVideoPage _parse(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      throw const ExerciseLibraryException('Library sent malformed JSON');
    }
    if (json case {
      'data': final List<Object?> data,
      'meta': {
        'pagination': {
          'page': final int page,
          'pageCount': final int pageCount,
          'total': final int total,
        },
      },
    }) {
      return ExerciseVideoPage(
        // A row that can't be played is skipped, not fatal.
        videos: [for (final row in data) ?_parseVideo(row)],
        page: page,
        pageCount: pageCount,
        total: total,
      );
    }
    throw const ExerciseLibraryException('Library sent an unexpected shape');
  }

  static ExerciseVideo? _parseVideo(Object? row) {
    if (row is! Map<String, Object?>) return null;
    if (row case {
      'documentId': final String id,
      'exercise_name': final String title,
      'exercise_video': {'url': final String url},
    }) {
      final videoUrl = _httpsUri(url);
      if (videoUrl == null || title.trim().isEmpty) return null;
      return ExerciseVideo(
        id: id,
        title: title.trim(),
        videoUrl: videoUrl,
        thumbnailUrl: _thumbnailOf(row['thumbnail']),
      );
    }
    return null;
  }

  /// The smallest rendition: the list shows ~56 px tall images.
  static Uri? _thumbnailOf(Object? thumbnail) => switch (thumbnail) {
    {'formats': {'thumbnail': {'url': final String url}}} => _httpsUri(url),
    {'url': final String url} => _httpsUri(url),
    _ => null,
  };

  static Uri? _httpsUri(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && uri.isScheme('https') && uri.host.isNotEmpty
        ? uri
        : null;
  }
}
