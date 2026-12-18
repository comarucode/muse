import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'data.dart';
import 'names.dart' show spelling;
import 'store.dart';
import 'streaming.dart';

/// The sound print Shazam's servers read: the strongest points of the
/// spectrum, a few hundred per second, in four frequency bands. Only the
/// print leaves the phone, never the recording. The layout is the one known
/// from open descriptions of Shazam's client; the code is Muse's own.
///
/// Feed it 16 kHz mono 16-bit samples as they come; [encode] gives the print
/// of everything heard so far.
class SoundPrint {
  static const rate = 16000;
  static const _bins = 1025;
  static const _frames = 256;

  final _ring = Float64List(2048);
  int _ringAt = 0;
  final _ffts = List.generate(_frames, (_) => Float64List(_bins));
  final _spread = List.generate(_frames, (_) => Float64List(_bins));
  int _fftAt = 0, _spreadAt = 0, _written = 0;
  final _re = Float64List(2048), _im = Float64List(2048);

  /// Samples heard; a part of a 128-sample step waits for the rest.
  int samples = 0;
  final _pending = <double>[];

  /// Peaks per band 0..3 (250–520, 520–1450, 1450–3500, 3500–5500 Hz):
  /// (frame, magnitude, frequency bin × 64).
  final peaks = List.generate(4, (_) => <(int, int, int)>[]);

  static final _hann = Float64List.fromList([
    for (var n = 1; n <= 2048; n++) .5 - .5 * math.cos(2 * math.pi * n / 2049),
  ]);
  static final _cos = Float64List.fromList([
    for (var i = 0; i < 1024; i++) math.cos(-2 * math.pi * i / 2048),
  ]);
  static final _sin = Float64List.fromList([
    for (var i = 0; i < 1024; i++) math.sin(-2 * math.pi * i / 2048),
  ]);
  static final _swap = () {
    final out = Int32List(2048);
    for (var i = 0; i < 2048; i++) {
      var r = 0;
      for (var b = 0; b < 11; b++) {
        if (i & (1 << b) != 0) r |= 1 << (10 - b);
      }
      out[i] = r;
    }
    return out;
  }();

  void feed(List<int> pcm) {
    samples += pcm.length;
    for (final s in pcm) {
      _pending.add(s.toDouble());
      if (_pending.length == 128) {
        _step(_pending);
        _pending.clear();
      }
    }
  }

  void _step(List<double> chunk) {
    for (final s in chunk) {
      _ring[_ringAt] = s;
      _ringAt = (_ringAt + 1) & 2047;
    }
    // Windowed, oldest sample first, in bit-reversed order for the FFT.
    for (var i = 0; i < 2048; i++) {
      final j = _swap[i];
      _re[j] = _ring[(_ringAt + i) & 2047] * _hann[i];
      _im[j] = 0;
    }
    for (var size = 2; size <= 2048; size <<= 1) {
      final half = size >> 1, step = 2048 ~/ size;
      for (var start = 0; start < 2048; start += size) {
        for (var k = 0; k < half; k++) {
          final c = _cos[k * step], s = _sin[k * step];
          final a = start + k, b = a + half;
          final tr = _re[b] * c - _im[b] * s;
          final ti = _re[b] * s + _im[b] * c;
          _re[b] = _re[a] - tr;
          _im[b] = _im[a] - ti;
          _re[a] += tr;
          _im[a] += ti;
        }
      }
    }
    final fft = _ffts[_fftAt];
    for (var i = 0; i < _bins; i++) {
      final p = (_re[i] * _re[i] + _im[i] * _im[i]) / (1 << 17);
      fft[i] = p < 1e-10 ? 1e-10 : p;
    }
    _fftAt = (_fftAt + 1) & 255;

    // Each frame's peaks spread a little in frequency, and back in time to
    // the frames 1, 3 and 6 before it.
    final spread = Float64List.fromList(fft);
    for (var p = 0; p < 1023; p++) {
      spread[p] = math.max(fft[p], math.max(fft[p + 1], fft[p + 2]));
    }
    final back = [
      for (final k in const [-1, -3, -6]) _spread[(_spreadAt + k) & 255],
    ];
    for (var p = 0; p < _bins; p++) {
      var m = spread[p];
      for (final f in back) {
        if (f[p] > m) m = f[p];
        f[p] = m;
      }
    }
    _spread[_spreadAt] = spread;
    _spreadAt = (_spreadAt + 1) & 255;
    _written++;
    if (_written >= 46) _findPeaks();
  }

