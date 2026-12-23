import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'accounts.dart';
import 'names.dart';
import 'cover.dart';
import 'data.dart';
import 'store.dart';
import 'youtube_direct.dart';
part 'directory.dart';
part 'archive_audio.dart';

typedef AudioInfo = ({String? provider, String? format});
typedef ResolvedAudio = ({String url, bool hls, AudioInfo info});

AudioInfo audioInfo(Track t) {
  final e = t.endpoint ?? '';
  if (ArchiveAudio.owns(t))
    return (
      provider: 'Internet Archive',
      format: t.format ?? ArchiveAudio.formats[e] ?? 'FLAC',
    );
  final cloud = e.startsWith(Streaming._sc);
  return (
    provider:
        t.provider ??
        (e.startsWith('yt:')
            ? 'YouTube'
            : e.startsWith('ya:')
            ? 'Яндекс Музыка'
            : e.startsWith('vk:')
            ? 'ВК'
            : cloud
            ? 'SoundCloud'
            : null),
    format: t.format ?? (cloud ? audioCodec(e) : null),
  );
}

String? audioCodec(String description) {
  final text = description.toLowerCase();
  if (text.contains('opus')) return 'Opus';
  if (text.contains('mp4a') || text.contains('aac')) return 'AAC';
  if (text.contains('mp3') || text.contains('audio/mpeg')) return 'MP3';
  return null;
}

String? youtubeFormat(String url) {
  final params = Uri.tryParse(url)?.queryParameters;
  return switch (params?['itag']) {
    '139' || '140' || '141' => 'AAC',
    '249' || '250' || '251' || '774' => 'Opus',
    _ => audioCodec(params?['mime'] ?? ''),
  };
}

// Signed media URLs often include length and duration. This is the average
// container bitrate, not a measured instantaneous audio bitrate.
String? youtubeDetails(String url) {
  final codec = youtubeFormat(url);
  if (codec == null) return null;
  final params = Uri.tryParse(url)?.queryParameters;
  final bytes = int.tryParse(params?['clen'] ?? '');
  final seconds = double.tryParse(params?['dur'] ?? '');
  if (bytes == null || seconds == null || seconds <= 0 || !seconds.isFinite)
    return codec;
  final rate = bytes * 8.0 / seconds / 1000;
  return rate >= 8 && rate <= 1536 ? '$codec · ≈${rate.round()} кбит/с' : codec;
}

/// Where the search box looks.
enum Source {
  all('Везде'),
  youtube('YouTube'),
  soundcloud('SoundCloud'),
  yandex('Яндекс'),
  vk('ВК'),
  spotify('Spotify'),
  flac('FLAC');

  const Source(this.label);
  final String label;

  static final changes = ValueNotifier<int>(0);
  static final _off = <Source>{};
  bool get enabled => !_off.contains(this);
  static Iterable<Source> get audio => [
    if (Streaming.youtubeEnabled) youtube,
    soundcloud,
    if (Accounts.instance.connected(Service.yandex) && Streaming.youtubeEnabled)
      yandex,
    if (Accounts.instance.connected(Service.vk) && Streaming.youtubeEnabled) vk,
  ];
  bool get locked =>
      enabled &&
      audio.contains(this) &&
      audio.where((s) => s.enabled).length == 1;
  static void reconcile() {
    if (!audio.any((s) => s.enabled)) _off.remove(soundcloud);
    Streaming._ahead.clear();
    changes.value++;
  }

  static Future<void> load() async {
    final saved = await Store.read('disabled_sources');
    if (saved is List)
      _off.addAll(values.where((s) => s != all && saved.contains(s.name)));
    Accounts.instance.addListener(reconcile);
    reconcile();
  }

  void toggle() {
    if (locked || this == all) return;
    if (!_off.remove(this)) _off.add(this);
    reconcile();
    Store.write('disabled_sources', [for (final s in _off) s.name]);
  }

  /// Yandex Music is a source once the user signs in (personal build only).
  static bool get yandexOn =>
      yandex.enabled &&
      Streaming.youtubeEnabled &&
      Accounts.instance.connected(Service.yandex);

  /// VK plays its own audio once the user signs in (personal build only).
  static bool get vkOn =>
      vk.enabled &&
      Streaming.youtubeEnabled &&
      Accounts.instance.connected(Service.vk);

  /// Spotify lends its catalogue; the songs play from the other sources.
  static bool get spotifyOn =>
      spotify.enabled &&
      Streaming.youtubeEnabled &&
      Accounts.instance.connected(Service.spotify);

  static List<Source> get available => [
    all,
    if (yandexOn) yandex,
    if (vkOn) vk,
    if (spotifyOn) spotify,
    if (Streaming.youtubeEnabled && youtube.enabled) youtube,
    if (soundcloud.enabled) soundcloud,
  ];

  /// The sources that also have artists and albums to browse.
  static List<Source> get catalogues => [
    for (final s in available)
      if (s == youtube || s == soundcloud) s,
  ];
}

/// Free catalogue over the network: SoundCloud's public web API.
/// Ported from the Agent app's `MusicStreamApi`.
///
/// SoundCloud has no official free streaming API for apps: this reads the
/// client id that its own web page uses. It is fine for a prototype, but it
/// must be replaced by a licensed source (or your own server) before this
/// is sold.
class Streaming {
  static final _recentFormats = <String, (DateTime, Map)>{};
  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36';
  static const _sc = 'https://api-v2.soundcloud.com';

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..userAgent = _ua;

  /// A GET that tries once more when the connection drops or stalls: mobile
  /// networks do that often.
  static Future<String> _get(String url, {Duration? timeout}) async {
    try {
      return await _getOnce(url, timeout: timeout);
    } on SocketException {
      return _getOnce(url, timeout: timeout);
    } on TimeoutException {
      return _getOnce(url, timeout: timeout);
    }
  }

  static Future<String> _getOnce(String url, {Duration? timeout}) async {
    final req = await _client.getUrl(Uri.parse(url));
    req.headers.set('Accept', 'application/json, */*');
    final res = await req.close().timeout(
      timeout ?? const Duration(seconds: 12),
    );
    if (res.statusCode < 200 || res.statusCode > 299) {
      await res.drain<void>();
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    }
    return res
        .transform(utf8.decoder)
        .timeout(timeout ?? const Duration(seconds: 12))
        .join();
  }

  // ------------------------------------------------------------ SoundCloud

