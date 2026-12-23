import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:just_audio/just_audio.dart';

import 'youtube_direct.dart';

/// Media3 sees a seekable file. Each remote read has a bounded end so
/// that a slow long response cannot starve the decoder indefinitely.
class YouTubeAudio extends StreamAudioSource {
  YouTubeAudio(this.uri, this.length, this.headers);
  final Uri uri;
  final int length;
  final Map<String, String> headers;

  static AudioSource open(Uri uri, Map<String, String>? headers) {
    final length = int.tryParse(uri.queryParameters['clen'] ?? '') ?? 0;
    if (uri.scheme != 'https' ||
        !uri.host.endsWith('.googlevideo.com') ||
        length <= 0) {
      return AudioSource.uri(uri, headers: headers);
    }
    return YouTubeAudio(uri, length, headers ?? {});
  }

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final first = start ?? 0;
    final limit = min(length, end ?? length);
    if (first < 0 || first >= limit) throw RangeError('Invalid audio offset');
    return StreamAudioResponse(
      sourceLength: length,
      contentLength: limit - first,
      offset: first,
      contentType: uri.queryParameters['mime']?.split(';').first ?? 'audio/mp4',
      stream: _read(first, limit),
    );
  }

  Stream<List<int>> _read(int cursor, int limit) async* {
    const timeout = Duration(seconds: 6);
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..autoUncompress = false;
    var retries = 0;
    try {
      while (cursor < limit) {
        final last = min(limit, cursor + 256 * 1024) - 1;
        try {
          final req = await client.getUrl(uri);
          headers.forEach(req.headers.set);
          if (uri.queryParameters['c'] == 'VISIONOS')
            req.headers.set('User-Agent', YouTubeDirect.ua);
          req.headers.set('Accept-Encoding', 'identity');
          req.headers.set('Range', 'bytes=$cursor-$last');
          final res = await req.close().timeout(timeout);
          final whole =
              res.statusCode == 200 &&
              cursor == 0 &&
              res.contentLength == length;
          if (!whole &&
              (res.statusCode != 206 ||
                  res.headers.value('content-range') !=
                      'bytes $cursor-$last/$length')) {
            await res.listen(null).cancel();
            throw HttpException(
              'YouTube range refused (HTTP ${res.statusCode})',
            );
          }
          final stop = whole ? limit : last + 1;
          await for (final bytes in res.timeout(timeout)) {
            final take = min(stop - cursor, bytes.length);
            cursor += take;
            yield take == bytes.length ? bytes : bytes.sublist(0, take);
            if (cursor == stop && whole) return;
          }
          if (cursor != stop)
            throw const HttpException('Incomplete audio range');
          retries = 0;
        } catch (e) {
          if (cursor >= limit) return;
          if (++retries > 1 ||
              e is HttpException && e.message.contains('refused'))
            rethrow;
        }
      }
    } finally {
      client.close(force: true);
    }
  }
}
