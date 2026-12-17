import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'accounts.dart';
import 'data.dart';
import 'store.dart';
import 'streaming.dart';

typedef Line = ({Duration at, String text});

/// One sung piece of a line: a word, or a syllable of one. [text] keeps the
/// space that follows it, so the pieces of a line join back into the line.
typedef Word = ({Duration at, Duration end, String text});

class Lyrics {
  const Lyrics(this.lines, {required this.synced, this.words, this.source});
  final List<Line> lines;

  /// Whether each line carries its time.
  final bool synced;

  /// The timed pieces of each line, in step with [lines]; an empty list for
  /// a line known only as a whole. Null when no line has them.
  final List<List<Word>>? words;

  /// Where the text came from, in words for the listener.
  final String? source;

  bool get hasTimedText =>
      synced && lines.any((line) => line.text.trim().isNotEmpty);

  /// Whether the words light up one by one.
  bool get hasWords => synced && (words?.any((w) => w.isNotEmpty) ?? false);

  List<Word> wordsOf(int i) {
    final w = words;
    return w == null || i < 0 || i >= w.length ? const [] : w[i];
  }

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

/// Where song texts come from, best first. Word-timed answers win over
/// line-timed ones whatever their place.
enum LyricsProvider {
  yandex('Яндекс Музыка', 'Тексты самого Яндекса, по строкам'),
  better('BetterLyrics', 'Тексты Apple Music, по словам'),
  plus('LyricsPlus', 'Apple Music, QQ Music и Musixmatch, по словам'),
  lrclib('LRCLIB', 'Открытая база, по строкам и по словам'),
  unison('Unison', 'Тексты, которые размечают сами слушатели');

  const LyricsProvider(this.label, this.about);
  final String label, about;
}

/// The listener's lyrics choices: which providers are asked, whether words
/// light up one by one, and how far each song's text is shifted.
class LyricsPrefs extends ChangeNotifier {
  LyricsPrefs._();
  static final instance = LyricsPrefs._();

  final _off = <LyricsProvider>{};
  bool _words = true;
  final _shift = <String, int>{};

  bool enabled(LyricsProvider p) => !_off.contains(p);
  bool get words => _words;

  List<LyricsProvider> get order => [
    for (final p in LyricsProvider.values)
      if (enabled(p)) p,
  ];

  Future<void> load() async {
    final m = await Store.read('lyrics');
    if (m is! Map) return;
    _off
      ..clear()
      ..addAll([
        for (final n in (m['off'] as List? ?? const []))
          ?LyricsProvider.values.where((p) => p.name == n).firstOrNull,
      ]);
    _words = m['words'] as bool? ?? true;
    _shift
      ..clear()
      ..addAll({
        for (final e in ((m['shift'] as Map?) ?? const {}).entries)
          '${e.key}': (e.value as num).toInt(),
      });
    notifyListeners();
  }

  Future<void> _save() => Store.write('lyrics', {
    'off': [for (final p in _off) p.name],
    'words': _words,
    'shift': _shift,
  });

  void toggle(LyricsProvider p) {
    _off.contains(p) ? _off.remove(p) : _off.add(p);
    LyricsSource.forget();
    notifyListeners();
    _save();
  }

  set words(bool v) {
    _words = v;
    notifyListeners();
    _save();
  }

  static String _key(Track t) => t.endpoint ?? '${t.id}';

  /// How far ahead the text runs for [t]: positive shows it earlier.
  Duration shiftOf(Track t) => Duration(milliseconds: _shift[_key(t)] ?? 0);

  void setShift(Track t, Duration d) {
    final ms = d.inMilliseconds.clamp(-10000, 10000);
    if (ms == 0) {
      _shift.remove(_key(t));
    } else {
      _shift[_key(t)] = ms;
    }
    notifyListeners();
    _save();
  }
}

/// Song texts from several open services and, with an account, Yandex
/// Music. Only the title, artist and length of the song are sent.
class LyricsSource {
  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);
  static void invalidate(Track t) => _cache.remove(t.id);
  static void forget() => _cache.clear();
  static final _cache = <int, Lyrics?>{};