  static String? _clientId;
  static final _idPatterns = [
    RegExp(r'''["']clientId["']\s*:\s*["']([A-Za-z0-9_-]{20,})["']'''),
    RegExp(r'client_id%3D([A-Za-z0-9_-]{20,})'),
    RegExp(r'client_id=([A-Za-z0-9_-]{20,})'),
  ];

  static Future<String>? _findingId;
  static Future<String> _id({bool refresh = false}) {
    if (_findingId != null) return _findingId!;
    if (!refresh && _clientId != null) return Future.value(_clientId);
    return _findingId = _findId(refresh: refresh).whenComplete(() {
      _findingId = null;
    });
  }

  static Future<String> _findId({required bool refresh}) async {
    if (!refresh && _clientId != null) return _clientId!;
    // Remembered between launches: finding it means loading a whole page.
    if (!refresh) {
      final saved = await Store.read('soundcloud');
      if (saved is String && saved.isNotEmpty) return _clientId = saved;
    }
    for (final page in [
      'https://m.soundcloud.com/',
      'https://soundcloud.com/',
    ]) {
      try {
        final html = await _get(page, timeout: const Duration(seconds: 8));
        for (final p in _idPatterns) {
          final m = p.firstMatch(html);
          if (m != null) {
            Store.write('soundcloud', m.group(1)!);
            return _clientId = m.group(1)!;
          }
        }
      } catch (_) {}
    }
    throw const HttpException('SoundCloud client id not found');
  }

  static Future<Map<String, dynamic>> _scJson(
    String Function(String id) url,
  ) async {
    try {
      return jsonDecode(await _get(url(await _id()))) as Map<String, dynamic>;
    } on HttpException catch (e) {
      if (e.message.contains('401') || e.message.contains('403')) {
        return jsonDecode(await _get(url(await _id(refresh: true))))
            as Map<String, dynamic>;
      }
      rethrow;
    }
  }

  static Future<List<Track>> soundcloudTrending() async {
    if (!Source.soundcloud.enabled) return const [];
    final json = await _scJson(
      (id) =>
          '$_sc/charts?kind=trending&genre=soundcloud%3Agenres%3Aall-music'
          '&limit=40&client_id=$id',
    );
    return [
      for (final item in (json['collection'] as List? ?? []))
        ?_soundcloudTrack((item as Map)['track'] as Map?),
    ];
  }

  static Future<List<Track>> soundcloudSearch(String query) async {
    if (!Source.soundcloud.enabled) return const [];
    final q = Uri.encodeQueryComponent(query);
    final json = await _scJson(
      (id) => '$_sc/search/tracks?q=$q&limit=30&offset=0&client_id=$id',
    );
    return [
      for (final item in (json['collection'] as List? ?? []))
        ?_soundcloudTrack(item as Map?, keepLocked: true),
    ];
  }

  static Track? _soundcloudTrack(
    Map? o, {
    bool keepLocked = false,
    int? quality,
  }) {
    if (o == null) return null;
    final id = '${o['id'] ?? ''}';
    final title = '${o['title'] ?? ''}'.trim();
    final ms = (o['duration'] as num?)?.toInt() ?? 0;
    if (id.isEmpty || title.isEmpty || ms < 5000) return null;

    // Compare usable renditions, preserving explicit download profiles.
    String? best, codec;
    var bestScore = -1;
    var hls = false;
    final list = ((o['media'] as Map?)?['transcodings'] as List?) ?? [];
    if (list.isNotEmpty && quality == null) {
      _recentFormats.remove(id);
      if (_recentFormats.length >= 180)
        _recentFormats.remove(_recentFormats.keys.first);
      _recentFormats[id] = (
        DateTime.now(),
        {
          for (final k in [
            'id',
            'title',
            'duration',
            'full_duration',
            'policy',
            'media',
            'track_authorization',
          ])
            k: o[k],
        },
      );
    }
    for (final t in list) {
      final m = t as Map;
      final url = '${m['url'] ?? ''}';
      if (!url.startsWith('https://')) continue;
      final fmt = (m['format'] as Map?) ?? {};
      final protocol = '${fmt['protocol'] ?? ''}'.toLowerCase();
      final mime = '${fmt['mime_type'] ?? ''}'.toLowerCase();
      final preset = '${m['preset'] ?? ''}'.toLowerCase();
      if ((protocol != 'progressive' && protocol != 'hls') ||
          preset.contains('abr') ||
          m['snipped'] == true)
        continue;
      final kind = audioCodec('$preset $mime');
      // Ogg/Opus segments are not supported by the Android HLS extractor.
      if (kind == 'Opus' && protocol == 'hls') continue;
      final declared = int.tryParse(
        RegExp(r'(?:^|[_-])(\d{2,3})k(?:$|[_-])').firstMatch(preset)?[1] ?? '',
      );
      final rate = declared ?? (kind == 'MP3' ? 128 : 0);
      final rank = rate == 0
          ? 0
          : switch (quality) {
              0 => 1000 - rate,
              1 => 1000 - (rate - 128).abs(),
              _ => rate,
            };
      final tie = switch (kind) {
        'Opus' => 6,
        'AAC' => 4,
        'MP3' => 2,
        _ => 0,
      };
      final score = rank * 10 + tie + (protocol == 'progressive' ? 1 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = url;
        codec = declared != null && kind != null
            ? '$kind · $declared кбит/с'
            : kind;
        hls = protocol == 'hls';
      }
    }
    // Some labels let SoundCloud serve only a 30-second cut of a song.
    final full = (o['full_duration'] as num?)?.toInt() ?? ms;
    final snippet = o['policy'] == 'SNIP' || full - ms > 5000;
    if (snippet) best = null;

    final user = o['user'] as Map?;
    if (best == null) {
      // Only DRM streams exist. Show the track as unavailable in search so it
      // does not look like it is missing, but never in the charts.
      final protected =
          o['policy'] == 'BLOCK' ||
          snippet ||
          list.any(
            (t) => '${((t as Map)['format'] as Map?)?['protocol']}'.contains(
              'encrypted',
            ),
          );
      if (!keepLocked || !protected) return null;
      final raw = '${o['artwork_url'] ?? ''}'.isNotEmpty
          ? '${o['artwork_url']}'
          : '${user?['avatar_url'] ?? ''}';
      final art = raw.replaceFirst('-large.', '-t500x500.');
      final t = make(
        'sc$id',
        title,
        '${user?['username'] ?? 'SoundCloud'}'.trim(),
        '${o['genre'] ?? ''}'.trim(),
        (snippet ? full : ms) ~/ 1000,
        art.startsWith('http') ? art : null,
        '',
        null,
        false,
      );
      return Track(
        t.id,
        t.title,
        t.artist,
        t.genre,
        t.seconds,
        t.cover,
        art: t.art,
        locked: true,
      );
    }

    var art =
        ('${o['artwork_url'] ?? ''}'.isNotEmpty && o['artwork_url'] != null
                ? '${o['artwork_url']}'
                : '${user?['avatar_url'] ?? ''}')
            .replaceFirst('-large.', '-t500x500.');
    return make(
      'sc$id',
      title,
      '${user?['username'] ?? 'SoundCloud'}'.trim(),
      '${o['genre'] ?? ''}'.trim(),
      ms ~/ 1000,
      art.startsWith('http') ? art : null,
      best,
      '${o['track_authorization'] ?? ''}'.isEmpty
          ? null
          : '${o['track_authorization']}',
      hls,
      codec,
      null,
      null,
      ifCloud(user),
    );
  }

