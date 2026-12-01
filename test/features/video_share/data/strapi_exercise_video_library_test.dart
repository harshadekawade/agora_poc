import 'dart:convert';

import 'package:agora_poc/features/video_share/data/strapi_exercise_video_library.dart';
import 'package:agora_poc/features/video_share/domain/exercise_video.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Shaped like the demo CMS's real answer (trimmed to the fields we ask).
Map<String, Object?> row({
  String id = 'doc1',
  String? name = 'Modified Planks',
  Object? video = const {'url': 'https://videos.example/Modified_Planks.mp4'},
  Object? thumbnail = const {
    'url': 'https://img.example/full.png',
    'formats': {
      'thumbnail': {'url': 'https://img.example/thumb.png'},
    },
  },
}) => {
  'id': 1,
  'documentId': id,
  'exercise_name': name,
  'exercise_video': video,
  'thumbnail': thumbnail,
};

String body(List<Object?> rows, {int page = 1, int pageCount = 5}) =>
    jsonEncode({
      'data': rows,
      'meta': {
        'pagination': {
          'page': page,
          'pageSize': 20,
          'pageCount': pageCount,
          'total': 97,
        },
      },
    });

void main() {
  late List<Uri> requested;

  StrapiExerciseVideoLibrary library(http.Response Function() answer) =>
      StrapiExerciseVideoLibrary(
        baseUrl: Uri.parse('https://cms.example/'),
        client: MockClient((request) async {
          requested.add(request.url);
          return answer();
        }),
      );

  setUp(() => requested = []);

  test('asks for one page of exercises that have a video', () async {
    await library(
      () => http.Response(body([]), 200),
    ).fetch(page: 3, query: ' plank ');

    final query = requested.single.queryParameters;
    expect(requested.single.path, '/api/home-exercises');
    expect(query['pagination[page]'], '3');
    expect(query['pagination[pageSize]'], '20');
    expect(query['filters[exercise_video][id][\$notNull]'], 'true');
    expect(query['filters[exercise_name][\$containsi]'], 'plank');
    expect(query['sort'], 'exercise_name:asc');
    // Explicit media fields: a wildcard populate is rejected (400).
    expect(query['populate[exercise_video][fields][0]'], 'url');
  });

  test('an empty search lists everything', () async {
    await library(() => http.Response(body([]), 200)).fetch(page: 1);

    expect(
      requested.single.queryParameters.keys,
      isNot(contains('filters[exercise_name][\$containsi]')),
    );
  });

  test('maps rows to videos, preferring the small thumbnail', () async {
    final page = await library(
      () => http.Response(body([row()], page: 2), 200),
    ).fetch(page: 2);

    final video = page.videos.single;
    expect(video.id, 'doc1');
    expect(video.title, 'Modified Planks');
    expect(
      video.videoUrl.toString(),
      'https://videos.example/Modified_Planks.mp4',
    );
    expect(video.thumbnailUrl.toString(), 'https://img.example/thumb.png');
    expect(page.page, 2);
    expect(page.total, 97);
    expect(page.hasMore, isTrue);
  });

  test('rows that cannot be played are skipped, not fatal', () async {
    final page = await library(
      () => http.Response(
        body([
          row(id: 'no-video', video: null),
          row(id: 'http', video: {'url': 'http://insecure.example/a.mp4'}),
          row(id: 'no-name', name: null),
          'junk',
          row(id: 'ok', thumbnail: null),
        ]),
        200,
      ),
    ).fetch(page: 1);

    expect(page.videos.map((v) => v.id), ['ok']);
    expect(page.videos.single.thumbnailUrl, isNull);
  });

  test('the last page has no more', () async {
    final page = await library(
      () => http.Response(body([], page: 5, pageCount: 5), 200),
    ).fetch(page: 5);

    expect(page.hasMore, isFalse);
  });

  test('server errors and bad answers throw a library error', () async {
    for (final answer in [
      () => http.Response('{"error":{}}', 400),
      () => http.Response('not json', 200),
      () => http.Response('{"data":[]}', 200),
    ]) {
      await expectLater(
        library(answer).fetch(page: 1),
        throwsA(isA<ExerciseLibraryException>()),
      );
    }
  });

  test('no network throws a library error', () async {
    final offline = StrapiExerciseVideoLibrary(
      baseUrl: Uri.parse('https://cms.example/'),
      client: MockClient((_) => throw http.ClientException('offline')),
    );

    await expectLater(
      offline.fetch(page: 1),
      throwsA(isA<ExerciseLibraryException>()),
    );
  });
}