  /// Fetches a page: the body, or null when there is nothing there.
  /// Replaceable in tests.
  @visibleForTesting
  static Future<String?> Function(Uri uri) get = _get;

  static Future<String?> _get(Uri uri) async {
    final req = await _client.getUrl(uri);
    req.headers.set('User-Agent', 'Muse/1.0 (Android)');
    req.headers.set('Accept', 'application/json, */*');
    final res = await req.close().timeout(const Duration(seconds: 9));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    return text;
  }

  /// Yandex's own text for a track it holds; replaceable in tests.
  @visibleForTesting
  static Future<String?> Function(Track t) yandex = _yandex;

  static Future<String?> _yandex(Track t) async {
    final a = Accounts.instance;
    if (!a.connected(Service.yandex)) return null;
    var e = t.endpoint ?? '';
    if (!e.startsWith('ya:')) {
      final c = clean(t);
      final found = await a.yandexSearch('${c.artist} ${c.title}');
      final match = Streaming.verifiedMatch(t, found);
      if (match == null) return null;
      e = match.endpoint!;
    }
    return a.yandexLyrics(e.substring(3));
  }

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

  // ---------------------------------------------------------------- Parsing

  static final _wordStamp = RegExp(r'<(\d+):(\d{2})(?:[.:](\d{1,3}))?>');

  static Duration _stamp(Match m, [int offset = 0]) => Duration(
    minutes: int.parse(m[1]!),
    seconds: int.parse(m[2]!),
    milliseconds: int.parse((m[3] ?? '0').padRight(3, '0')) - offset,
  );

  static List<Line> parseLrc(String lrc) => parseLrcWords(lrc).lines;

  /// Lines of an LRC text, with the words when it is the enhanced kind
  /// that times each one: `[00:12.00]<00:12.00>so <00:12.40>far`.
  static ({List<Line> lines, List<List<Word>> words}) parseLrcWords(
    String lrc,
  ) {
    final stamp = RegExp(r'\[(\d+):(\d{2})(?:[.:](\d{1,3}))?\]');
    final offset =
        int.tryParse(
          RegExp(
                r'\[offset:([+-]?\d+)\]',
                caseSensitive: false,
              ).firstMatch(lrc)?[1] ??
              '',
        ) ??
        0;
    final rows = <(Line, List<Word>)>[];
    for (final raw in const LineSplitter().convert(lrc)) {
      final stamps = stamp.allMatches(raw).toList();
      if (stamps.isEmpty) continue;
      final body = raw.substring(stamps.last.end);
      final text = body.replaceAll(_wordStamp, '').trim();
      final words = <Word>[];
      final tags = _wordStamp.allMatches(body).toList();
      for (final (i, m) in tags.indexed) {
        final piece = body.substring(
          m.end,
          i + 1 < tags.length ? tags[i + 1].start : body.length,
        );
        if (piece.trim().isEmpty) {
          if (words.isNotEmpty) {
            final last = words.removeLast();
            words.add((
              at: last.at,
              end: _stamp(m, offset),
              text: '${last.text}$piece',
            ));
          }
          continue;
        }
        words.add((at: _stamp(m, offset), end: _stamp(m, offset), text: piece));
      }
      // Each word lasts until the next one starts.
      for (var i = 0; i + 1 < words.length; i++) {
        if (words[i].end <= words[i].at) {
          words[i] = (
            at: words[i].at,
            end: words[i + 1].at,
            text: words[i].text,
          );
        }
      }
      if (words.isNotEmpty && words.last.end <= words.last.at) {
        final w = words.removeLast();
        words.add((
          at: w.at,
          end: w.at + const Duration(milliseconds: 600),
          text: w.text,
        ));
      }
      for (final m in stamps) {
        rows.add(((at: _stamp(m, offset), text: text), words));
      }
    }
    rows.sort((a, b) => a.$1.at.compareTo(b.$1.at));
    return (
      lines: [for (final r in rows) r.$1],
      words: [for (final r in rows) r.$2],
    );
  }

  static String _unescape(String s) => s
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&');