  static Map<String, String> ifCloud(Map? user) =>
      user?['id'] == null ? {} : {'${user?['username']}': 'sc:${user?['id']}'};
  // ------------------------------------------------------------ YouTube Music

  /// See [search]: YouTube Music is searchable, but its audio is not
  /// streamable here without a PoToken, so it stays off.
  ///
  /// EXPERIMENTAL, for personal use: build with `--dart-define=MUSE_YT=true`.
  /// It mints PoTokens by running Google's BotGuard in a WebView
  /// (android/.../PoToken.kt), which YouTube's terms forbid. Never on in
  /// anything that is sold.
  static const youtubeEnabled = bool.fromEnvironment('MUSE_YT');

  static const _ytChannel = MethodChannel('muse/youtube');

  static const _yt = 'https://music.youtube.com/youtubei/v1';
  static Future<Map<String, dynamic>> _post(
    String url,
    Map<String, dynamic> body, {
    required String ua,
    Map<String, String> headers = const {},
  }) async {
    final req = await _client.postUrl(Uri.parse(url));
    req.headers
      ..set('Content-Type', 'application/json')
      ..set('User-Agent', ua)
      ..set('Origin', 'https://music.youtube.com');
    headers.forEach(req.headers.set);
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 15));
    final text = await res
        .transform(utf8.decoder)
        .timeout(const Duration(seconds: 12))
        .join();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  /// Songs from YouTube Music: the official releases, in studio quality.
  static Future<List<Track>> youtubeSearch(String query) async {
    if (!Source.youtube.enabled) return const [];
    final json = await _post('$_yt/search?prettyPrint=false', {
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20250310.01.00',
          'hl': 'ru',
          'gl': 'RU',
        },
      },
      'query': query,
      // The "Songs" filter.
      'params': 'EgWKAQIIAWoKEAkQBRAKEAMQBA==',
    }, ua: _ua);
    final rows = <Map>[];
    void walk(Object? o) {
      if (o is Map) {
        final r = o['musicResponsiveListItemRenderer'];
        if (r is Map) rows.add(r);
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(json);
    final out = <Track>[];
    for (final r in rows) {
      final id = '${(r['playlistItemData'] as Map?)?['videoId'] ?? ''}';
      if (id.isEmpty) continue;
      final cols = (r['flexColumns'] as List?) ?? const [];
      String text(int i) {
        if (i >= cols.length) return '';
        final runs =
            ((cols[i] as Map)['musicResponsiveListItemFlexColumnRenderer']
                    as Map?)?['text']?['runs']
                as List? ??
            const [];
        return runs.map((e) => '${(e as Map)['text']}').join();
      }

      final title = text(0).trim();
      final parts = text(1).split(' • ');
      final dur = RegExp(r'^(?:(\d+):)?(\d+):(\d{2})$')
          .firstMatch(parts.last.trim());
      if (title.isEmpty || dur == null) continue;
      final seconds =
          (int.tryParse(dur.group(1) ?? '0') ?? 0) * 3600 +
          int.parse(dur.group(2)!) * 60 +
          int.parse(dur.group(3)!);
      final thumbs =
          ((r['thumbnail'] as Map?)?['musicThumbnailRenderer']?['thumbnail']
                  as Map?)?['thumbnails']
              as List? ??
          const [];
      var art = thumbs.isEmpty ? null : '${(thumbs.last as Map)['url']}';
      art = art?.replaceAll(RegExp(r'=w\d+-h\d+.*$'), '=w544-h544-l90-rj');
      final links = MusicEntry.links(r['flexColumns']);
      out.add(
        make(
          'yt$id',
          title,
          links.people.isEmpty
              ? parts.first.trim()
              : links.people.keys.join(', '),
          '',
          seconds,
          art,
          'yt:$id',
          null,
          false,
          null,
          links.album,
          links.name,
          links.people,
        ),
      );
    }
    return out;
  }

  /// Audio URL for a YouTube video, from NewPipeExtractor on the Android side
  /// (signature and `n` solved, PoToken attached).
  /// The one-request way works until YouTube starts refusing it.
  static bool _quick = true;

  /// Set once an address from the quick way has proved good.
  static bool _trusted = false;

  static Future<String> _youtubeUrl(String videoId) async {
    if (Platform.isIOS) {
      // No NewPipe on the iPhone: the visionOS client straight from Dart,
      // with one more go when YouTube answers oddly.
      try {
        return await YouTubeDirect.audio(videoId)
            .timeout(const Duration(seconds: 6));
      } catch (e) {
        debugPrint('muse: youtube on iOS: $e');
        return YouTubeDirect.audio(videoId);
      }
    }
    if (_quick) {
      try {
        final url = await _ytChannel
            .invokeMethod<String>('quick', videoId)
            .timeout(const Duration(seconds: 4));
        if (url != null && url.isNotEmpty) {
          if (!_trusted) {
            await _probe(url).timeout(const Duration(seconds: 3));
            _trusted = true;
          } else {
            // Checked behind the listener's back: no need to wait for it.
            _probe(url).then<void>(
              (_) {},
              onError: (Object e) {
                if (e is HttpException &&
                    (e.message.contains('403') || e.message.contains('410')))
                  _quick = _trusted = false;
              },
            );
          }
          return url;
        }
      } on HttpException catch (e) {
        debugPrint('muse: quick youtube address is cut off: $e');
        if (e.message.contains("403") || e.message.contains("410"))
          _quick = false;
      } catch (e) {
        debugPrint('muse: quick youtube failed: $e');
      }
    }
    final url = await _ytChannel.invokeMethod<String>('stream', videoId);
    if (url == null || url.isEmpty) throw const HttpException('no stream url');
    await _probe(url).timeout(const Duration(seconds: 3));
    return url;
  }

  /// Fetches a few bytes from deep inside the file, so that a URL YouTube
  /// will cut off is noticed here and not after a minute of playback.
  static Future<void> _probe(String url) async {
    final req = await _client.getUrl(Uri.parse(url));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Range', 'bytes=1500000-1500999');
    final res = await req.close().timeout(const Duration(seconds: 10));
    // Some hosts ignore Range and send the entire file.
    await res.take(1).timeout(const Duration(seconds: 5)).drain<void>();
    debugPrint('muse: probe deep range -> HTTP ${res.statusCode}');
    // 416: the file is shorter than that, which is fine.
    if (res.statusCode != 200 &&
        res.statusCode != 206 &&
        res.statusCode != 416) {
      throw HttpException('YouTube refused the stream (${res.statusCode})');
    }
  }

  static Stream<List<Track>> searching(
    String query, [
    Source source = Source.all,
  ]) async* {
    if (!source.enabled) return;
    if (source == Source.flac) {
      yield await ArchiveAudio.search(query)
          .timeout(const Duration(seconds: 18));
      return;
    }
    if (!Source.available.contains(source))
      throw StateError('Source unavailable');
    switch (source) {
      case Source.youtube:
        yield await youtubeSearch(query);
        return;
      case Source.soundcloud:
        yield await soundcloudSearch(query);
        return;
      case Source.yandex:
        yield await Accounts.instance.yandexSearch(query);
        return;
      case Source.vk:
        yield await Accounts.instance.vkSearch(query);
        return;
      case Source.spotify:
        yield await Accounts.instance.spotifySearch(query);
        return;
      case Source.flac:
      case Source.all:
        break;
    }

    final asks = [
      if (Source.yandexOn) () => Accounts.instance.yandexSearch(query),
      if (Source.vkOn) () => Accounts.instance.vkSearch(query),
      // Without a proof-of-origin token YouTube serves only the first minute
      // of a track, so it is searched only in the personal build.
      if (youtubeEnabled && Source.youtube.enabled) () => youtubeSearch(query),
      if (Source.soundcloud.enabled) () => soundcloudSearch(query),
    ];
    final found = List<List<Track>>.filled(asks.length, const []);
    final answers = StreamController<void>();
    var waiting = asks.length;
    var failed = 0;
    for (final (i, ask) in asks.indexed) {
      ask()
          .then(
            (tracks) {
              found[i] = tracks;
            },
            onError: (Object e) {
              failed++;
              debugPrint('muse: search source failed: $e');
            },
          )
          .whenComplete(() {
            answers.add(null);
            if (--waiting == 0) answers.close();
          });
    }
    var shown = <Track>[];
    await for (final _ in answers.stream) {
      shown = mix(found, keep: shown);
      if (shown.isNotEmpty) yield shown;
    }
    if (shown.isEmpty) {
      if (failed == asks.length)
        throw const HttpException('No music source available');
      yield const [];
    }
  }

  /// The last, complete answer of [searching].
  static Future<List<Track>> search(
    String query, [
    Source source = Source.all,
  ]) => searching(query, source).last;

  /// Takes turns between the sources, so each is visible near the top. What is
  /// already on screen ([keep]) stays where it is. A protected SoundCloud copy
  /// is pointless when another source has the song.
  static List<Track> mix(
    List<List<Track>> found, {
    List<Track> keep = const [],
  }) {
    final playable = found.expand((l) => l).any((t) => !t.locked);
    final out = [
      for (final t in keep)
        if (!(t.locked && playable)) t,
    ];
    final seen = {for (final t in out) t.id};
    for (var i = 0; found.any((l) => i < l.length); i++) {
      for (final l in found) {
        if (i < l.length && !(l[i].locked && playable) && seen.add(l[i].id)) {
          out.add(l[i]);
        }
      }
    }
    return out;
  }

  /// A web page for the song, to send to someone. Null if there is none.
  static Future<String?> linkFor(Track t) async {
    final e = t.endpoint ?? '';
    if (ArchiveAudio.owns(t)) return e;
    if (e.startsWith('yt:')) {
      return 'https://music.youtube.com/watch?v=${e.substring(3)}';
    }
    final id = RegExp(r'soundcloud:tracks:(\d+)').firstMatch(e)?.group(1);
    if (id == null) return null;
    try {
      final json = await _scJson((c) => '$_sc/tracks/$id?client_id=$c');
      return json['permalink_url'] as String?;
    } catch (error) {
      debugPrint('muse: no link: $error');
      return null;
    }
  }

  /// Songs that go well with [seed]: YouTube Music's radio or SoundCloud's
  /// related tracks. Other sources are first found on one of the two.
  static Future<List<Track>> related(Track seed) async {
    final e = seed.endpoint ?? '';
    if (youtubeEnabled && Source.youtube.enabled && e.startsWith('yt:')) {
      return youtubeRadio(e.substring(3));
    }
    var id = !Source.soundcloud.enabled
        ? null
        : RegExp(r'soundcloud:tracks:(\d+)').firstMatch(e)?.group(1);
    if (id == null) {
      final query = '${seed.artist.split(',').first} ${seed.title}';
      if (youtubeEnabled && Source.youtube.enabled) {
        final same = await youtubeSearch(query);
        if (same.isEmpty) return const [];
        return youtubeRadio(same.first.endpoint!.substring(3));
      }
      for (final t in await soundcloudSearch(query)) {
        id = RegExp(r'soundcloud:tracks:(\d+)')
            .firstMatch(t.endpoint ?? '')
            ?.group(1);
        if (id != null) break;
      }
      if (id == null) return const [];
    }
    final json = await _scJson(
      (c) => '$_sc/tracks/$id/related?limit=20&client_id=$c',
    );
    return [
      for (final item in (json['collection'] as List? ?? []))
        ?_soundcloudTrack(item as Map?),
    ];
  }

  /// The endless mix YouTube Music builds from one song.
  static Future<List<Track>> youtubeRadio(String videoId) async {
    final json = await _post('$_yt/next?prettyPrint=false', {
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.20250310.01.00',
          'hl': 'ru',
          'gl': 'RU',
        },
      },
      'videoId': videoId,
      'playlistId': 'RDAMVM$videoId',
      'isAudioOnly': true,
    }, ua: _ua);
    final rows = <Map>[];
    void walk(Object? o) {
      if (o is Map) {
        final r = o['playlistPanelVideoRenderer'];
        if (r is Map) rows.add(r);
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(json);
    String text(Object? o) => ((o as Map?)?['runs'] as List? ?? const [])
        .map((e) => '${(e as Map)['text']}')
        .join();
    final out = <Track>[];
    for (final r in rows) {
      final id = '${r['videoId'] ?? ''}';
      final title = text(r['title']).trim();
      final time = text(r['lengthText']).split(':').map(int.tryParse).toList();
      if (id.isEmpty || id == videoId || title.isEmpty || time.contains(null)) {
        continue;
      }
      final seconds = time.fold(0, (a, b) => a * 60 + b!);
      // Skip hour-long compilations.
      if (seconds > 900) continue;
      final thumbs = (r['thumbnail'] as Map?)?['thumbnails'] as List?;
      final art = thumbs == null || thumbs.isEmpty
          ? null
          : '${(thumbs.last as Map)['url']}'.replaceAll(
              RegExp(r'=w\d+-h\d+.*$'),
              '=w544-h544-l90-rj',
            );
      final links = MusicEntry.links(r['longBylineText']);
      out.add(
        make(
          'yt$id',
          title,
          links.people.isNotEmpty
              ? links.people.keys.join(', ')
              : text(r['longBylineText']).split(' • ').first.trim(),
          '',
          seconds,
          art,
          'yt:$id',
          null,
          false,
          null,
          links.album,
          links.name,
          links.people,
        ),
      );
    }
    return out;
  }

  /// Request headers the audio engine must send for this track.
  static Map<String, String> headersFor(Track t) => {
    'User-Agent': _ua,
    'Accept-Encoding': 'identity',
  };

  // ------------------------------------------------------------- Playback

  // A lookup in progress can be shared by search, the queue and a tap.
  // Limit retention of short-lived signed URLs, including a fallback source.
  static final _ahead =
      <String, ({DateTime at, Future<ResolvedAudio> source})>{};
  static void invalidate(Track t) => _ahead.remove(t.endpoint);
  static void prefetch(Track t) {
    if (!t.live || t.locked) return;
    final address = _ahead[t.endpoint];
    if (address != null &&
        DateTime.now().difference(address.at) >= const Duration(seconds: 65)) {
      invalidate(t);
    }
    resolve(t).then<void>((_) {}, onError: (Object _) {});
  }

  static Future<ResolvedAudio> resolve(Track t) {
    final key = t.endpoint!;
    final now = DateTime.now();
    _ahead.removeWhere(
      (_, e) => now.difference(e.at) >= const Duration(seconds: 100),
    );
    final cached = _ahead[key];
    if (cached != null) return cached.source;
    if (_ahead.length >= 24) _ahead.remove(_ahead.keys.first);
    final source = _rememberedFirst(t).timeout(const Duration(seconds: 25));
    _ahead[key] = (at: now, source: source);
    source.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_ahead[key]?.source, source)) _ahead.remove(key);
      },
    );
    return source;
  }

  // ------------------------------------------------- Remembered stand-ins

  /// The recording that played in place of a track whose own service would
  /// not, by the track's endpoint. Kept on disk: the next time that track
  /// starts from the one that worked, without trying its own service first.
  static final _worked = <String, Track>{};
  static Future<void>? _workedLoad;

  /// The stand-in chosen for an endpoint by the last lookup, until playback
  /// shows whether it works.
  static final _picked = <String, Track>{};

  static Future<void> _loadWorked() => _workedLoad ??= () async {
    try {
      final saved = await Store.read('standins');
      if (saved is Map) {
        for (final e in saved.entries) {
          try {
            _worked['${e.key}'] = Track.fromJson(
              Map<String, dynamic>.from(e.value as Map),
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
  }();

  static void _saveWorked() {
    // The newest few hundred are plenty.
    while (_worked.length > 400) {
      _worked.remove(_worked.keys.first);
    }
    Store.write('standins', {
      for (final e in _worked.entries) e.key: e.value.toJson(),
    });
  }

  static Future<ResolvedAudio> _rememberedFirst(Track t) async {
    final e = t.endpoint!;
    await _loadWorked();
    final known = _worked[e];
    if (known != null) {
      try {
        final found = await _resolve(known, null, false);
        _picked[e] = known;
        return found;
      } catch (err) {
        // It no longer plays either: forget it and look again.
        debugPrint('muse: remembered stand-in failed: $err');
        _worked.remove(e);
        _saveWorked();
      }
    }
    _picked.remove(e);
    return _resolve(t);
  }

  /// Whether [t] is starting from the stand-in remembered for it.
  static bool fromMemory(Track t) {
    final e = t.endpoint;
    final p = e == null ? null : _picked[e];
    return p != null && _worked[e]?.endpoint == p.endpoint;
  }

  /// Playback of [t] got going: if it came from a stand-in, use that one from
  /// now on. Nothing is written when its own service played it.
  static void playedWell(Track t) {
    final e = t.endpoint;
    if (e == null) return;
    final p = _picked[e];
    if (p == null) return;
    if (_worked[e]?.endpoint == p.endpoint) return;
    _worked
      ..remove(e)
      ..[e] = p;
    _saveWorked();
  }

  /// The source chosen for [t] failed for good: do not start from it again.
  static void playedBadly(Track t) {
    final e = t.endpoint;
    if (e == null) return;
    final p = _picked.remove(e);
    if (p != null && _worked[e]?.endpoint == p.endpoint) {
      _worked.remove(e);
      _saveWorked();
    }
  }

  /// A re-upload names the channel as the artist and puts «Artist - Title»
  /// in the title: the song as it would be credited, for matching.
  @visibleForTesting
  static Track asCredited(Track t) {
    final bare = t.title.replaceAll(RegExp(r'[(\[][^)\]]*[)\]]'), ' ');
    final dash = bare.indexOf(' - ');
    if (dash <= 0) return t;
    final left = bare.substring(0, dash).trim();
    var right = bare.substring(dash + 3).trim();
    final lead = spelling(t.artist.split(',').first);
    if (left.isEmpty ||
        right.isEmpty ||
        (lead.isNotEmpty && spelling(left).contains(lead)) ||
        _changed(right, '')) {
      return t;
    }
    right = right.split(' // ').first.split(' | ').first.trim();
    return Track(
      t.id,
      right,
      left,
      t.genre,
      t.seconds,
      t.cover,
      art: t.art,
      endpoint: t.endpoint,
      format: t.format,
      provider: t.provider,
    );
  }

  /// What to search other services with: the artist and the bare title,
  /// without «(Official Video)» and the like.
  static String _query(Track t) {
    final artist = t.artist
        .split(RegExp(r',| & | feat\.? ', caseSensitive: false))
        .first
        .trim();
    var title = t.title.replaceAll(RegExp(r'[(\[][^)\]]*[)\]]'), ' ');
    // «Artist - Title» uploads.
    final dash = title.indexOf(' - ');
    if (dash > 0 &&
        spelling(title.substring(0, dash)).contains(spelling(artist))) {
      title = title.substring(dash + 3);
    }
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    return artist.isEmpty ? title : '$artist $title';
  }

  @visibleForTesting
  static Track? selectSoundCloud(Map data, int? quality) =>
      _soundcloudTrack(data, quality: quality);
  static Future<ResolvedAudio> forDownload(Track t, int quality) =>
      _resolve(t, quality).timeout(const Duration(seconds: 35));

  // The decoder can fail after URL resolution succeeded. Try a single
  // matching recording on the other provider, without bouncing back.
  /// Where [t] streams from: Яндекс, YouTube, SoundCloud, or null.
  static String? sourceName(Track t) {
    final e = t.endpoint ?? '';
    if (e.startsWith('ya:')) return 'Яндекс Музыка';
    if (e.startsWith('vk:')) return 'ВК';
    if (e.startsWith('yt:')) return 'YouTube';
    if (e.startsWith(_sc) || e.contains('soundcloud:tracks:')) {
      return 'SoundCloud';
    }
    return null;
  }

  /// The services to look in when [t] will not play, in order, leaving out
  /// its own and those in [tried].
  static List<String> standIns(Track t, Set<String> tried) => [
    for (final s in [
      if (Source.yandexOn) 'Яндекс Музыка',
      if (youtubeEnabled && Source.youtube.enabled) 'YouTube',
      if (Source.vkOn) 'ВК',
      if (Source.soundcloud.enabled) 'SoundCloud',
    ])
      if (s != sourceName(t) && !tried.contains(s)) s,
  ];

  /// The same recording from another service, when [t] does not play from
  /// its own. Services are tried in turn and added to [tried], so a
  /// stand-in that fails as well leads to the next one.
  static Future<ResolvedAudio> alternative(Track t, Set<String> tried) =>
      _alternate(t, tried).timeout(const Duration(seconds: 30));
  static Future<ResolvedAudio> _alternate(Track own, Set<String> tried) async {
    // Matching goes by the song as credited; services and memory by its own.
    final t = asCredited(own);
    final q = _query(t);
    Object? last;
    // What every service offered, for the softer second pass.
    final offered = <(String, Track)>[];
    for (final s in standIns(t, tried)) {
      tried.add(s);
      try {
        final found = await switch (s) {
          'Яндекс Музыка' => Accounts.instance.yandexSearch(q),
          'ВК' => Accounts.instance.vkSearch(q),
          'YouTube' => youtubeSearch(q),
          _ => soundcloudSearch(q),
        }.timeout(const Duration(seconds: 10));
        final open = [
          for (final c in found)
            if (!c.locked) c,
        ];
        offered.addAll([for (final c in open) (s, c)]);
        final match =
            verifiedMatch(t, open) ??
            (t.seconds <= 0 ? matchWithoutLength(t, open) : null);
        if (match == null) continue;
        return await _from(t, s, match);
      } catch (e) {
        debugPrint('muse: no stand-in from $s: $e');
        last = e;
      }
    }
    // Nothing passed the strict check: the same title of about the same
    // length, wherever it is, rather than silence. Remixes and covers are
    // still left out.
    final loose = t.seconds > 0
        ? sameSong(t, [for (final o in offered) o.$2])
        : null;
    if (loose != null) {
      final s = offered.firstWhere((o) => identical(o.$2, loose)).$1;
      try {
        return await _from(t, s, loose);
      } catch (e) {
        last = e;
      }
    }
    throw last ?? const HttpException('No matching recording');
  }

  static Future<ResolvedAudio> _from(Track t, String s, Track match) async {
    final ResolvedAudio found;
    if (s == 'Яндекс Музыка') {
      final url = await Accounts.instance.yandexUrl(
        match.endpoint!.substring(3),
        seconds: match.seconds,
      );
      found = (
        url: url,
        hls: false,
        info: (provider: 'Яндекс Музыка', format: _yaFormat(url)),
      );
    } else if (s == 'ВК') {
      found = await _vkAudio(match.endpoint!);
    } else {
      found = await _resolve(match, null, false);
    }
    if (t.endpoint != null) _picked[t.endpoint!] = match;
    return found;
  }

  static Future<ResolvedAudio> _vkAudio(String endpoint) async {
    final a = await Accounts.instance.vkUrl(endpoint.substring(3));
    return (
      url: a.url,
      hls: a.hls,
      info: (provider: 'ВК', format: a.hls ? 'HLS' : 'MP3'),
    );
  }

  static String _yaFormat(String url) => url.contains('/get-aac/')
      ? 'AAC'
      : RegExp(r'flac', caseSensitive: false).hasMatch(url)
      ? 'FLAC'
      : 'MP3';

  static Track? verifiedMatch(Track t, List<Track> candidates) {
    // One spelling: «Оксимирон» on one service is «Oxxxymiron» on another.
    final norm = spelling;
    final artist = norm(t.artist.split(RegExp(r',| и | & ')).first);
    if (artist.isEmpty || t.seconds <= 0) return null;
    return sameSong(
      t,
      candidates.where((c) {
        final credit = ' ${norm(c.artist)} ${norm(c.title)} ';
        return c.live &&
            credit.contains(' $artist ') &&
            (c.seconds - t.seconds).abs() <= 4;
      }).toList(),
    );
  }

  static Future<ResolvedAudio> _resolve(
    Track t, [
    int? quality,
    bool allowFallback = true,
  ]) async {
    final e = t.endpoint!;
    if (ArchiveAudio.owns(t)) {
      if (!Source.flac.enabled) throw StateError('FLAC disabled');
      await ArchiveAudio.verify(e);
      return (url: e, hls: false, info: audioInfo(t));
    }
    if ((e.startsWith('yt:') && !Source.youtube.enabled) ||
        (e.startsWith(_sc) && !Source.soundcloud.enabled) ||
        (e.startsWith('ya:') && !Source.yandex.enabled) ||
        (e.startsWith('vk:') && !Source.vk.enabled) ||
        (e.startsWith('sp:') && !Source.spotify.enabled)) {
      if (!allowFallback) throw StateError('Source disabled');
      return alternative(t, <String>{});
    }
    if (youtubeEnabled && e.startsWith('yt:')) {
      try {
        final prefix = switch (quality) {
          0 => 'low:',
          1 => 'mid:',
          _ => '',
        };
        final url = await _youtubeUrl(prefix + e.substring(3))
            .timeout(const Duration(seconds: 12));
        return (
          url: url,
          hls: false,
          info: (provider: 'YouTube', format: youtubeDetails(url)),
        );
      } catch (refused) {
        if (!allowFallback) rethrow;
        debugPrint('muse: youtube refused, trying soundcloud: $refused');
        final Track other;
        try {
          other = await _match(t, withYoutube: false);
        } catch (none) {
          debugPrint('muse: no stand-in: $none');
          throw refused;
        }
        final found = await _resolve(other, quality, false);
        if (quality == null) _picked[e] = other;
        return found;
      }
    }
    // Yandex's own audio when the account can have it; otherwise the same
    // recording from another source, as for an older library entry.
    if (e.startsWith('ya:') && Source.yandexOn) {
      try {
        final url = await Accounts.instance.yandexUrl(
          e.substring(3),
          seconds: t.seconds,
        );
        return (
          url: url,
          hls: false,
          info: (provider: 'Яндекс Музыка', format: _yaFormat(url)),
        );
      } catch (refused) {
        debugPrint('muse: yandex refused, matching elsewhere: $refused');
      }
    }
    if (e.startsWith('vk:') && Source.vkOn) {
      try {
        return await _vkAudio(e);
      } catch (refused) {
        debugPrint('muse: vk refused, matching elsewhere: $refused');
      }
    }
    if (e.startsWith('ya:') ||
        e.startsWith('vk:') ||
        e.startsWith('sp:') ||
        e.contains('audius.co/')) {
      final other = await _match(t);
      final found = await _resolve(other, quality, false);
      if (quality == null) _picked[e] = other;
      return found;
    }
    if (!e.startsWith('http')) {
      throw const HttpException('source not available in this build');
    }
    if (!e.startsWith(_sc)) return (url: e, hls: t.hls, info: audioInfo(t));
    // Re-evaluate old library entries that predate codec metadata.
    if (quality != null || t.format == null) {
      final id = RegExp(r'(?:soundcloud:tracks:|/tracks/)(\d+)')
          .firstMatch(Uri.decodeFull(e))
          ?.group(1);
      if (id != null) {
        try {
          final cached = _recentFormats[id];
          final info =
              cached != null &&
                  DateTime.now().difference(cached.$1).inMinutes < 5
              ? cached.$2
              : await _scJson((c) => '$_sc/tracks/$id?client_id=$c');

          final chosen = _soundcloudTrack(info, quality: quality ?? 2);
          if (chosen != null)
            return (
              url: await _soundcloudUrl(chosen),
              hls: chosen.hls,
              info: audioInfo(chosen),
            );
        } catch (_) {
          _recentFormats.remove(id);
        }
      }
    }
    try {
      return (url: await _soundcloudUrl(t), hls: t.hls, info: audioInfo(t));
    } on HttpException {
      // A saved favourite can carry an outdated address: ask for the track
      // again.
      final id = RegExp(r'soundcloud:tracks:(\d+)').firstMatch(e)?.group(1);
      if (id == null) rethrow;
      final fresh = _soundcloudTrack(
        await _scJson((c) => '$_sc/tracks/$id?client_id=$c'),
      );
      if (fresh == null) rethrow;
      return (
        url: await _soundcloudUrl(fresh),
        hls: fresh.hls,
        info: audioInfo(fresh),
      );
    }
  }

  static Future<String> _soundcloudUrl(Track t) async {
    final json = await _scJson((id) {
      final sep = t.endpoint!.contains('?') ? '&' : '?';
      final auth = t.auth == null
          ? ''
          : '&track_authorization=${Uri.encodeQueryComponent(t.auth!)}';
      return '${t.endpoint}${sep}client_id=$id$auth';
    });
    final url = '${json['url'] ?? ''}';
    if (!url.startsWith('http')) throw const HttpException('no stream url');
    return url;
  }

  /// Words that mark a changed copy of a song. Whole words only: "Olivia" is
  /// not a live recording.
  static final _altered = RegExp(
    r'\b(remix|cover|sped|slowed|nightcore|karaoke|instrumental|live|8d|'
    r'reverb|mashup|remake|version|bootleg|flip|rework|vip|acoustic|'
    r'bass boosted)\b',
  );

  static bool _changed(String title, String asked) => _altered
      .allMatches(title.toLowerCase())
      .any((m) => !asked.contains(m[0]!));

  /// Puts remixes, slowed and sped-up copies below the plain recordings,
  /// unless the search asked for them.
  static List<Track> originalsFirst(List<Track> found, String query) {
    final asked = query.toLowerCase();
    return [
      for (final t in found)
        if (!_changed(t.title, asked)) t,
      for (final t in found)
        if (_changed(t.title, asked)) t,
    ];
  }

  /// The candidate that is most likely the same recording as [wanted], or
  /// null if none is close enough.
  static Track? sameSong(Track wanted, List<Track> candidates) {
    String plain(String s) =>
        spelling(s.toLowerCase().split(RegExp(r'[(\[]| - ')).first);
    final title = plain(wanted.title);
    final artist = spelling(wanted.artist.split(RegExp(r',| и ')).first);
    final asked = wanted.title.toLowerCase();
    Track? best;
    var bestScore = 0.0;
    for (final c in candidates) {
      final name = c.title.toLowerCase();
      final spelt = ' ${spelling(c.title)} ';
      final off = (c.seconds - wanted.seconds).abs();
      if (c.locked || off > 8 || title.isEmpty || !spelt.contains(' $title ')) {
        continue;
      }
      // A remix or a cover of the right length is still not the song.
      if (_changed(name, asked)) continue;
      var score = 20.0 - off;
      if (spelling(c.artist).contains(artist)) {
        score += 20;
      } else if (spelt.contains(' $artist ')) {
        score += 10;
      }
      if (score > bestScore) {
        best = c;
        bestScore = score;
      }
    }
    return best;
  }

  /// The same song when the list it came from never knew its length (Dotify
  /// writes 0 for tracks it has not played yet). Without a length to check
  /// it is stricter on everything else: the artist must be credited, the
  /// title must be the song's title and nothing more (once the artist and
  /// bracketed notes are taken off), and remixes, covers and the like are
  /// left out. A recording of a usual song length wins.
  static Track? matchWithoutLength(Track t, List<Track> candidates) {
    final artist = spelling(t.artist.split(RegExp(r',| и | & ')).first);
    String bare(String title) =>
        spelling(title.replaceAll(RegExp(r'[(\[][^)\]]*[)\]]'), ' '));
    final title = bare(t.title);
    if (artist.isEmpty || title.isEmpty) return null;
    final asked = t.title.toLowerCase();
    Track? best;
    var bestScore = 0;
    for (final c in candidates) {
      if (c.locked || !c.live || _changed(c.title, asked)) continue;
      final credited = spelling(c.artist).contains(artist);
      var name = bare(c.title);
      // «Artist - Title» uploads: the artist in front is not the title.
      for (final lead in ['$artist ', '${spelling(c.artist)} ']) {
        if (name.startsWith(lead)) name = name.substring(lead.length).trim();
      }
      if (name != title) continue;
      if (!credited && !' ${spelling(c.title)} '.contains(' $artist ')) {
        continue;
      }
      var score = credited ? 20 : 10;
      if (c.seconds >= 60 && c.seconds <= 600) score += 5;
      if (score > bestScore) {
        best = c;
        bestScore = score;
      }
    }
    return best;
  }

  /// A playable recording of a Spotify track: same song, closest length.
  static Future<Track> _match(Track own, {bool withYoutube = true}) async {
    final t = asCredited(own);
    final query = _query(t);
    final found = [
      for (final l in await Future.wait([
        if (youtubeEnabled && Source.youtube.enabled && withYoutube)
          youtubeSearch(query),
        if (Source.soundcloud.enabled) soundcloudSearch(query),
      ]))
        ...l.where((c) => !c.locked),
    ];
    final best =
        verifiedMatch(t, found) ??
        (t.seconds <= 0 ? matchWithoutLength(t, found) : null);
    // Better to say nothing was found than to play a different song.
    if (best == null) throw HttpException('no match for $query');
    return best;
  }

  static String get userAgent => _ua;

  static Track make(
    String key,
    String title,
    String artist,
    String genre,
    int seconds,
    String? art,
    String endpoint, [
    String? auth,
    bool hls = false,
    String? format,
    String? releaseId,
    String? releaseName,
    Map<String, String> credits = const {},
  ]) {
    // Tracks are keyed by int; derive a stable one from the remote id.
    var h = 0;
    for (final c in key.codeUnits) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return Track(
      h + 1000,
      title,
      artist,
      genre.isEmpty ? 'Музыка' : _title(genre),
      seconds,
      CoverStyle.values[h % CoverStyle.values.length],
      art: realArt(art),
      endpoint: endpoint,
      auth: auth,
      hls: hls,
      format: format,
      releaseId: releaseId,
      releaseName: releaseName,
      credits: credits,
    );
  }

  /// SoundCloud's grey "no avatar" silhouette is worse than our own cover.
  static String? realArt(String? url) =>
      url == null || url.contains('default_avatar') ? null : url;

  static String _title(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Real catalogue: SoundCloud trending, and the
/// invented demo set if the network is down. The last good one is kept on the
/// phone, so the app can open at once.
class LiveRepository implements MusicRepository {
  /// The catalogue from the previous launch, if there is one.
  Future<Catalog?> cached() async {
    final saved = await Store.read('catalog');
    if (saved is! List || saved.length < 6) return null;
    try {
      final active = Track.listFrom(saved)
          .where(
            (t) =>
                Source.soundcloud.enabled &&
                    t.endpoint?.startsWith(Streaming._sc) == true ||
                Source.youtube.enabled &&
                    t.endpoint?.startsWith('yt:') == true ||
                Source.yandexOn && t.endpoint?.startsWith('ya:') == true ||
                Source.vkOn && t.endpoint?.startsWith('vk:') == true,
          )
          .toList();
      return active.length < 6 ? null : build(active);
    } catch (e) {
      debugPrint('muse: bad catalogue cache: $e');
      return null;
    }
  }

  /// A fresh catalogue from the network, or null when it cannot be had.
  Future<Catalog?> fetch() async {
    var tracks = <Track>[];
    // The network can still be waking up right at launch: try a few times.
    for (
      var attempt = 0;
      Source.soundcloud.enabled && attempt < 2 && tracks.isEmpty;
      attempt++
    ) {
      if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 1));
      try {
        tracks = await Streaming.soundcloudTrending().timeout(
          const Duration(seconds: 8),
        );
      } catch (e) {
        debugPrint('muse: soundcloud attempt $attempt failed: $e');
      }
    }
    if (tracks.length < 6 &&
        Streaming.youtubeEnabled &&
        Source.youtube.enabled) {
      try {
        final yt = await Streaming.youtubeSearch('Топ хиты')
            .timeout(const Duration(seconds: 6));
        if (yt.length >= 6) tracks = yt;
      } catch (e) {
        debugPrint('muse: catalogue fallback failed: $e');
      }
    }
    if (tracks.length < 6 && (Source.yandexOn || Source.vkOn)) {
      try {
        tracks = await Streaming.search('Топ хиты')
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    if (tracks.length < 6) return null;
    final seen = <int>{};
    tracks = [
      for (final t in tracks)
        if (seen.add(t.id)) t,
    ];
    Store.write('catalog', [for (final t in tracks) t.toJson()]);
    return build(tracks);
  }

  @override
  Future<Catalog> load() async =>
      await fetch() ??
      (throw const SocketException('the catalogue cannot be reached'));

  /// Collections made from the chart itself, named for what is in them.
  static Catalog build(List<Track> tracks) {
    final genres = <String, List<Track>>{};
    for (final t in tracks) {
      if (t.genre != 'Музыка') (genres[t.genre] ??= []).add(t);
    }
    final big = genres.entries.where((e) => e.value.length >= 3).toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    final short = [
      for (final t in tracks)
        if (t.seconds < 150) t,
    ];
    final long = [
      for (final t in tracks)
        if (t.seconds >= 240) t,
    ];
    return Catalog(tracks, [
      Playlist(
        'В тренде',
        tracks.first.endpoint?.startsWith('yt:') == true
            ? 'YouTube'
            : 'SoundCloud',
        tracks.take(15).toList(),
      ),
      for (final g in big.take(2)) Playlist(g.key, 'из чарта', g.value),
      if (short.length >= 4) Playlist('Короткие', 'до 2:30', short),
      if (long.length >= 4) Playlist('Долгие', 'от 4 минут', long),
    ]);
  }
}
