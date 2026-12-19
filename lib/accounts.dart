import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'data.dart';
import 'store.dart';
import 'streaming.dart';

enum Service {
  yandex('Яндекс Музыка'),
  spotify('Spotify'),
  vk('ВКонтакте');

  const Service(this.label);
  final String label;
}

/// The user's own Yandex Music, Spotify and VK accounts. Personal build only.
///
/// Yandex and VK give search, likes and audio. Spotify gives search and
/// likes; its audio is DRM-protected, so a matching recording is found
/// elsewhere.
class Accounts extends ChangeNotifier {
  Accounts._();
  static final instance = Accounts._();

  String? _yandex;
  String? _vk;
  String? _spotify;
  String _spotifyClient = '';
  DateTime _spotifyAt = DateTime(2000);

  bool connected(Service s) =>
      switch (s) {
        Service.yandex => _yandex,
        Service.spotify => _spotify,
        Service.vk => _vk,
      } !=
      null;

  Future<void> load() async {
    final m = await Store.read('accounts');
    if (m is! Map) return;
    _yandex = m['yandex'] as String?;
    _vk = m['vk'] as String?;
    _spotify = m['spotify'] as String?;
    _spotifyClient = '${m['spotifyClient'] ?? ''}';
    _spotifyAt = DateTime.fromMillisecondsSinceEpoch(
      (m['spotifyAt'] as int?) ?? 0,
    );
    notifyListeners();
  }

  Future<void> _save() => Store.write('accounts', {
    'yandex': _yandex,
    'vk': _vk,
    'spotify': _spotify,
    'spotifyClient': _spotifyClient,
    'spotifyAt': _spotifyAt.millisecondsSinceEpoch,
  });

  /// Opens the provider's sign-in page. False if the user closed it.
  Future<bool> connect(Service s) async {
    final r = await Store.channel.invokeMapMethod<String, String>(
      'login',
      s.name,
    );
    if (r == null) return false;
    if (r['error'] case final e? when e.isNotEmpty) throw HttpException(e);
    switch (s) {
      case Service.yandex:
        _yandex = r['token'];
      case Service.vk:
        _vk = r['token'];
      case Service.spotify:
        _takeSpotify(r);
    }
    await _save();
    notifyListeners();
    return connected(s);
  }

  Future<void> disconnect(Service s) async {
    if (s == Service.yandex) {
      _yandex = null;
    } else if (s == Service.vk) {
      _vk = null;
      _vkUrls.clear();
    } else {
      _spotify = null;
      _spotifyClient = '';
    }
    await Store.channel.invokeMethod('logout', s.name);
    await _save();
    notifyListeners();
  }

  // ------------------------------------------------------------------ HTTP

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  /// Sends a request and returns the body; replaceable in tests.
  @visibleForTesting
  static Future<String> Function(
    String url, {
    Map<String, String> headers,
    String? body,
    String contentType,
  })
  send = _http;

  static Future<String> _send(
    String url, {
    Map<String, String> headers = const {},
    String? body,
    String contentType = 'application/json',
  }) => send(url, headers: headers, body: body, contentType: contentType);