  /// `12.5`, `1:02.345`, `0:01:02.345` or `12.5s`, as a duration.
  static Duration? _clock(String? raw) {
    if (raw == null) return null;
    var s = raw.trim();
    if (s.endsWith('ms')) {
      final v = double.tryParse(s.substring(0, s.length - 2));
      return v == null ? null : Duration(microseconds: (v * 1000).round());
    }
    if (s.endsWith('s')) s = s.substring(0, s.length - 1);
    var seconds = 0.0;
    for (final part in s.split(':')) {
      final v = double.tryParse(part);
      if (v == null) return null;
      seconds = seconds * 60 + v;
    }
    return Duration(microseconds: (seconds * 1e6).round());
  }

  static String? _attr(String tag, String name) =>
      RegExp('\\b$name="([^"]*)"').firstMatch(tag)?[1];

  /// Apple Music's TTML: each `<p>` a line, each `<span>` a timed word or
  /// syllable. Backing vocals and translations are left out.
  static Lyrics? parseTtml(String ttml, {String? source}) {
    final lines = <Line>[];
    final words = <List<Word>>[];
    final p = RegExp(r'<p\b([^>]*)>(.*?)</p>', dotAll: true);
    // Background vocals and translations nest spans in a span: drop them
    // first, inner ones and all.
    final aside = RegExp(
      r'<span\b[^>]*ttm:role="x-[^"]*"[^>]*>(?:[^<]|<span\b[^>]*>[^<]*</span>)*</span>',
      dotAll: true,
    );
    final span = RegExp(r'<span\b([^>]*)>([^<]*)</span>');
    for (final m in p.allMatches(ttml)) {
      final at = _clock(_attr(m[1]!, 'begin'));
      if (at == null) continue;
      final inner = m[2]!.replaceAll(aside, '');
      final pieces = <Word>[];
      var cursor = 0;
      for (final s in span.allMatches(inner)) {
        // Whatever sits between two spans (a space, usually) belongs to the
        // piece before it.
        final between = inner
            .substring(cursor, s.start)
            .replaceAll(RegExp(r'<[^>]*>'), '');
        if (between.isNotEmpty && pieces.isNotEmpty) {
          final last = pieces.removeLast();
          pieces.add((
            at: last.at,
            end: last.end,
            text: last.text + _unescape(between),
          ));
        }
        cursor = s.end;
        final start = _clock(_attr(s[1]!, 'begin'));
        final end = _clock(_attr(s[1]!, 'end'));
        final text = _unescape(s[2]!);
        if (start == null || text.isEmpty) continue;
        pieces.add((
          at: start,
          end: end ?? start + const Duration(milliseconds: 400),
          text: text,
        ));
      }
      final text = pieces.isNotEmpty
          ? pieces.map((w) => w.text).join().trim()
          : _unescape(inner.replaceAll(RegExp(r'<[^>]*>'), '')).trim();
      if (text.isEmpty) continue;
      lines.add((at: at, text: text.replaceAll(RegExp(r'\s+'), ' ')));
      words.add(pieces);
    }
    if (lines.isEmpty) return null;
    return Lyrics(
      lines,
      synced: true,
      words: words.any((w) => w.isNotEmpty) ? words : null,
      source: source,
    );
  }

  /// LyricsPlus's own JSON: lines with their syllables.
  static Lyrics? parsePlus(Map data, {String? source}) {
    final rows = (data['lyrics'] as List?) ?? const [];
    final lines = <Line>[];
    final words = <List<Word>>[];
    for (final r in rows.whereType<Map>()) {
      final time = (r['time'] as num?)?.toInt();
      if (time == null) continue;
      final pieces = <Word>[];
      for (final s in ((r['syllabus'] as List?) ?? const []).whereType<Map>()) {
        final text = '${s['text'] ?? ''}';
        if (s['isBackground'] == true || s['time'] is! num || text.isEmpty) {
          continue;
        }
        // Some catalogues time the spaces too: they belong to the word
        // before them.
        if (text.trim().isEmpty) {
          if (pieces.isNotEmpty) {
            final last = pieces.removeLast();
            pieces.add((at: last.at, end: last.end, text: last.text + text));
          }
          continue;
        }
        final start = (s['time'] as num).toInt();
        pieces.add((
          at: Duration(milliseconds: start),
          end: Duration(
            milliseconds: start + ((s['duration'] as num?)?.toInt() ?? 300),
          ),
          text: text,
        ));
      }
      final text = pieces.isNotEmpty
          ? pieces.map((w) => w.text).join().trim()
          : '${r['text'] ?? ''}'.trim();
      if (text.isEmpty) continue;
      final at = pieces.isNotEmpty && pieces.first.at.inMilliseconds < time
          ? pieces.first.at
          : Duration(milliseconds: time);
      lines.add((at: at, text: text));
      words.add(pieces);
    }
    if (lines.isEmpty) return null;
    final timed = lines.any((l) => l.at > Duration.zero);
    return Lyrics(
      lines,
      synced: timed,
      words: timed && words.any((w) => w.isNotEmpty) ? words : null,
      source: source,
    );
  }

