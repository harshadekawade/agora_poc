import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../domain/pose_lab_sources.dart';

/// Downloads test clips into the app's cache folder, once each.
class HttpTestClipFiles implements TestClipFiles {
  HttpTestClipFiles(this._client);

  static const _folder = 'pose_test_clips';

  final http.Client _client;

  @override
  Future<String> localPathFor(Uri video) async {
    final cache = await getTemporaryDirectory();
    final folder = Directory('${cache.path}/$_folder');
    await folder.create(recursive: true);
    final file = File('${folder.path}/${video.pathSegments.last}');
    if (await file.exists() && await file.length() > 0) return file.path;

    // Written to a temporary name first, so a broken download is never
    // mistaken for a finished clip.
    final partial = File('${file.path}.part');
    final response = await _client.send(http.Request('GET', video));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Clip download failed: HTTP ${response.statusCode}',
        uri: video,
      );
    }
    final sink = partial.openWrite();
    try {
      await response.stream.pipe(sink);
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
    await partial.rename(file.path);
    return file.path;
  }
}
