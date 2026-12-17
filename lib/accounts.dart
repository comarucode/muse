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

  static Future<String> _send(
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
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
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

  /// The signed, short-lived address of a track's mp3. Without a Plus
  /// subscription Yandex only offers a 30-second preview.
  Future<String> yandexUrl(String id) async {
    if (_yandex == null) throw const HttpException('Яндекс не подключён');
    final list = (await _yaGet('/tracks/$id/download-info') as List)
        .cast<Map>()
        .where((e) => e['codec'] == 'mp3')
        .toList();
    if (list.isEmpty) throw const HttpException('no mp3');
    int score(Map e) =>
        (e['preview'] == true ? 0 : 10000) + (e['bitrateInKbps'] as int? ?? 0);
    list.sort((a, b) => score(b).compareTo(score(a)));
    // Half a minute of a song is worse than the whole song from elsewhere.
    if (list.first['preview'] == true) {
      throw const HttpException('only a preview');
    }
    final xml = await _send('${list.first['downloadInfoUrl']}');
    String tag(String n) =>
        RegExp('<$n>([^<]*)</$n>').firstMatch(xml)!.group(1)!;
    final path = tag('path');
    final sign = md5.convert(
      utf8.encode('XGRlBW9FXlekgbPrRHuSiA${path.substring(1)}${tag('s')}'),
    );
    return 'https://${tag('host')}/get-mp3/$sign/${tag('ts')}$path';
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