  /// LRCLIB's `lyricsfile`: a small YAML document with each line's words.
  static Lyrics? parseLyricsFile(String yaml, {String? source}) {
    String value(String raw) {
      final v = raw.trim();
      if (v.startsWith('"')) {
        try {
          return jsonDecode(v) as String;
        } catch (_) {
          return v.substring(1, v.length - (v.endsWith('"') ? 1 : 0));
        }
      }
      if (v.startsWith("'") && v.endsWith("'") && v.length >= 2) {
        return v.substring(1, v.length - 1).replaceAll("''", "'");
      }
      return v;
    }

    // Read into plain maps first: `end_ms` is optional, so a word's end
    // is known only once the next word or line is seen.
    final rows = <Map<String, Object?>>[];
    Map<String, Object?>? word;
    var inLines = false;
    for (final raw in const LineSplitter().convert(yaml)) {
      if (raw.startsWith('lines:')) {
        inLines = true;
        continue;
      }
      if (!inLines) continue;
      if (raw.isNotEmpty && !raw.startsWith(' ') && !raw.startsWith('-')) {
        break;
      }
      final m = RegExp(r'^( *)(- )?(\w+):(.*)$').firstMatch(raw);
      if (m == null) continue;
      final depth = m[1]!.length + (m[2] == null ? 0 : 2);
      final key = m[3]!, rest = m[4]!;
      if (m[2] != null && m[1]!.isEmpty) {
        rows.add({'words': <Map<String, Object?>>[]});
        word = null;
      } else if (m[2] != null && rows.isNotEmpty) {
        word = {};
        (rows.last['words'] as List).add(word);
      }
      if (rows.isEmpty || key == 'words') continue;
      final target = depth >= 4 && word != null ? word : rows.last;
      target[key] = key == 'text' ? value(rest) : int.tryParse(rest.trim());
    }

    final lines = <Line>[];
    final words = <List<Word>>[];
    for (final (i, r) in rows.indexed) {
      final text = '${r['text'] ?? ''}'.trim();
      final at = r['start_ms'] as int?;
      if (at == null || text.isEmpty) continue;
      final lineEnd =
          r['end_ms'] as int? ??
          (i + 1 < rows.length ? rows[i + 1]['start_ms'] as int? : null) ??
          at + 4000;
      final raw = [
        for (final w in (r['words'] as List).cast<Map<String, Object?>>())
          if (w['start_ms'] is int && '${w['text'] ?? ''}'.isNotEmpty) w,
      ];
      lines.add((at: Duration(milliseconds: at), text: text));
      words.add([
        for (final (j, w) in raw.indexed)
          (
            at: Duration(milliseconds: w['start_ms'] as int),
            end: Duration(
              milliseconds:
                  w['end_ms'] as int? ??
                  (j + 1 < raw.length
                      ? raw[j + 1]['start_ms'] as int
                      : lineEnd),
            ),
            text: '${w['text']}',
          ),
      ]);
    }
    if (lines.isEmpty) return null;
    return Lyrics(
      lines,
      synced: true,
      words: words.any((w) => w.isNotEmpty) ? words : null,
      source: source,
    );
  }

