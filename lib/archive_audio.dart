part of 'streaming.dart';

/// Explicit lossless search. Never substitute a different recording on failure.
class ArchiveAudio {
  static const prefix = 'https://archive.org/download/';
  static bool owns(Track t) =>
      t.endpoint?.startsWith(prefix) == true &&
      t.endpoint!.toLowerCase().endsWith('.flac');

  static Future<List<Track>> search(
    String input, {
    Future<String> Function(String)? fetch,
  }) async {
    final get =
        fetch ??
        ((String url) =>
            Streaming._getOnce(url, timeout: const Duration(seconds: 7)));
    final words = RegExp(
      r'[\p{L}\p{N}]+',
      unicode: true,
    ).allMatches(input).map((m) => '"${m[0]}"').take(10).join(' AND ');
    if (words.isEmpty) return [];
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q':
          'collection:netlabels AND mediatype:audio AND format:"Flac" AND ($words)',
      'fl[]': 'identifier',
      'rows': '6',
      'output': 'json',
    });
    final docs = jsonDecode(await get('$uri'))['response']['docs'] as List;
    final ids = docs
        .whereType<Map>()
        .map((d) => d['identifier'])
        .whereType<String>()
        .where((id) => RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9_.-]*$').hasMatch(id))
        .take(6);
    int completed = 0;
    final albums = await Future.wait(
      ids.map((id) async {
        try {
          final data =
              jsonDecode(await get('https://archive.org/metadata/$id')) as Map;
          final tracks = parse(id, data);
          completed++;
          return tracks;
        } catch (_) {
          return <Track>[];
        }
      }),
    );
    if (ids.isNotEmpty && completed == 0)
      throw const HttpException('Archive unavailable');
    return [for (final album in albums) ...album];
  }

  static List<Track> parse(String id, Map data) {
    final meta = data['metadata'] as Map;
    if (meta['access-restricted-item'].toString() == 'true' ||
        data['is_dark'] == true)
      return [];
    String label(dynamic v) =>
        v is List ? v.join(', ') : v?.toString().trim() ?? '';
    final out = <Track>[];
    for (final f in (data['files'] as List).whereType<Map>()) {
      final name = label(f['name']);
      if (!name.toLowerCase().endsWith('.flac') ||
          f['private'].toString() == 'true' ||
          name.split('/').any((x) => x.isEmpty || x == '.' || x == '..'))
        continue;
      final url =
          '$prefix$id/${name.split('/').map(Uri.encodeComponent).join('/')}';
      var key = 0;
      for (final c in url.codeUnits) {
        key = (key * 31 + c) & 0xffffffffffff;
      }
      final title = label(f['title']);
      final artist = label(f['artist'] ?? f['creator'] ?? meta['creator']);
      final seconds = label(f['length'])
          .split(':')
          .fold<double>(0, (n, v) => 60 * n + (double.tryParse(v) ?? 0));
      out.add(
        Track(
          -(1 << 48) - key,
          title.isEmpty
              ? name
                    .split('/')
                    .last
                    .substring(0, name.split('/').last.length - 5)
              : title,
          artist.isEmpty ? 'Internet Archive' : artist,
          'FLAC',
          seconds.isFinite && seconds > 0 ? seconds.round() : 0,
          CoverStyle.vinyl,
          art: 'https://archive.org/services/img/$id',
          endpoint: url,
        ),
      );
      if (out.length >= 50) break;
    }
    return out;
  }

  // Read STREAMINFO, even when the server ignores Range or splits the header.
  static Future<({int bits, int hz})> inspect(Stream<List<int>> stream) async {
    final bytes = <int>[];
    await for (final chunk in stream) {
      bytes.addAll(chunk.take(42 - bytes.length));
      if (bytes.length == 42) break;
    }
    if (bytes.length != 42 ||
        String.fromCharCodes(bytes.take(4)) != 'fLaC' ||
        bytes[4] & 127 != 0 ||
        bytes[5] != 0 ||
        bytes[6] != 0 ||
        bytes[7] != 34) {
      throw const FormatException('Missing FLAC STREAMINFO');
    }
    final hz = (bytes[18] << 12) | (bytes[19] << 4) | (bytes[20] >> 4);
    final bits = (((bytes[20] & 1) << 4) | (bytes[21] >> 4)) + 1;
    if (hz == 0 || bits < 4) throw const FormatException('Invalid FLAC stream');
    return (bits: bits, hz: hz);
  }

  static Future<void> verify(String url) async {
    final request = await Streaming._client.getUrl(Uri.parse(url));
    request.headers.set('Range', 'bytes=0-41');
    request.headers.set('Accept-Encoding', 'identity');
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 && response.statusCode != 206) {
      await response.listen(null).cancel();
      throw HttpException('Archive HTTP ${response.statusCode}');
    }
    final info = await inspect(response.timeout(const Duration(seconds: 8)));
    if (formats.length >= 100) formats.remove(formats.keys.first);
    formats[url] =
        'FLAC · ${info.bits} бит · ${info.hz % 1000 == 0 ? info.hz ~/ 1000 : info.hz / 1000} кГц';
  }

  static final formats = <String, String>{};
}
