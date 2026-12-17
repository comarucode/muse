import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' hide Category;

import 'accounts.dart';
import 'data.dart';
import 'streaming.dart';

/// An artist as one service knows it.
typedef Artist = ({String id, String name});

/// The service whose knowledge of music Muse Wave borrows. It is only asked
/// what sounds like what: the listener's likes and history stay on the
/// phone, and nothing is written to any account.
enum BrainKind {
  yandex('Яндекс Музыка', 'ya:'),
  youtube('YouTube Music', 'yt:'),
  soundcloud('SoundCloud', 'sc:');

  const BrainKind(this.label, this.prefix);
  final String label;

  /// How this service's ids start in a track's credits.
  final String prefix;

  bool get available => this == soundcloud || Streaming.youtubeEnabled;

  static List<BrainKind> get offered => [
    for (final k in values)
      if (k.available) k,
  ];

  /// The default: Yandex when it is a source, else the biggest catalogue.
  static BrainKind get fallback => Source.yandexOn
      ? yandex
      : Streaming.youtubeEnabled
      ? youtube
      : soundcloud;

  static BrainKind? named(Object? name) =>
      values.where((k) => k.name == name && k.available).firstOrNull;
}

/// What one service can tell about music.
abstract class Brain {
  const Brain();

  BrainKind get kind;

  /// Songs matching [query], best first.
  Future<List<Track>> search(String query);

  /// The same song in this service's catalogue, or null when it has none.
  Future<Track?> find(Track t) async {
    if (owns(t)) return t;
    final found = await search('${t.artist.split(',').first} ${t.title}');
    return Streaming.verifiedMatch(t, found) ?? Streaming.sameSong(t, found);
  }

  /// Songs that go well with [own], one of this service's tracks.
  Future<List<Track>> similar(Track own);

  /// An artist found by name.
  Future<Artist?> artistNamed(String name);

  /// Artists whose listeners also play [a].
  Future<List<Artist>> similarArtists(Artist a);

  /// [a]'s best-known songs, most played first.
  Future<List<Track>> topTracks(Artist a);

  /// The first artist of [own], if the service gave its id.
  Artist? artistOf(Track own) {
    for (final e in own.credits.entries) {
      if (e.value.startsWith(kind.prefix) &&
          e.value.length > kind.prefix.length) {
        return (id: e.value.substring(kind.prefix.length), name: e.key);
      }
    }
    return null;
  }

  /// Whether [t] already is one of this service's tracks.
  bool owns(Track t) {
    final e = t.endpoint ?? '';
    return switch (kind) {
      BrainKind.yandex => e.startsWith('ya:'),
      BrainKind.youtube => e.startsWith('yt:'),
      BrainKind.soundcloud => _cloudId(t) != null,
    };
  }

  @visibleForTesting
  static Brain Function(BrainKind kind)? override;

  static Brain of(BrainKind kind) =>
      override?.call(kind) ??
      switch (kind) {
        BrainKind.yandex => YandexBrain(),
        BrainKind.youtube => const _CatalogueBrain(BrainKind.youtube),
        BrainKind.soundcloud => const _CatalogueBrain(BrainKind.soundcloud),
      };
}

String? _cloudId(Track t) =>
    RegExp(r'(?:soundcloud:tracks:|/tracks/)(\d+)')
        .firstMatch(Uri.decodeFull(t.endpoint ?? ''))
        ?.group(1);