  /// The best LRCLIB record for a song of this length, or null.
  static Lyrics? choose(List results, int seconds, {String? source}) {
    int off(Map m) => (((m['duration'] as num?) ?? 0) - seconds).abs().round();
    final near = results.cast<Map>().toList()
      ..sort((a, b) => off(a).compareTo(off(b)));
    // Timed text must belong to the very same recording.
    for (final m in near) {
      if (off(m) > 4) continue;
      final file = m['lyricsfile'] as String?;
      if (file != null && file.isNotEmpty) {
        final rich = parseLyricsFile(file, source: source);
        if (rich != null && rich.hasWords) return rich;
      }
      final s = m['syncedLyrics'] as String?;
      if (s != null && s.isNotEmpty) {
        final parsed = parseLrcWords(s);
        if (parsed.lines.any((l) => l.text.isNotEmpty)) {
          return Lyrics(
            parsed.lines,
            synced: true,
            words: parsed.words.any((w) => w.isNotEmpty) ? parsed.words : null,
            source: source,
          );
        }
      }
    }
    for (final m in near) {
      final p = m['plainLyrics'] as String?;
      if (p != null && p.trim().isNotEmpty && off(m) <= 20) {
        return plain(p, source: source);
      }
    }
    return null;
  }

  static Lyrics plain(String text, {String? source}) => Lyrics(
    [
      for (final l in const LineSplitter().convert(text.trim()))
        (at: Duration.zero, text: l.trim()),
    ],
    synced: false,
    source: source,
  );

  /// Text that may be LRC, or may just be words.
  static Lyrics? lrcOrPlain(String text, {String? source}) {
    final parsed = parseLrcWords(text);
    if (parsed.lines.any((l) => l.text.isNotEmpty)) {
      return Lyrics(
        parsed.lines,
        synced: true,
        words: parsed.words.any((w) => w.isNotEmpty) ? parsed.words : null,
        source: source,
      );
    }
    return text.trim().isEmpty ? null : plain(text, source: source);
  }

  // -------------------------------------------------------------- Providers

  static Uri _u(String host, String path, Map<String, String> q) =>
      Uri.https(host, path, q);

  static final _credits = RegExp(
    r'^\s*(作词|作曲|词|曲|编曲|制作|混音|监制|lyrics by|composed by|written by|'
    r'music by|arranged by|produced by|producer)\s*[:：]|[:：]\s*$|[：]',
    caseSensitive: false,
  );

  /// Without the credits some catalogues put before the words: «Song -
  /// Artist», «作词：…», «Composed by: …».
  static Lyrics? tidy(Lyrics? l, Track t) {
    if (l == null) return null;
    final c = clean(t);
    final name = c.title.toLowerCase(), who = c.artist.toLowerCase();
    bool credit(int i) {
      final text = l.lines[i].text.toLowerCase();
      if (_credits.hasMatch(text)) return true;
      return i < 3 &&
          name.isNotEmpty &&
          text.contains(name) &&
          (who.isEmpty || text.contains(who));
    }

    final keep = [
      for (var i = 0; i < l.lines.length; i++)
        if (!credit(i)) i,
    ];
    if (keep.length == l.lines.length) return l;
    if (keep.isEmpty) return null;
    return Lyrics(
      [for (final i in keep) l.lines[i]],
      synced: l.synced,
      words: l.words == null ? null : [for (final i in keep) l.wordsOf(i)],
      source: l.source,
    );
  }

  /// The text from one provider, or null when it has none.
  static Future<Lyrics?> ask(LyricsProvider p, Track t) async =>
      tidy(await _ask(p, t), t);

  static Future<Lyrics?> _ask(LyricsProvider p, Track t) async {
    final c = clean(t);
    final secs = t.seconds > 0 ? '${t.seconds}' : null;
    switch (p) {
      case LyricsProvider.yandex:
        final text = await yandex(t);
        return text == null ? null : lrcOrPlain(text, source: p.label);
      case LyricsProvider.better:
        final body = await get(
          _u('lyrics-api.boidu.dev', '/getLyrics', {
            's': c.title,
            'a': c.artist,
            'd': ?secs,
          }),
        );
        if (body == null) return null;
        final ttml = (jsonDecode(body) as Map)['ttml'] as String?;
        return ttml == null || ttml.isEmpty
            ? null
            : parseTtml(ttml, source: p.label);
      case LyricsProvider.plus:
        return _plus(c.title, c.artist, secs);
      case LyricsProvider.lrclib:
        return _lrclib(t, c);
      case LyricsProvider.unison:
        final body = await get(
          _u('unison.boidu.dev', '/lyrics', {
            'song': c.title,
            'artist': c.artist,
            'duration': ?secs,
          }),
        );
        if (body == null) return null;
        final data = (jsonDecode(body) as Map)['data'];
        if (data is! Map) return null;
        final text = '${data['lyrics'] ?? ''}';
        if (text.isEmpty) return null;
        return '${data['format']}' == 'ttml' || text.trimLeft().startsWith('<')
            ? parseTtml(text, source: p.label)
            : lrcOrPlain(text, source: p.label);
    }
  }