  static const _near = [-10, -7, -3, 1, 2, 5, 8];
  static const _around = [
    -53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249, //
  ];

  void _findPeaks() {
    final now = _ffts[(_fftAt - 46) & 255];
    final spread = _spread[(_spreadAt - 49) & 255];
    double level(double v) => math.log(math.max(1 / 64, v)) * 1477.3 + 6144;
    for (var b = 10; b < 1015; b++) {
      final v = now[b];
      if (v < 1 / 64 || v < spread[b - 1]) continue;
      var most = 0.0;
      for (final o in _near) {
        if (spread[b + o] > most) most = spread[b + o];
      }
      if (v <= most) continue;
      for (final o in _around) {
        final f = _spread[(_spreadAt + o) & 255][b - 1];
        if (f > most) most = f;
      }
      if (v <= most) continue;
      final mag = level(v),
          before = level(now[b - 1]),
          after = level(now[b + 1]);
      final bend = mag * 2 - before - after;
      if (bend <= 0) continue;
      final bin = b * 64 + (after - before) * 32 / bend;
      final hz = bin * (rate / 2 / 1024 / 64);
      final band = hz < 250
          ? -1
          : hz < 520
          ? 0
          : hz < 1450
          ? 1
          : hz < 3500
          ? 2
          : hz <= 5500
          ? 3
          : -1;
      if (band < 0) continue;
      peaks[band].add((_written - 46, mag.toInt(), bin.toInt()));
    }
  }

  /// How many peaks have been found so far: a quiet room gives almost none.
  int get found => peaks.fold(0, (n, l) => n + l.length);

  Uint8List encode() {
    final body = BytesBuilder();
    for (var band = 0; band < 4; band++) {
      if (peaks[band].isEmpty) continue;
      final out = BytesBuilder();
      var last = 0;
      for (final (frame, mag, bin) in peaks[band]) {
        if (frame - last >= 255) {
          out.addByte(255);
          out.add(_u32(frame));
          last = frame;
        }
        out
          ..addByte(frame - last)
          ..add(_u16(mag))
          ..add(_u16(bin));
        last = frame;
      }
      final bytes = out.takeBytes();
      body
        ..add(_u32(0x60030040 + band))
        ..add(_u32(bytes.length))
        ..add(bytes)
        ..add(Uint8List((4 - bytes.length % 4) % 4));
    }
    final content = body.takeBytes();
    final all = BytesBuilder()
      ..add(_u32(0xcafe2580))
      ..add(_u32(0)) // checksum, below
      ..add(_u32(content.length + 8))
      ..add(_u32(0x94119c00))
      ..add(Uint8List(12))
      ..add(_u32(3 << 27)) // 16 kHz
      ..add(Uint8List(8))
      ..add(_u32((samples + rate * .24).toInt()))
      ..add(_u32((15 << 19) + 0x40000))
      ..add(_u32(0x40000000))
      ..add(_u32(content.length + 8))
      ..add(content);
    final out = all.takeBytes();
    ByteData.sublistView(out)
        .setUint32(4, crc32(out.sublist(8)), Endian.little);
    return out;
  }

  static Uint8List _u32(int v) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
  static Uint8List _u16(int v) =>
      Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);

  static final _crc = Uint32List.fromList([
    for (var n = 0; n < 256; n++)
      () {
        var c = n;
        for (var k = 0; k < 8; k++) {
          c = c & 1 != 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
        }
        return c;
      }(),
  ]);

  @visibleForTesting
  static int crc32(List<int> bytes) {
    var c = 0xffffffff;
    for (final b in bytes) {
      c = _crc[(c ^ b) & 255] ^ (c >>> 8);
    }
    return c ^ 0xffffffff;
  }
}

