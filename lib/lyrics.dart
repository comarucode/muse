import 'dart:convert';
import 'dart:io';

import 'data.dart';

typedef Line = ({Duration at, String text});

class Lyrics {
  const Lyrics(this.lines, {required this.synced});
  final List<Line> lines;

  /// Whether each line carries its time.
  final bool synced;

  bool get hasTimedText =>
      synced && lines.any((line) => line.text.trim().isNotEmpty);

  // Latest started line, including empty markers for instrumental breaks.
  String atPosition(Duration position) {
    final i = indexAt(position);
    return i < 0 ? '' : lines[i].text;
  }

  int indexAt(Duration position) {
    if (!synced) return -1;
    var low = 0, high = lines.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (lines[mid].at <= position) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low - 1;
  }
}

/// Song texts from LRCLIB, an open lyrics database. Only the title and artist
/// of the song are sent.
class LyricsSource {
  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);
  static void invalidate(Track t) => _cache.remove(t.id);
  static final _cache = <int, Lyrics?>{};

  static final _noise = RegExp(
    r'[(\[【].*?[)\]】]|\b(official|video|audio|lyrics?|free ?dl|prod\.?.*)\b',
    caseSensitive: false,
  );

  /// Uploads are often titled "Artist - Song (Official Video)".
  static ({String title, String artist}) clean(Track t) {
    var title = t.title.replaceAll(_noise, ' ');
    var artist = t.artist.split(RegExp(r',| и | & ')).first;
    final dash = title.split(RegExp(r'\s[-–—]\s'));
    if (dash.length >= 2) {
      artist = dash.first;
      title = dash.sublist(1).join(' ');
    }
    String tidy(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return (title: tidy(title), artist: tidy(artist));
  }

  static List<Line> parseLrc(String lrc) {
    final stamp = RegExp(r'\[(\d+):(\d{2})(?:[.:](\d{1,3}))?\]');
    final out = <Line>[];
    final offset =
        int.tryParse(
          RegExp(
                r'\[offset:([+-]?\d+)\]',
                caseSensitive: false,
              ).firstMatch(lrc)?[1] ??
              '',
        ) ??
        0;
    for (final raw in const LineSplitter().convert(lrc)) {
      final stamps = stamp.allMatches(raw).toList();
      if (stamps.isEmpty) continue;
      final text = raw
          .substring(stamps.last.end)
          .replaceAll(RegExp(r'<\d+:\d{2}(?:[.:]\d+)?>'), '')
          .trim();
      for (final m in stamps) {
        out.add((
          at: Duration(
            minutes: int.parse(m[1]!),
            seconds: int.parse(m[2]!),
            milliseconds: int.parse((m[3] ?? '0').padRight(3, '0')) - offset,
          ),
          text: text,
        ));
      }
    }
    return out..sort((a, b) => a.at.compareTo(b.at));
  }

  /// The best record for a song of this length, or null.
  static Lyrics? choose(List results, int seconds) {
    int off(Map m) => (((m['duration'] as num?) ?? 0) - seconds).abs().round();
    final near = results.cast<Map>().toList()
      ..sort((a, b) => off(a).compareTo(off(b)));
    // Timed text must belong to the very same recording.
    for (final m in near) {
      final s = m['syncedLyrics'] as String?;
      if (s != null && s.isNotEmpty && off(m) <= 4) {
        final lines = parseLrc(s);
        if (lines.any((l) => l.text.isNotEmpty))
          return Lyrics(lines, synced: true);
      }
    }
    for (final m in near) {
      final p = m['plainLyrics'] as String?;
      if (p != null && p.trim().isNotEmpty && off(m) <= 20) {
        return Lyrics([
          for (final l in const LineSplitter().convert(p.trim()))
            (at: Duration.zero, text: l),
        ], synced: false);
      }
    }
    return null;
  }

  static Future<List> _request(String path, Map<String, String> query) async {
    final req = await _client.getUrl(
      Uri.https('lrclib.net', '/api/$path', query),
    );
    req.headers.set('User-Agent', 'Muse/1.0 (Android)');
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return [];
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final data = jsonDecode(text);
    return data is List ? data : [data];
  }

  static final _pending = <int, Future<Lyrics?>>{};
  static Future<Lyrics?> find(Track t) {
    if (_cache.containsKey(t.id)) return Future.value(_cache[t.id]);
    return _pending.putIfAbsent(
      t.id,
      () => _lookup(t).whenComplete(() {
        _pending.remove(t.id);
      }),
    );
  }

  static Future<Lyrics?> _lookup(Track t) async {
    final c = clean(t);
    final query = {'track_name': c.title, 'artist_name': c.artist};
    Lyrics? fallback;
    Object? failure;
    for (final (path, params) in [
      ('get', {...query, 'duration': t.seconds.toString()}),
      ('search', query),
      ('search', {'q': '${c.artist} ${c.title}'}),
    ]) {
      try {
        final result = choose(
          await _request(path, params).timeout(const Duration(seconds: 5)),
          t.seconds,
        );
        if (result != null && result.hasTimedText) return _cache[t.id] = result;
        fallback ??= result;
      } catch (e) {
        failure = e;
      }
    }
    if (failure != null && fallback == null) throw failure;
    return _cache[t.id] = fallback;
  }
}