String _plain(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

/// YouTube Music and SoundCloud, through the catalogue Muse already reads.
class _CatalogueBrain extends Brain {
  const _CatalogueBrain(this.kind);

  @override
  final BrainKind kind;

  Source get _source =>
      kind == BrainKind.youtube ? Source.youtube : Source.soundcloud;

  @override
  Future<List<Track>> search(String query) => kind == BrainKind.youtube
      ? Streaming.youtubeSearch(query)
      : Streaming.soundcloudSearch(query);

  @override
  Future<List<Track>> similar(Track own) async {
    if (kind == BrainKind.youtube) {
      final id = (own.endpoint ?? '').substring(3);
      return Streaming.youtubeRadio(id);
    }
    return Streaming.related(own);
  }

  @override
  Future<Artist?> artistNamed(String name) async {
    final found = await MusicEntry.find(name, _source, Category.artists);
    final same = found.where((e) => _plain(e.name) == _plain(name));
    final e = same.firstOrNull;
    return e == null ? null : (id: e.id, name: e.name);
  }

  @override
  Future<List<Artist>> similarArtists(Artist a) async => [
    for (final e in await MusicEntry.similarArtists(_source, a.id))
      (id: e.id, name: e.name),
  ];

  @override
  Future<List<Track>> topTracks(Artist a) =>
      MusicEntry(_source, Category.artists, a.id, a.name, '', null).featured();
}

/// Yandex Music's catalogue, asked without the listener's token: what is
/// similar to a song is the same for everyone, and the account sees
/// nothing.
class YandexBrain extends Brain {
  YandexBrain();

  @override
  BrainKind get kind => BrainKind.yandex;

  /// GETs a path of the Yandex API and returns the body.
  @visibleForTesting
  static Future<String> Function(String url) send = _send;

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  static Future<String> _send(String url) async {
    final req = await _client.getUrl(Uri.parse(url));
    // With an account the rotor answers too. Only reads: nothing is sent
    // back, so the account's own recommendations stay as they are.
    Accounts.instance.yandexHeaders.forEach(req.headers.set);
    final res = await req.close().timeout(const Duration(seconds: 12));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: Uri.parse(url));
    }
    return text;
  }

  static Future<Object?> _get(String path) async {
    final body = await send('https://api.music.yandex.net$path');
    return (jsonDecode(body) as Map)['result'];
  }

  /// One artist page gives both its neighbours and its hits.
  static final _briefs = <String, Future<Map>>{};
  static Future<Map> _brief(String id) =>
      _briefs[id] ??= _get('/artists/$id/brief-info')
          .then((r) => r as Map? ?? const {})
          .catchError((Object e) {
            _briefs.remove(id);
            throw e;
          });

  /// Podcasts, audiobooks and fairy tales live in the same catalogue.
  static bool _music(Map o) {
    final type = '${o['type'] ?? 'music'}';
    if (type != 'music' && type != 'track') return false;
    final genre =
        '${((o['albums'] as List?)?.whereType<Map>().firstOrNull)?['genre'] ?? ''}';
    return !RegExp(r'podcast|audiobook|fairy|bookmate|spoken|kids')
        .hasMatch(genre);
  }

  static List<Track> _tracks(Object? list) => [
    for (final o in (list as List? ?? const []).whereType<Map>())
      if (_music(o)) ?Accounts.yaTrack(o),
  ];

  @override
  Future<List<Track>> search(String query) async {
    final r = await _get(
      '/search?type=track&page=0&nocorrect=false'
      '&text=${Uri.encodeQueryComponent(query)}',
    );
    return _tracks(((r as Map?)?['tracks'] as Map?)?['results']);
  }

  /// Yandex's own radio from a song: the rotor behind «Моя волна», asked
  /// for two batches. The plain `similar` list, thin and often random for
  /// anything off the charts, is only the fallback.
  @override
  Future<List<Track>> similar(Track own) async {
    final id = (own.endpoint ?? '').substring(3).split(':').first;
    final out = <Track>[];
    final seen = <String>{own.endpoint ?? ''};
    String? queue;
    try {
      for (var batch = 0; batch < 2; batch++) {
        final r = await _get(
          '/rotor/station/track:$id/tracks?settings2=true'
          '${queue == null ? '' : '&queue=$queue'}',
        );
        final rows = [
          for (final e
              in ((r as Map?)?['sequence'] as List? ?? const [])
                  .whereType<Map>())
            if (e['track'] case final Map t) t,
        ];
        if (rows.isEmpty) break;
        for (final t in _tracks(rows)) {
          if (seen.add(t.endpoint ?? '')) out.add(t);
        }
        queue = '${rows.last['id']}';
      }
    } catch (e) {
      debugPrint('muse: yandex radio for $id: $e');
    }
    if (out.length >= 4) return out;
    try {
      final r = await _get('/tracks/$id/similar');
      for (final t in _tracks((r as Map?)?['similarTracks'])) {
        if (seen.add(t.endpoint ?? '')) out.add(t);
      }
    } catch (e) {
      if (out.isEmpty) rethrow;
    }
    return out;
  }

  @override
  Future<Artist?> artistNamed(String name) async {
    final r = await _get(
      '/search?type=artist&page=0&text=${Uri.encodeQueryComponent(name)}',
    );
    final rows = (((r as Map?)?['artists'] as Map?)?['results'] as List?)
        ?.whereType<Map>();
    final hit = rows
        ?.where((a) => _plain('${a['name']}') == _plain(name))
        .firstOrNull;
    return hit == null ? null : (id: '${hit['id']}', name: '${hit['name']}');
  }

  @override
  Future<List<Artist>> similarArtists(Artist a) async => [
    for (final o
        in ((await _brief(a.id))['similarArtists'] as List? ?? const [])
            .whereType<Map>())
      if (o['id'] != null) (id: '${o['id']}', name: '${o['name'] ?? ''}'),
  ];

  @override
  Future<List<Track>> topTracks(Artist a) async =>
      _tracks((await _brief(a.id))['popularTracks']);
}