/// A song the phone heard.
@immutable
class Heard {
  const Heard({
    required this.key,
    required this.title,
    required this.artist,
    this.cover,
    this.album,
    this.year,
    this.genre,
    this.link,
    this.isrc,
    this.offset = 0,
    this.at,
  });

  final String key, title, artist;
  final String? cover, album, year, genre, link, isrc;

  /// Where in the song the listening started, in seconds.
  final double offset;
  final DateTime? at;

  /// The cover at a size fit for the whole width of a phone.
  String? get bigCover => cover?.replaceFirst(
    RegExp(r'/\d+x\d+(cc|bb)\.(jpg|png)$'),
    '/800x800cc.jpg',
  );

  String get details => [?album, ?year, ?genre].join(' · ');

  Heard copyWith({DateTime? at, double? offset}) => Heard(
    key: key,
    title: title,
    artist: artist,
    cover: cover,
    album: album,
    year: year,
    genre: genre,
    link: link,
    isrc: isrc,
    offset: offset ?? this.offset,
    at: at ?? this.at,
  );

  /// Reads Shazam's answer; null when nothing matched.
  static Heard? fromAnswer(Map answer) {
    final t = answer['track'];
    final matches = answer['matches'];
    if (t is! Map || matches is! List || matches.isEmpty) return null;
    String? meta(String name) {
      for (final s in (t['sections'] as List? ?? const []).whereType<Map>()) {
        for (final m in (s['metadata'] as List? ?? const []).whereType<Map>()) {
          if (m['title'] == name && '${m['text'] ?? ''}'.trim().isNotEmpty) {
            return '${m['text']}'.trim();
          }
        }
      }
      return null;
    }

    final images = t['images'] as Map? ?? const {};
    final title = '${t['title'] ?? ''}'.trim();
    if (title.isEmpty) return null;
    return Heard(
      key: '${t['key'] ?? title}',
      title: title,
      artist: '${t['subtitle'] ?? ''}'.trim(),
      cover: (images['coverarthq'] ?? images['coverart']) as String?,
      album: meta('Album'),
      year: meta('Released'),
      genre: (t['genres'] as Map?)?['primary'] as String?,
      link: t['url'] as String?,
      isrc: t['isrc'] as String?,
      offset: ((matches.first as Map)['offset'] as num?)?.toDouble() ?? 0,
      at: DateTime.now(),
    );
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'title': title,
    'artist': artist,
    'cover': ?cover,
    'album': ?album,
    'year': ?year,
    'genre': ?genre,
    'link': ?link,
    'isrc': ?isrc,
    'at': at?.millisecondsSinceEpoch,
  };

  static Heard? fromJson(Object? raw) {
    if (raw is! Map || raw['title'] is! String) return null;
    String? s(String k) => raw[k] is String ? raw[k] as String : null;
    return Heard(
      key: s('key') ?? raw['title'] as String,
      title: raw['title'] as String,
      artist: s('artist') ?? '',
      cover: s('cover'),
      album: s('album'),
      year: s('year'),
      genre: s('genre'),
      link: s('link'),
      isrc: s('isrc'),
      at: raw['at'] is int
          ? DateTime.fromMillisecondsSinceEpoch(raw['at'] as int)
          : null,
    );
  }
}

/// Asks who sings, and keeps the songs heard before.
class Recognizer extends ChangeNotifier {
  Recognizer._();
  static final instance = Recognizer._();

  /// Sends one request; replaced in tests.
  static Future<Map> Function(Uri url, Map body) post = _post;

