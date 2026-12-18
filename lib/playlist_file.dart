import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cover.dart' show CoverStyle;
import 'data.dart';
import 'dotify_import.dart';
import 'streaming.dart';
import 'yandex_import.dart';

/// A playlist as a file, to send to a friend or keep: a `.muse`, which is
/// JSON anyone can read.
///
/// ```json
/// {"muse": "playlist", "version": 1, "title": "Ночная дорога",
///  "made": "2026-12-18T16:40:00.000Z", "count": 2,
///  "tracks": [{"title": "Группа крови", "artist": "Кино", "seconds": 287,
///              "art": "https://…", "endpoint": "yt:…", "provider": "YouTube"}]}
/// ```
///
/// Each track keeps where it plays from, so on another phone with Muse it
/// plays straight away; a track that cannot (the sender's own files, a
/// service the receiver has not connected) is found again by its name,
/// artist and length. Nothing personal travels: no account tokens.
class MuseFile {
  static const extension = 'muse';
  static const _channel = MethodChannel('muse/share');

  /// Writes the playlist. [now] is for tests.
  static String encode(String title, List<Track> tracks, {DateTime? now}) {
    final list = [
      for (final t in tracks)
        {
          'id': t.id,
          'title': t.title,
          'artist': t.artist,
          'seconds': t.seconds,
          // The drawn cover a song without a picture gets, so it looks
          // the same on the friend's phone.
          'cover': t.cover.name,
          if (t.genre.isNotEmpty) 'genre': t.genre,
          if (t.art case final art? when art.startsWith('http')) 'art': art,
          'album': ?t.releaseName,
          // The sender's own files stay on the sender's phone.
          if (_travels(t)) ...{
            'endpoint': t.endpoint,
            if (t.provider != null) 'provider': t.provider,
            if (t.format != null) 'format': t.format,
            if (t.hls) 'hls': true,
            // SoundCloud's per-track key comes with the public search.
            if (t.auth != null && _soundcloud(t.endpoint!)) 'auth': t.auth,
          },
        },
    ];
    return const JsonEncoder.withIndent(' ').convert({
      'muse': 'playlist',
      'version': 1,
      'title': title.trim(),
      'made': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'count': list.length,
      'tracks': list,
    });
  }

  static bool _soundcloud(String e) => e.contains('soundcloud.com');

  static bool _travels(Track t) {
    final e = t.endpoint;
    return e != null && e != 'probe' && !e.startsWith('local:');
  }

  /// A name for the file: the playlist's, with nothing a phone dislikes.
  static String fileName(String title) {
    var name = title
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty || name.startsWith('.')) name = 'Плейлист $name'.trim();
    if (name.length > 80) name = name.substring(0, 80).trim();
    return '$name.$extension';
  }

  /// Whether this phone can play [t] as it is.
  static bool plays(Track t) {
    final e = t.endpoint ?? '';
    if (e.isEmpty || e == 'probe' || e.startsWith('local:')) return false;
    if (e.startsWith('ya:')) return Source.yandexOn;
    if (e.startsWith('vk:')) return Source.vkOn;
    if (e.startsWith('yt:')) return Streaming.youtubeEnabled;
    return true;
  }

  /// The playlist in a file Muse understands: its own, or Dotify's.
  static YandexList read(String text) {
    final clean = text.startsWith('\ufeff') ? text.substring(1) : text;
    Object? json;
    try {
      json = jsonDecode(clean);
    } on FormatException {
      throw const DotifyError.notPlaylist();
    }
    if (json is! Map || json['muse'] != 'playlist') {
      return DotifyFile.read(clean);
    }
    final rows = <ExternalTrack>[];
    for (final o in json['tracks'] as List? ?? const []) {
      if (o is! Map) continue;
      if (_row(o) case final r?) rows.add(r);
    }
    if (rows.isEmpty) throw const DotifyError.empty();
    final title = '${json['title'] ?? ''}'.trim();
    return (
      title: title.isEmpty ? 'Плейлист' : title,
      cover: rows.map((r) => r.cover).nonNulls.firstOrNull,
      tracks: rows,
    );
  }

  static ExternalTrack? _row(Map o) {
    final title = '${o['title'] ?? ''}'.trim();
    final artist = '${o['artist'] ?? ''}'.trim();
    if (title.isEmpty || artist.isEmpty) return null;
    final seconds = (o['seconds'] as num?)?.round() ?? 0;
    final art =
        o['art'] is String && (o['art'] as String).startsWith('https://')
        ? o['art'] as String
        : null;
    final album = o['album'] is String ? o['album'] as String : null;
    final endpoint = o['endpoint'];
    Track? track;
    if (endpoint is String &&
        endpoint.isNotEmpty &&
        !endpoint.startsWith('local:')) {
      final id = o['id'] is int
          ? o['id'] as int
          : endpoint.hashCode & 0x3fffffff;
      track = Track(
        id,
        title,
        artist,
        o['genre'] is String ? o['genre'] as String : 'Музыка',
        seconds,
        CoverStyle.values.asNameMap()[o['cover']] ??
            CoverStyle.values[id % CoverStyle.values.length],
        art: art,
        endpoint: endpoint,
        auth: o['auth'] is String ? o['auth'] as String : null,
        hls: o['hls'] == true,
        format: o['format'] is String ? o['format'] as String : null,
        provider: o['provider'] is String ? o['provider'] as String : null,
        releaseName: album,
      );
    }
    return ExternalTrack(
      id: endpoint is String ? endpoint : '$artist — $title',
      title: title,
      artist: artist,
      seconds: seconds,
      album: album,
      cover: art,
      direct: track,
    );
  }

  /// The system's share sheet, the save dialog and the picker: replaceable
  /// in tests. Each answers true when done, null when the user backed out,
  /// `error` otherwise; the picker answers with the file's text.
  @visibleForTesting
  static Future<Object?> Function(String method, Map<String, String> args)
  native = _native;

  static Future<Object?> _native(
    String method,
    Map<String, String> args,
  ) async {
    try {
      return await _channel.invokeMethod<Object>(method, args);
    } on PlatformException catch (e) {
      debugPrint('muse file: $e');
      return 'error';
    } on MissingPluginException {
      return 'error';
    }
  }

  /// Sends the playlist as a file. False when it did not work.
  static Future<bool> share(String title, List<Track> tracks) async =>
      await native('playlistShare', {
        'name': fileName(title),
        'text': encode(title, tracks),
      }) ==
      true;

  /// Saves the playlist where the user chooses. Null when they backed out.
  static Future<bool?> save(String title, List<Track> tracks) async {
    final got = await native('playlistSave', {
      'name': fileName(title),
      'text': encode(title, tracks),
    });
    return got == null ? null : got == true;
  }

  /// Reads what the native side handed over: `{text}`, `big` or `error`.
  static YandexList fromNative(Object? got) {
    if (got is Map && got['text'] is String) return read(got['text'] as String);
    if (got == 'big') throw const DotifyError.big();
    throw const DotifyError.unreadable();
  }

  /// Lets the user pick a playlist file. Null when they backed out.
  static Future<YandexList?> pick() async {
    final got = await native('playlistFile', const {});
    if (got == null) return null;
    return fromNative(got);
  }
}
