import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'data.dart';
import 'store.dart';
import 'streaming.dart';

enum Service {
  yandex('Яндекс Музыка'),
  spotify('Spotify');

  const Service(this.label);
  final String label;
}

/// The user's own Yandex Music and Spotify accounts. Personal build only.
///
/// Yandex gives search, likes and audio. Spotify gives search and likes; its
/// audio is DRM-protected, so a matching recording is found elsewhere.
class Accounts extends ChangeNotifier {
  Accounts._();
  static final instance = Accounts._();

  String? _yandex;
  String? _spotify;
  String _spotifyClient = '';
  DateTime _spotifyAt = DateTime(2000);

  bool connected(Service s) =>
      (s == Service.yandex ? _yandex : _spotify) != null;

  Future<void> load() async {
    final m = await Store.read('accounts');
    if (m is! Map) return;
    _yandex = m['yandex'] as String?;
    _spotify = m['spotify'] as String?;
    _spotifyClient = '${m['spotifyClient'] ?? ''}';
    _spotifyAt = DateTime.fromMillisecondsSinceEpoch(
      (m['spotifyAt'] as int?) ?? 0,
    );
    notifyListeners();
  }

  Future<void> _save() => Store.write('accounts', {
    'yandex': _yandex,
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
    if (s == Service.yandex) {
      _yandex = r['token'];
    } else {
      _takeSpotify(r);
    }
    await _save();
    notifyListeners();
    return connected(s);
  }

  Future<void> disconnect(Service s) async {
    if (s == Service.yandex) {
      _yandex = null;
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
  /// Two ways in: `download-info`, whose `downloadInfoUrl` is exchanged for
  /// a signed storage address (mp3 or aac), and the signed `get-file-info`
  /// that the desktop client uses. The second is tried when the first fails.
  Future<String> yandexUrl(String id, {void Function(String)? log}) async {
    if (_yandex == null) throw const HttpException('Яндекс не подключён');
    final track = id.split(':').first;
    Object? first;
    try {
      final url = await _byDownloadInfo(track, log);
      yandexProblem = null;
      return url;
    } catch (e) {
      first = e;
      log?.call('download-info: $e');
      // No Plus: the other way would give the same half minute.
      if ('$e'.contains('only a preview')) {
        yandexProblem = 'без Плюса Яндекс даёт только 30 секунд';
        rethrow;
      }
    }
    try {
      final url = await _byFileInfo(track, log);
      yandexProblem = null;
      return url;
    } catch (e) {
      log?.call('get-file-info: $e');
      yandexProblem = '$first; $e';
      debugPrint('muse: yandex refused $id: $yandexProblem');
      throw first;
    }
  }

  Future<String> _byDownloadInfo(String id, void Function(String)? log) async {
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
    return 'https://${tag('host')}/$route/$sign/${tag('ts')}$path';
  }

  /// The desktop client's way: a request signed with its key, answered
  /// with a plain file address.
  Future<String> _byFileInfo(String id, void Function(String)? log) async {
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    const quality = 'nq', codecs = 'mp3,aac', transport = 'raw';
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
      },
    );
    final info =
        ((jsonDecode(text) as Map)['result'] as Map?)?['downloadInfo'] as Map?;
    log?.call('get-file-info: ${info?['codec']} ${info?['transport']}');
    final url = info?['url'] as String?;
    if (info?['transport'] != 'raw' || url == null || url.isEmpty) {
      throw const HttpException('no plain file');
    }
    return url;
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
      final url = await yandexUrl(t.endpoint!.substring(3), log: say);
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

  Future<List<Track>> liked(Service s) =>
      s == Service.yandex ? yandexLiked() : spotifyLiked();
}
