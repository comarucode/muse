import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'accounts.dart';
import 'cover.dart' show CoverStyle;
import 'data.dart';
import 'streaming.dart';

/// A link to Yandex Music, turned into the API path that lists its tracks.
class YandexLink {
  const YandexLink._(this.path, this.kind);

  /// The API path, e.g. `/users/name/playlists/3`.
  final String path;

  /// Плейлист, альбом or трек: shown while loading.
  final String kind;

  /// Finds a Yandex Music link anywhere in [text], as people paste a whole
  /// share message. Playlists (both the old `/users/…/playlists/…` and the
  /// newer `/playlists/<uuid>` form), albums and single tracks are taken.
  static YandexLink? parse(String text) {
    for (final m in RegExp(r'https?://[^\s<>"]+').allMatches(text)) {
      final uri = Uri.tryParse(m.group(0)!);
      if (uri == null || !uri.host.toLowerCase().startsWith('music.yandex.')) {
        continue;
      }
      final s = [
        for (final p in uri.pathSegments)
          if (p.isNotEmpty) p,
      ];
      int at(String name) => s.indexOf(name);
      String? after(String name) {
        final i = at(name);
        return i >= 0 && i + 1 < s.length ? s[i + 1] : null;
      }

      final users = at('users'), lists = at('playlists');
      if (users >= 0 && lists == users + 2 && lists + 1 < s.length) {
        return YandexLink._(
          '/users/${Uri.encodeComponent(s[users + 1])}'
              '/playlists/${Uri.encodeComponent(s[lists + 1])}',
          'Плейлист',
        );
      }
      if ((after('playlists') ?? after('playlist')) case final id?) {
        return YandexLink._('/playlist/${Uri.encodeComponent(id)}', 'Плейлист');
      }
      if (after('track') case final id?) {
        return YandexLink._('/tracks/${Uri.encodeComponent(id)}', 'Трек');
      }
      if (after('album') case final id?) {
        return YandexLink._(
          '/albums/${Uri.encodeComponent(id)}/with-tracks',
          'Альбом',
        );
      }
    }
    return null;
  }
}

/// How far finding one row in Muse's sources has come.
enum MatchState { waiting, searching, found, missing }

/// One track of a Yandex playlist and what it was matched to.
class ExternalTrack {
  ExternalTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.seconds,
    this.album,
    this.cover,
    this.direct,
  });

  final String id, title, artist;
  final String? album, cover;
  final int seconds;

  /// The track as Yandex itself plays it.
  final Track? direct;
  MatchState state = MatchState.waiting;

  /// The same recording on YouTube or SoundCloud, once found.
  Track? match;

  /// Whether a found track is taken along.
  bool keep = true;

  int get seed => id.hashCode.abs();
  CoverStyle get style => CoverStyle.values[seed % CoverStyle.values.length];
}

/// What a link opened: its name, cover and tracks.
typedef YandexList = ({
  String title,
  String? cover,
  List<ExternalTrack> tracks,
});

/// Reads playlists, albums and tracks from Yandex Music by link and finds
/// each song in the app's own sources, the way the files import does: the
/// user then looks the result over and files it into a playlist or Любимое.
class YandexImport {
  static const _host = 'https://api.music.yandex.net';

  /// The network, replaceable in tests: a GET, or a POST when [form] is set.
  @visibleForTesting
  static Future<String> Function(String url, {String? form}) send = _send;