  static Future<Map> _post(Uri url, Map body) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent =
          'Dalvik/2.1.0 (Linux; U; Android 14; Pixel 8 Build/AP2A.240805.005)';
    try {
      final req = await client.postUrl(url);
      req.headers
        ..contentType = ContentType.json
        ..set('Content-Language', 'en_US');
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('Shazam ответил ${res.statusCode}');
      }
      return jsonDecode(text) as Map;
    } finally {
      client.close(force: true);
    }
  }

  static String _uuid() {
    final r = math.Random.secure();
    final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
            '${h.substring(16, 20)}-${h.substring(20)}'
        .toUpperCase();
  }

  /// Who sings what [sound] heard; null when Shazam does not know.
  /// No location goes out: the fields Shazam wants get fixed values.
  static Future<Heard?> lookup(SoundPrint sound) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final url = Uri.https(
      'amp.shazam.com',
      '/discovery/v5/en/US/android/-/tag/${_uuid()}/${_uuid()}',
      {
        'sync': 'true',
        'webv3': 'true',
        'sampling': 'true',
        'connected': '',
        'shazamapiversion': 'v3',
        'sharehub': 'true',
        'video': 'v3',
      },
    );
    final answer = await post(url, {
      'geolocation': {'altitude': 300, 'latitude': 45, 'longitude': 2},
      'signature': {
        'samplems': sound.samples * 1000 ~/ SoundPrint.rate,
        'timestamp': now,
        'uri':
            'data:audio/vnd.shazam.sig;base64,${base64.encode(sound.encode())}',
      },
      'timestamp': now,
      'timezone': 'Europe/Moscow',
    });
    return Heard.fromAnswer(answer);
  }

  List<Heard> history = [];
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await Store.read('recognized');
    // Songs heard while the file was being read stay on top.
    final seen = {for (final h in history) h.key};
    history = [
      ...history,
      if (raw is List)
        for (final h in raw)
          if (Heard.fromJson(h) case final h? when seen.add(h.key)) h,
    ];
    notifyListeners();
  }

  /// Puts [h] on top of the songs heard; the same song heard again moves up.
  void remember(Heard h) {
    history = [h, ...history.where((o) => o.key != h.key)].take(100).toList();
    notifyListeners();
    Store.write('recognized', [for (final h in history) h.toJson()]);
  }

  void forget(Heard h) {
    history = history.where((o) => o.key != h.key).toList();
    notifyListeners();
    Store.write('recognized', [for (final h in history) h.toJson()]);
  }

  /// The same song in Muse's sources, by name and artist: Shazam gives no
  /// length, so a version is trusted by its name only, and remixes, covers
  /// and live takes are left out unless the heard song is one.
  static Future<Track?> playable(Heard h) async {
    final found = await Streaming.search(
      '${h.artist.split(RegExp(r',| & | feat\. ')).first} ${h.title}',
    );
    return pick(h, found);
  }

  @visibleForTesting
  static Track? pick(Heard h, List<Track> found) {
    String plain(String s) =>
        spelling(s.toLowerCase().split(RegExp(r'[(\[]| - ')).first);
    final title = plain(h.title);
    final artist = spelling(
      h.artist.split(RegExp(r',| & | и | feat\. | ft\. ')).first,
    );
    if (title.isEmpty) return null;
    const changed = [
      'remix',
      'cover',
      'live',
      'karaoke',
      'instrumental',
      'sped up',
      'slowed',
      'nightcore',
      'кавер',
      'ремикс',
      'минус',
    ];
    final asked = '${h.title} ${h.artist}'.toLowerCase();
    Track? best;
    var bestScore = 0;
    for (final c in found) {
      if (c.locked || !c.live) continue;
      final name = c.title.toLowerCase();
      if (!' ${spelling(c.title)} '.contains(' $title ')) continue;
      if (changed.any((w) => name.contains(w) && !asked.contains(w))) continue;
      final credit = ' ${spelling(c.artist)} ${spelling(c.title)} ';
      var score = 1;
      if (spelling(c.artist).contains(artist)) {
        score += 4;
      } else if (credit.contains(' $artist ')) {
        score += 2;
      } else if (artist.isNotEmpty) {
        continue;
      }
      if (plain(c.title) == title) score += 2;
      if (score > bestScore) {
        best = c;
        bestScore = score;
      }
    }
    return best;
  }
}