  static Future<String> _http(
    String url, {
    Map<String, String> headers = const {},
    String? body,
    String contentType = 'application/json',
  }) async {
    final uri = Uri.parse(url);
    final req = body == null
        ? await _client.getUrl(uri)
        : await _client.postUrl(uri);
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.set('Content-Type', contentType);
      req.add(utf8.encode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 15));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      final said = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      throw HttpException(
        'HTTP ${res.statusCode}'
        '${said.isEmpty ? '' : ' ${said.substring(0, said.length.clamp(0, 140))}'}',
        uri: uri,
      );
    }
    return text;
  }

  // ---------------------------------------------------------------- Yandex

  static const _ya = 'https://api.music.yandex.net';

  /// What Yandex Music is asked with: the user's token when they signed in,
  /// so private playlists open too.
  Map<String, String> get yandexHeaders => _yaHeaders;

  Map<String, String> get _yaHeaders => {
    if (_yandex != null) 'Authorization': 'OAuth $_yandex',
    'X-Yandex-Music-Client': 'YandexMusicAndroid/24023621',
    'Accept-Language': 'ru',
  };

  Future<Object?> _yaGet(String path, {String? form}) async {
    final text = await _send(
      '$_ya$path',
      headers: _yaHeaders,
      body: form,
      contentType: 'application/x-www-form-urlencoded',
    );
    return (jsonDecode(text) as Map)['result'];
  }

  /// A Yandex catalogue row as a track that plays from Yandex.
  static Track? yaTrack(Map o) => _yaTrack(o);

  static Track? _yaTrack(Map o) {
    final id = '${o['id'] ?? ''}';
    final title = '${o['title'] ?? ''}'.trim();
    if (id.isEmpty || title.isEmpty || o['available'] == false) return null;
    final people = <String, String>{
      for (final a in (o['artists'] as List? ?? const []).whereType<Map>())
        if (a['name'] != null) '${a['name']}': 'ya:${a['id'] ?? ''}',
    };
    final artists = people.keys.join(', ');
    final cover = o['coverUri'] as String?;
    return Streaming.make(
      'ya$id',
      title,
      artists.isEmpty ? 'Яндекс Музыка' : artists,
      'Яндекс',
      ((o['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000,
      cover == null ? null : 'https://${cover.replaceAll('%%', '400x400')}',
      'ya:$id',
      null,
      false,
      null,
      null,
      null,
      people,
    );
  }

  /// The signed-in account's name and whether it has Plus.
  Future<({String name, bool plus})> yandexAccount() async {
    final r = await _yaGet('/account/status') as Map;
    final a = r['account'] as Map? ?? const {};
    final name = [
      a['displayName'],
      a['fullName'],
      a['login'],
    ].whereType<String>().where((s) => s.trim().isNotEmpty).firstOrNull;
    return (
      name: name ?? 'Яндекс',
      plus: (r['plus'] as Map?)?['hasPlus'] == true,
    );
  }

  Future<List<Track>> yandexSearch(String query) async {
    final r = await _yaGet(
      '/search?type=track&page=0&nocorrect=false'
      '&text=${Uri.encodeQueryComponent(query)}',
    );
    final results = ((r as Map?)?['tracks'] as Map?)?['results'] as List?;
    return [for (final o in results ?? const []) ?_yaTrack(o as Map)];
  }

  Future<List<Track>> yandexLiked() async {
    final status = await _yaGet('/account/status') as Map;
    final uid = (status['account'] as Map)['uid'];
    final likes = await _yaGet('/users/$uid/likes/tracks') as Map;
    final entries = ((likes['library'] as Map)['tracks'] as List).take(300).map(
      (e) {
        final m = e as Map;
        return m['albumId'] == null
            ? '${m['id']}'
            : '${m['id']}:${m['albumId']}';
      },
    ).toList();
    if (entries.isEmpty) return const [];
    final full = await _yaGet(
      '/tracks',
      form: 'track-ids=${Uri.encodeQueryComponent(entries.join(','))}',
    );
    return [for (final o in full as List) ?_yaTrack(o as Map)];
  }

  /// Why Yandex last refused a track, for the sources screen.
  String? yandexProblem;

  /// The signed, short-lived address of a track's audio. Without a Plus
  /// subscription Yandex only offers a 30-second preview, which is refused:
  /// the whole song from another service is better.
  ///
  /// Three ways in, as the RxPlaya project found them: `download-info`,
  /// whose `downloadInfoUrl` is exchanged for a signed storage address, then
  /// the signed `get-file-info` of the desktop client, plain quality and
  /// lossless. Yandex sometimes answers a full-looking address with a
  /// half-minute file, so each file's size is checked against the song's
  /// length before it is taken.
  Future<String> yandexUrl(
    String id, {
    int seconds = 0,
    void Function(String)? log,
  }) async {
    if (_yandex == null) throw const HttpException('Яндекс не подключён');
    final track = id.split(':').first;
    final refusals = <String>[];
    var previews = 0;
    for (final (name, route)
        in <(String, Future<({String url, int kbps})> Function())>[
          ('download-info', () => _byDownloadInfo(track, log)),
          ('get-file-info', () => _byFileInfo(track, log, lossless: false)),
          ('get-file-info flac', () => _byFileInfo(track, log, lossless: true)),
        ]) {
      try {
        final r = await route();
        final cut = await _cutShort(r.url, r.kbps, seconds, log);
        if (cut != null) {
          previews++;
          refusals.add('$name: $cut');
          log?.call('$name: $cut');
          continue;
        }
        yandexProblem = null;
        return r.url;
      } catch (e) {
        refusals.add('$name: $e');
        log?.call('$name: $e');
        if ('$e'.contains('only a preview')) previews++;
      }
    }
    yandexProblem = previews > 0
        ? 'Яндекс отдал только 30-секундный отрывок'
        : refusals.join('; ');
    debugPrint('muse: yandex refused $id: ${refusals.join('; ')}');
    throw HttpException(previews > 0 ? 'only a preview' : refusals.first);
  }

  /// How many bytes the file at [url] holds; replaceable in tests.
  @visibleForTesting
  static Future<int?> Function(String url) fileSize = _fileSize;

  static Future<int?> _fileSize(String url) async {
    final req = await _client.getUrl(Uri.parse(url));
    req.headers.set('Range', 'bytes=0-0');
    req.headers.set('User-Agent', Streaming.userAgent);
    final res = await req.close().timeout(const Duration(seconds: 10));
    await res.drain<void>();
    if (res.statusCode >= 400)
      throw HttpException('файл: HTTP ${res.statusCode}');
    final range = res.headers.value('content-range');
    final total = range == null ? null : int.tryParse(range.split('/').last);
    return total ?? (res.statusCode == 200 ? res.contentLength : null);
  }

  /// Why the file at [url] is not the whole song, or null when it is.
  Future<String?> _cutShort(
    String url,
    int kbps,
    int seconds,
    void Function(String)? log,
  ) async {
    if (seconds < 50 || kbps <= 0) return null;
    final int? bytes;
    try {
      bytes = await fileSize(url);
    } catch (e) {
      // A file that cannot be measured is still worth a try.
      log?.call('размер: $e');
      return null;
    }
    if (bytes == null || bytes <= 0) return null;
    final heard = bytes * 8 / (kbps * 1000);
    log?.call(
      'файл: ${(bytes / 1048576).toStringAsFixed(1)} МБ, около ${heard.round()} с из $seconds',
    );
    return heard < seconds * .6 && heard < 45
        ? 'отрывок на ${heard.round()} с вместо $seconds'
        : null;
  }

  Future<({String url, int kbps})> _byDownloadInfo(
    String id,
    void Function(String)? log,
  ) async {
    final all = (await _yaGet('/tracks/$id/download-info') as List).cast<Map>();
    log?.call(
      'download-info: ${[for (final e in all) '${e['codec']} ${e['bitrateInKbps']}${e['preview'] == true ? ' превью' : ''}'].join(', ')}',
    );
    const codecs = ['mp3', 'aac', 'he-aac'];
    final list = all.where((e) => codecs.contains(e['codec'])).toList();
    if (list.isEmpty) throw const HttpException('no mp3 or aac');
    int score(Map e) =>
        (e['preview'] == true ? 0 : 100000) +
        ((e['bitrateInKbps'] as num?)?.toInt() ?? 0) * 10 +
        (e['codec'] == 'mp3' ? 1 : 0);
    list.sort((a, b) => score(b).compareTo(score(a)));
    final best = list.first;
    // Half a minute of a song is worse than the whole song from elsewhere.
    if (best['preview'] == true) throw const HttpException('only a preview');
    final info = '${best['downloadInfoUrl']}';
    String xml;
    try {
      xml = await _send(info);
    } catch (e) {
      // Some answers want to see who asks.
      log?.call('downloadInfoUrl без токена: $e');
      xml = await _send(info, headers: _yaHeaders);
    }
    String tag(String n) {
      final m = RegExp('<$n>([^<]*)</$n>').firstMatch(xml);
      if (m == null) throw HttpException('no <$n> in download info');
      return m.group(1)!.trim();
    }

    final path = tag('path');
    final sign = md5.convert(
      utf8.encode('XGRlBW9FXlekgbPrRHuSiA${path.substring(1)}${tag('s')}'),
    );
    final route = '${best['codec']}'.contains('aac') ? 'get-aac' : 'get-mp3';
    return (
      url: 'https://${tag('host')}/$route/$sign/${tag('ts')}$path',
      kbps: (best['bitrateInKbps'] as num?)?.toInt() ?? 0,
    );
  }

  /// The desktop client's way: a request signed with its key, answered
  /// with a plain file address. [lossless] asks for FLAC in MP4, the only
  /// form the server hands FLAC out in.
  Future<({String url, int kbps})> _byFileInfo(
    String id,
    void Function(String)? log, {
    required bool lossless,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final quality = lossless ? 'lossless' : 'nq';
    final codecs = lossless ? 'flac-mp4' : 'mp3,aac';
    const transport = 'raw';
    final signed = Hmac(sha256, utf8.encode('kzqU4XhfCaY6B6JTHODeq5')).convert(
      utf8.encode('$ts$id$quality${codecs.replaceAll(',', '')}$transport'),
    );
    final sign = base64.encode(signed.bytes).replaceAll('=', '');
    final text = await _send(
      '$_ya/get-file-info?ts=$ts&trackId=$id&quality=$quality'
      '&codecs=${Uri.encodeQueryComponent(codecs)}&transports=$transport'
      '&sign=${Uri.encodeQueryComponent(sign)}',
      headers: {
        'Authorization': 'OAuth $_yandex',
        'X-Yandex-Music-Client': 'YandexMusicDesktopAppWindows/5.95.0',
        'Accept-Language': 'ru',
        'Accept': 'application/json',
      },
    );
    final info =
        ((jsonDecode(text) as Map)['result'] as Map?)?['downloadInfo'] as Map?;
    log?.call(
      'get-file-info $quality: ${info?['codec']} ${info?['bitrate'] ?? ''} ${info?['transport']}',
    );
    final url =
        info?['url'] as String? ??
        ((info?['urls'] as List?)?.whereType<String>().firstOrNull);
    if (info?['transport'] != 'raw' || url == null || url.isEmpty) {
      throw const HttpException('no plain file');
    }
    final codec = '${info?['codec']}';
    final kbps =
        (info?['bitrate'] as num?)?.toInt() ??
        (codec.startsWith('flac') ? 700 : 0);
    return (url: url, kbps: kbps);
  }

  /// Whether [lyrics] is Yandex's notice that texts need Plus, sent in
  /// place of the song's words: «Подключите подписку на Плюс…».
  static bool paywall(String lyrics) {
    final words = lyrics
        .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return words.length < 200 &&
        RegExp(r'подписк|плюс|plus', caseSensitive: false).hasMatch(words);
  }

  /// The words of a track, as LRC when Yandex has them in time, else as
  /// plain text; null when it has none. Signed like the Android client.
  Future<String?> yandexLyrics(String id) async {
    if (_yandex == null) return null;
    final track = id.split(':').first;
    for (final format in ['LRC', 'TEXT']) {
      final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final sign = base64.encode(
        Hmac(
          sha256,
          utf8.encode('p93jhgh689SBReK6ghtw62'),
        ).convert(utf8.encode('$track$ts')).bytes,
      );
      try {
        final r = await _yaGet(
          '/tracks/$track/lyrics?format=$format&timeStamp=$ts'
          '&sign=${Uri.encodeQueryComponent(sign)}',
        ) as Map?;
        final url = r?['downloadUrl'] as String?;
        if (url == null || url.isEmpty) continue;
        final text = await _send(url);
        if (paywall(text)) {
          throw const HttpException('Яндекс просит Плюс для текстов');
        }
        if (text.trim().isNotEmpty) return text;
      } on HttpException catch (e) {
        if (!e.message.contains('404')) rethrow;
      }
    }
    return null;
  }

  /// Runs one well-known track through every step and says what happened,
  /// so a listener can tell where Yandex refuses.
  Future<List<String>> yandexCheck() async {
    final out = <String>[];
    void say(String s) => out.add(s);
    try {
      final a = await yandexAccount();
      say('Аккаунт: ${a.name}${a.plus ? ' · Плюс' : ' · без Плюса'}');
    } catch (e) {
      say('Аккаунт: не отвечает ($e)');
      return out;
    }
    final Track t;
    try {
      final found = await yandexSearch('Кино Группа крови');
      if (found.isEmpty) {
        say('Поиск: пусто');
        return out;
      }
      t = found.first;
      say('Поиск: ${t.artist} — ${t.title}');
    } catch (e) {
      say('Поиск: ошибка ($e)');
      return out;
    }
    try {
      final url = await yandexUrl(
        t.endpoint!.substring(3),
        seconds: t.seconds,
        log: say,
      );
      final req = await _client.getUrl(Uri.parse(url));
      req.headers.set('Range', 'bytes=0-1');
      req.headers.set('User-Agent', Streaming.userAgent);
      final res = await req.close().timeout(const Duration(seconds: 15));
      await res.drain<void>();
      say(
        res.statusCode < 300
            ? 'Файл отдаётся (HTTP ${res.statusCode}) — Яндекс играет'
            : 'Файл: HTTP ${res.statusCode}',
      );
    } catch (e) {
      say('Звук: не получен ($e)');
    }
    try {
      final words = await yandexLyrics(t.endpoint!.substring(3));
      say(
        words == null
            ? 'Текст: у Яндекса нет'
            : words.contains(RegExp(r'^\[\d+:', multiLine: true))
            ? 'Текст: есть, по строкам во времени'
            : 'Текст: есть, без времени',
      );
    } catch (e) {
      say('Текст: ошибка ($e)');
    }
    return out;
  }

  // --------------------------------------------------------------- Spotify

  void _takeSpotify(Map<String, String> r) {
    _spotify = r['bearer'];
    _spotifyClient = r['client'] ?? '';
    _spotifyAt = DateTime.now();
  }

  Future<void> _refreshSpotify() async {
    final r = await Store.channel.invokeMapMethod<String, String>(
      'spotifyToken',
    );
    if (r == null) throw const HttpException('Spotify: войдите заново');
    _takeSpotify(r);
    await _save();
  }

  Future<String> _spotifyCall(String url, {String? body}) async {
    if (_spotify == null) throw const HttpException('Spotify не подключён');
    // Web player tokens live about an hour.
    if (DateTime.now().difference(_spotifyAt).inMinutes > 50) {
      await _refreshSpotify();
    }
    Future<String> go() => _send(
      url,
      body: body,
      headers: {
        'Authorization': 'Bearer $_spotify',
        if (_spotifyClient.isNotEmpty) 'Client-Token': _spotifyClient,
        'app-platform': 'WebPlayer',
        'Origin': 'https://open.spotify.com',
        'User-Agent': Streaming.userAgent,
      },
    );
    try {
      return await go();
    } on HttpException catch (e) {
      if (!e.message.contains('401')) rethrow;
      await _refreshSpotify();
      return go();
    }
  }

  Future<({String id, int? followers})?> artistStats(String name) async {
    if (!connected(Service.spotify)) return null;
    final raw = await _spotifyCall(
      Uri.https('api.spotify.com', '/v1/search', {
        'q': name,
        'type': 'artist',
        'limit': '5',
      }).toString(),
    );
    final items = jsonDecode(raw)['artists']['items'] as List;
    final exact = items
        .whereType<Map>()
        .where((m) => m['name'].toString().toLowerCase() == name.toLowerCase())
        .toList();
    if (exact.length != 1 || exact.single['id'] is! String) return null;
    return (
      id: exact.single['id'] as String,
      followers: (exact.single['followers']?['total'] as num?)?.toInt(),
    );
  }

  static Track? _spTrack(
    String id,
    String title,
    List<String> artists,
    int ms,
    String? art,
  ) => id.isEmpty || title.isEmpty
      ? null
      : Streaming.make(
          'sp$id',
          title,
          artists.join(', '),
          'Spotify',
          ms ~/ 1000,
          art,
          'sp:$id',
        );

  Future<List<Track>> spotifySearch(String query) async {
    final text = await _spotifyCall(
      'https://api.spotify.com/v1/search?type=track&limit=25'
      '&q=${Uri.encodeQueryComponent(query)}',
    );
    final items = ((jsonDecode(text) as Map)['tracks'] as Map)['items'] as List;
    return [
      for (final o in items.cast<Map>())
        ?_spTrack(
          '${o['id'] ?? ''}',
          '${o['name'] ?? ''}',
          [for (final a in o['artists'] as List) '${(a as Map)['name']}'],
          (o['duration_ms'] as num?)?.toInt() ?? 0,
          ((o['album'] as Map?)?['images'] as List?)?.isEmpty ?? true
              ? null
              : '${(((o['album'] as Map)['images'] as List).first as Map)['url']}',
        ),
    ];
  }

  /// Liked Songs, through the same query the web player uses.
  Future<List<Track>> spotifyLiked() async {
    final out = <Track>[];
    for (var offset = 0; offset < 300; offset += 100) {
      final text = await _spotifyCall(
        'https://api-partner.spotify.com/pathfinder/v2/query',
        body: jsonEncode({
          'variables': {'offset': offset, 'limit': 100},
          'operationName': 'fetchLibraryTracks',
          'extensions': {
            'persistedQuery': {
              'version': 1,
              'sha256Hash': '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240',
            },
          },
        }),
      );
      final page =
          (jsonDecode(text) as Map)['data']['me']['library']['tracks'] as Map;
      final items = page['items'] as List;
      for (final item in items) {
        final wrap = (item as Map)['track'] as Map?;
        final d = wrap?['data'] as Map?;
        if (wrap == null || d == null) continue;
        final sources = d['albumOfTrack']?['coverArt']?['sources'] as List?;
        final t = _spTrack(
          '${wrap['_uri'] ?? d['uri'] ?? ''}'.split(':').last,
          '${d['name'] ?? ''}',
          [
            for (final a in (d['artists']?['items'] as List? ?? const []))
              '${(a as Map)['profile']?['name'] ?? ''}',
          ],
          ((d['trackDuration'] ?? d['duration'])?['totalMilliseconds'] as num?)
                  ?.toInt() ??
              0,
          sources == null || sources.isEmpty
              ? null
              : '${(sources.last as Map)['url']}',
        );
        if (t != null) out.add(t);
      }
      if (items.length < 100) break;
    }
    return out;
  }

  Future<List<Track>> liked(Service s) => switch (s) {
    Service.yandex => yandexLiked(),
    Service.spotify => spotifyLiked(),
    Service.vk => vkLiked(),
  };

  /// A Spotify playlist, album or track by its id, with the account's
  /// token when there is one; otherwise, or when Spotify refuses (its own
  /// editorial playlists), from the embeddable player page, which lists up
  /// to a hundred tracks without signing in.
  Future<({String title, String? cover, List<Track> tracks})> spotifyList(
    String kind,
    String id,
  ) async {
    if (connected(Service.spotify)) {
      try {
        return await _spotifyApiList(kind, id);
      } catch (e) {
        debugPrint('muse: spotify $kind $id by api: $e');
      }
    }
    return spotifyEmbed(
      await _send(
        'https://open.spotify.com/embed/$kind/$id',
        headers: {'User-Agent': Streaming.userAgent, 'Accept-Language': 'ru'},
      ),
    );
  }

  Future<({String title, String? cover, List<Track> tracks})> _spotifyApiList(
    String kind,
    String id,
  ) async {
    String? art(Object? images) => images is List && images.isNotEmpty
        ? '${(images.first as Map)['url']}'
        : null;
    Track? row(Map o, {String? cover}) => _spTrack(
      '${o['id'] ?? ''}',
      '${o['name'] ?? ''}',
      [
        for (final a in o['artists'] as List? ?? const [])
          '${(a as Map)['name']}',
      ],
      (o['duration_ms'] as num?)?.toInt() ?? 0,
      art((o['album'] as Map?)?['images']) ?? cover,
    );
    if (kind == 'track') {
      final o = jsonDecode(
        await _spotifyCall('https://api.spotify.com/v1/tracks/$id'),
      ) as Map;
      final t = row(o);
      return (title: t?.title ?? 'Трек', cover: t?.art, tracks: [?t]);
    }
    final head = jsonDecode(
      await _spotifyCall('https://api.spotify.com/v1/${kind}s/$id'),
    ) as Map;
    final cover = art(head['images']);
    final tracks = <Track>[];
    Object? page = head['tracks'];
    while (page is Map) {
      for (final item
          in (page['items'] as List? ?? const []).whereType<Map>()) {
        final o = kind == 'playlist' ? item['track'] : item;
        if (o is Map && o['type'] != 'episode') {
          if (row(o, cover: cover) case final t?) tracks.add(t);
        }
      }
      final next = page['next'];
      if (next is! String || tracks.length >= 2000) break;
      page = jsonDecode(await _spotifyCall(next));
    }
    return (title: '${head['name'] ?? ''}', cover: cover, tracks: tracks);
  }

  /// Tracks from the embeddable player's page data.
  @visibleForTesting
  static ({String title, String? cover, List<Track> tracks}) spotifyEmbed(
    String html,
  ) {
    final m = RegExp(
      r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (m == null) throw const HttpException('Spotify: страница без данных');
    final e =
        (((jsonDecode(m[1]!) as Map)['props'] as Map)['pageProps']
                as Map)['state']?['data']?['entity']
            as Map?;
    // A private playlist: the embed answers 404 without a login.
    if (e == null) {
      throw const HttpException(
        'Spotify не показывает этот список: он закрытый. Открой его в Spotify, ⋯ → «Сделать общедоступным» — и вставь ссылку снова',
      );
    }
    final sources = (e['coverArt'] as Map?)?['sources'] as List?;
    final cover = sources == null || sources.isEmpty
        ? null
        : '${(sources.first as Map)['url']}';
    final list = e['trackList'] as List?;
    final tracks = <Track>[];
    if (list != null) {
      for (final o in list.whereType<Map>()) {
        if (o['entityType'] != null && o['entityType'] != 'track') continue;
        final t = _spTrack(
          '${o['uri'] ?? ''}'.split(':').last,
          '${o['title'] ?? ''}',
          '${o['subtitle'] ?? ''}'
              .split(RegExp(r',\s*'))
              .map((a) => a.replaceAll('\u00a0', ' ').trim())
              .where((a) => a.isNotEmpty)
              .toList(),
          (o['duration'] as num?)?.toInt() ?? 0,
          cover,
        );
        if (t != null) tracks.add(t);
      }
    } else if (e['type'] == 'track') {
      final t = _spTrack(
        '${e['id'] ?? ''}',
        '${e['name'] ?? e['title'] ?? ''}',
        [
          for (final a in e['artists'] as List? ?? const [])
            '${(a as Map)['name']}',
        ],
        (e['duration'] as num?)?.toInt() ?? 0,
        cover,
      );
      if (t != null) tracks.add(t);
    }
    return (
      title: '${e['name'] ?? e['title'] ?? ''}',
      cover: cover,
      tracks: tracks,
    );
  }

  // -------------------------------------------------------------------- VK

  /// The client the token belongs to (Kate Mobile) must be the one asking,
  /// or VK answers audio requests with a placeholder.
  static const _vkUa =
      'KateMobileAndroid/56 lite-460 (Android 4.4.2; SDK 19; x86; '
      'unknown Android SDK built for x86; en)';

  Future<Object?> _vkCall(String method, Map<String, String> params) async {
    if (_vk == null) throw const HttpException('ВК не подключён');
    final text = await _send(
      Uri.https('api.vk.com', '/method/$method', {
        ...params,
        'access_token': _vk!,
        'v': '5.131',
      }).toString(),
      headers: {'User-Agent': _vkUa},
    );
    final m = jsonDecode(text) as Map;
    if (m['error'] case final Map e) {
      if (e['error_code'] == 5) {
        // The token is gone: sign in again.
        _vk = null;
        await _save();
        notifyListeners();
      }
      throw HttpException('ВК: ${e['error_msg'] ?? e['error_code']}');
    }
    return m['response'];
  }

  /// Recently seen addresses of VK tracks: they last about a day.
  static final _vkUrls = <String, (String, DateTime)>{};

  /// A VK audio row as a track that plays from VK.
  @visibleForTesting
  static Track? vkTrack(Map o) {
    final id = o['id'], owner = o['owner_id'];
    final title = '${o['title'] ?? ''}'.trim();
    final artist = '${o['artist'] ?? ''}'.trim();
    if (id == null || owner == null || title.isEmpty) return null;
    // Blocked rows and the placeholder VK gives to clients it does not know.
    if (o['content_restricted'] != null) return null;
    if ('$artist $title'.toLowerCase().contains('доступно на vk.com')) {
      return null;
    }
    final key = '${o['access_key'] ?? ''}';
    final endpoint = 'vk:${owner}_$id${key.isEmpty ? '' : '_$key'}';
    final url = '${o['url'] ?? ''}';
    if (url.startsWith('https://')) _vkUrls[endpoint] = (url, DateTime.now());
    final thumb = ((o['album'] as Map?)?['thumb'] as Map?) ?? const {};
    final art = [
      for (final k in ['photo_600', 'photo_1200', 'photo_300', 'photo_270'])
        if (thumb[k] is String) thumb[k] as String,
    ].firstOrNull;
    return Streaming.make(
      'vk${owner}_$id',
      title,
      artist.isEmpty ? 'ВКонтакте' : artist,
      'ВК',
      (o['duration'] as num?)?.toInt() ?? 0,
      art,
      endpoint,
    );
  }

  static List<Track> _vkTracks(Object? r) => [
    for (final o
        in ((r is Map ? r['items'] : r) as List? ?? const []).whereType<Map>())
      ?vkTrack(o),
  ];

  Future<List<Track>> vkSearch(String query) async => _vkTracks(
    await _vkCall('audio.search', {
      'q': query,
      'count': '50',
      'auto_complete': '1',
      'sort': '2',
    }),
  );

  /// «Моя музыка»: the account's own audio list.
  Future<List<Track>> vkLiked() async {
    final out = <Track>[];
    for (var offset = 0; offset < 2000; offset += 200) {
      final page = _vkTracks(
        await _vkCall('audio.get', {'count': '200', 'offset': '$offset'}),
      );
      out.addAll(page);
      if (page.length < 150) break;
    }
    return out;
  }

  /// A VK playlist or album by owner, id and access key.
  Future<({String title, String? cover, List<Track> tracks})> vkPlaylist(
    String owner,
    String id,
    String key,
  ) async {
    final head = await _vkCall('audio.getPlaylistById', {
      'owner_id': owner,
      'playlist_id': id,
      if (key.isNotEmpty) 'access_key': key,
    }) as Map?;
    final out = <Track>[];
    for (var offset = 0; offset < 3000; offset += 200) {
      final page = _vkTracks(
        await _vkCall('audio.get', {
          'owner_id': owner,
          'playlist_id': id,
          if (key.isNotEmpty) 'access_key': key,
          'count': '200',
          'offset': '$offset',
        }),
      );
      out.addAll(page);
      if (page.length < 150) break;
    }
    final photo =
        (head?['photo'] as Map?) ??
        ((head?['thumbs'] as List?)?.whereType<Map>().firstOrNull);
    return (
      title: '${head?['title'] ?? 'Плейлист ВК'}',
      cover: photo == null
          ? null
          : '${photo['photo_600'] ?? photo['photo_300'] ?? photo['photo_270'] ?? ''}',
      tracks: out,
    );
  }

  /// Checks an address with one byte; replaceable in tests.
  @visibleForTesting
  static Future<bool> Function(String url) vkReachable = _reachable;

  static Future<bool> _reachable(String url) async {
    try {
      final req = await _client.getUrl(Uri.parse(url));
      req.headers.set('Range', 'bytes=0-0');
      final res = await req.close().timeout(const Duration(seconds: 6));
      await res.drain<void>();
      return res.statusCode == 200 || res.statusCode == 206;
    } catch (_) {
      return false;
    }
  }

  /// The plain MP3 behind a VK HLS address, by the known layout of VK's
  /// storage; null when the layout is not one of them.
  @visibleForTesting
  static String? vkMp3(String url) {
    if (!url.contains('index.m3u8')) return null;
    final audios = RegExp(
      r'^(https://[^?]+?)/[^/]+?/audios/([^/]+)/index\.m3u8',
    ).firstMatch(url);
    if (audios != null) return '${audios[1]}/audios/${audios[2]}.mp3';
    final p = RegExp(r'^(https://[^?]+?)/(p\d+)/[^/]+?/([^/]+)/index\.m3u8')
        .firstMatch(url);
    if (p != null) return '${p[1]}/${p[2]}/${p[3]}.mp3';
    return null;
  }

  /// Where a VK track's audio is now: a plain MP3 when VK's storage has one
  /// under the HLS address, else the HLS stream itself.
  Future<({String url, bool hls})> vkUrl(String id) async {
    final endpoint = 'vk:$id';
    final known = _vkUrls[endpoint];
    var url = known != null && DateTime.now().difference(known.$2).inHours < 3
        ? known.$1
        : null;
    if (url == null) {
      final r = await _vkCall('audio.getById', {'audios': id}) as List?;
      final row = r?.whereType<Map>().firstOrNull;
      url = '${row?['url'] ?? ''}';
      if (!url.startsWith('https://')) {
        throw const HttpException('ВК не отдаёт этот трек');
      }
      _vkUrls[endpoint] = (url, DateTime.now());
    }
    if (!url.contains('.m3u8')) return (url: url, hls: false);
    final mp3 = vkMp3(url);
    if (mp3 != null && await vkReachable(mp3)) return (url: mp3, hls: false);
    return (url: url, hls: true);
  }
}