  static const _plusHosts = [
    'lyricsplus.binimum.org',
    'lyricsplus.atomix.one',
    'lyricsplus.prjktla.my.id',
    'lyricsplus.prjktla.workers.dev',
  ];
  static String? _plusGood;

  /// LyricsPlus lives on volunteer mirrors: ask the one that answered last
  /// time, then the rest together, and take the first real answer.
  static Future<Lyrics?> _plus(String title, String artist, String? secs) {
    final hosts = [?_plusGood, ..._plusHosts.where((h) => h != _plusGood)];
    final done = Completer<Lyrics?>();
    var left = hosts.length;
    for (final h in hosts) {
      get(
            _u(h, '/v2/lyrics/get', {
              'title': title,
              'artist': artist,
              'duration': ?secs,
            }),
          )
          .then((body) {
            if (body == null) return null;
            final data = jsonDecode(body);
            return data is Map
                ? parsePlus(data, source: LyricsProvider.plus.label)
                : null;
          })
          .then<void>((l) {
            if (l != null && !done.isCompleted) {
              _plusGood = h;
              done.complete(l);
            }
          }, onError: (Object _) {})
          .whenComplete(() {
            if (--left == 0 && !done.isCompleted) done.complete(null);
          });
    }
    return done.future;
  }

  static Future<Lyrics?> _lrclib(
    Track t,
    ({String title, String artist}) c,
  ) async {
    final source = LyricsProvider.lrclib.label;
    final query = {'track_name': c.title, 'artist_name': c.artist};
    Lyrics? fallback;
    for (final (path, params) in [
      ('/api/get', {...query, 'duration': t.seconds.toString()}),
      ('/api/search', query),
      ('/api/search', {'q': '${c.artist} ${c.title}'}),
    ]) {
      final body = await get(_u('lrclib.net', path, params));
      if (body == null) continue;
      final data = jsonDecode(body);
      final result = choose(
        data is List ? data : [data],
        t.seconds,
        source: source,
      );
      if (result != null && result.hasTimedText) return result;
      fallback ??= result;
    }
    return fallback;
  }

  // ----------------------------------------------------------------- Lookup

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

  /// Every provider is asked at once; the answers are then taken in order.
  /// Words timed one by one win outright, then lines in time, then text
  /// without times.
  static Future<Lyrics?> _lookup(Track t) async {
    final order = LyricsPrefs.instance.order;
    // Each answer is caught as it comes: one taken early must not leave
    // the others' failures unheard.
    final asked = {
      for (final p in order)
        p: ask(p, t)
            .timeout(const Duration(seconds: 12))
            .then<(Lyrics?, Object?)>(
              (l) => (l, null),
              onError: (Object e) => (null, e),
            ),
    };
    Lyrics? lines, words, plainText;
    Object? failure;
    var answered = false;
    for (final p in order) {
      try {
        final (l, error) = await asked[p]!;
        if (error != null) throw error;
        answered = true;
        if (l == null || l.lines.isEmpty) continue;
        if (l.hasWords) {
          words = l;
          break;
        }
        if (l.hasTimedText) {
          lines ??= l;
        } else {
          plainText ??= l;
        }
      } catch (e) {
        debugPrint('muse: lyrics from ${p.label}: $e');
        failure = e;
      }
    }
    final best = words ?? lines ?? plainText;
    if (best == null && !answered && failure != null) throw failure;
    return _cache[t.id] = best;
  }
}