  /// Search in the app's sources, replaceable in tests.
  @visibleForTesting
  static Future<List<Track>> Function(String query) search = _search;

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  static Future<String> _send(String url, {String? form}) async {
    final uri = Uri.parse(url);
    final req = form == null
        ? await _client.getUrl(uri)
        : await _client.postUrl(uri);
    Accounts.instance.yandexHeaders.forEach(req.headers.set);
    req.headers.set('Accept', 'application/json');
    if (form != null) {
      req.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      req.write(form);
    }
    final res = await req.close().timeout(const Duration(seconds: 20));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw YandexError(res.statusCode);
    }
    return text;
  }

  static Future<Object?> _get(String path, {String? form}) async {
    final text = await send('$_host$path', form: form);
    final json = jsonDecode(text);
    if (json is! Map) throw const YandexError(0);
    return json['result'];
  }

  /// Everything the link holds, in Yandex's order.
  static Future<YandexList> open(YandexLink link) async {
    final result = await _get(link.path);
    final rows = <ExternalTrack>[];
    String title = link.kind;
    String? cover;
    if (result is List) {
      // A single track.
      for (final o in result) {
        if (o is Map) rows.addAll([?_track(o)]);
      }
      if (rows.isNotEmpty) {
        title = rows.first.title;
        cover = rows.first.cover;
      }
    } else if (result is Map) {
      title = '${result['title'] ?? link.kind}'.trim();
      cover = _art(
        (result['cover'] as Map?)?['uri'] ??
            result['coverUri'] ??
            result['ogImage'],
      );
      if (result['volumes'] is List) {
        // An album: discs of tracks.
        for (final disc in result['volumes'] as List) {
          for (final o in disc as List) {
            if (o is Map) rows.addAll([?_track(o)]);
          }
        }
      } else {
        // A playlist. Big ones list some rows by id only: fetch those.
        final entries = result['tracks'] as List? ?? const [];
        final bare = <String>[];
        final byKey = <String, ExternalTrack>{};
        final order = <String>[];
        for (final e in entries) {
          if (e is! Map) continue;
          final full = e['track'];
          final key = '${e['id'] ?? (full is Map ? full['id'] : '')}';
          order.add(key);
          if (full is Map) {
            if (_track(full) case final t?) byKey[key] = t;
          } else if (key.isNotEmpty) {
            bare.add(e['albumId'] == null ? key : '$key:${e['albumId']}');
          }
        }
        for (var i = 0; i < bare.length; i += 100) {
          final part = bare.skip(i).take(100).join(',');
          final more = await _get(
            '/tracks',
            form: 'track-ids=${Uri.encodeQueryComponent(part)}',
          );
          for (final o in more as List? ?? const []) {
            if (o is Map) {
              if (_track(o) case final t?) byKey[t.id] = t;
            }
          }
        }
        rows.addAll([for (final k in order) ?byKey[k]]);
      }
      cover ??= rows.isEmpty ? null : rows.first.cover;
    }
    if (rows.isEmpty) throw const YandexError(-1);
    return (
      title: title.isEmpty ? link.kind : title,
      cover: cover,
      tracks: rows,
    );
  }

  static String? _art(Object? uri) {
    if (uri is! String || uri.trim().isEmpty) return null;
    final u = uri.trim().replaceAll('%%', '400x400');
    if (u.startsWith('https://')) return u;
    if (u.startsWith('http://')) return 'https://${u.substring(7)}';
    if (u.startsWith('//')) return 'https:$u';
    return 'https://$u';
  }

  static ExternalTrack? _track(Map o) {
    final title = '${o['title'] ?? ''}'.trim();
    var artist = [
      for (final a in o['artists'] as List? ?? const [])
        if (a is Map && '${a['name'] ?? ''}'.trim().isNotEmpty)
          '${a['name']}'.trim(),
    ].join(', ');
    if (artist.isEmpty) artist = '${o['ugcArtistName'] ?? ''}'.trim();
    if (title.isEmpty || artist.isEmpty) return null;
    final albums = o['albums'] as List?;
    final album = albums == null || albums.isEmpty ? null : albums.first;
    return ExternalTrack(
      id: '${o['id'] ?? o['realId'] ?? title}',
      title: title,
      artist: artist,
      seconds: ((o['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000,
      album: album is Map ? album['title'] as String? : null,
      cover: _art(o['coverUri'] ?? (album is Map ? album['coverUri'] : null)),
      direct: Accounts.yaTrack(o),
    );
  }

  static Future<List<Track>> _search(String query) async {
    final found = await Future.wait([
      if (Streaming.youtubeEnabled)
        Streaming.youtubeSearch(query).catchError((_) => <Track>[]),
      Streaming.soundcloudSearch(query).catchError((_) => <Track>[]),
    ]);
    return [for (final l in found) ...l];
  }

  /// The same recording in the app's sources, or null. Strict on purpose: a
  /// near miss would put the wrong song into the playlist for good.
  static Future<Track?> find(ExternalTrack row) async {
    final probe = Track(
      0,
      row.title,
      row.artist,
      'Яндекс',
      row.seconds,
      row.style,
      endpoint: 'probe',
    );
    final query = '${row.artist.split(',').first} ${row.title}';
    final match = Streaming.verifiedMatch(probe, await search(query));
    if (match == null) return null;
    if (match.art != null || row.cover == null) return match;
    // Keep Yandex's cover when the source has none.
    return Track.fromJson(match.toJson()..['art'] = row.cover);
  }

  /// Whether imported tracks come straight from Yandex: it is a source.
  @visibleForTesting
  static bool Function() direct = () => Source.yandexOn;

  /// Finds every row, four at a time, calling [changed] as each settles.
  /// With Yandex as a source, its own tracks are taken as they are and
  /// only the ones it cannot play are searched for elsewhere.
  /// Stops early when [stopped] says so.
  static Future<void> findAll(
    List<ExternalTrack> rows, {
    required VoidCallback changed,
    required bool Function() stopped,
  }) async {
    if (direct()) {
      for (final r in rows) {
        if (r.direct case final t?) {
          r.match = t;
          r.state = MatchState.found;
        }
      }
      changed();
      rows = [
        for (final r in rows)
          if (r.match == null) r,
      ];
    }
    var next = 0;
    Future<void> worker() async {
      while (next < rows.length && !stopped()) {
        final row = rows[next++];
        row.state = MatchState.searching;
        changed();
        try {
          row.match = await find(row).timeout(const Duration(seconds: 20));
        } catch (e) {
          debugPrint('yandex import: ${row.title}: $e');
        }
        if (stopped()) return;
        row.state = row.match == null ? MatchState.missing : MatchState.found;
        changed();
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
  }
}

/// Why a link did not open, in words.
class YandexError implements Exception {
  const YandexError(this.status);
  final int status;

  String get message => switch (status) {
    451 =>
      'Яндекс Музыка не открывается из этой страны. '
          'Включите российский IP или VPN и попробуйте ещё раз',
    401 || 403 => 'Плейлист закрыт. Откройте к нему доступ в Яндекс Музыке',
    404 => 'Ничего не нашлось по этой ссылке',
    -1 => 'По ссылке нет треков',
    _ => 'Яндекс Музыка не ответила',
  };

  @override
  String toString() => 'YandexError($status)';
}
