import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'yandex_import.dart';

/// A playlist file saved by Dotify («В файл» in a playlist's menu): a
/// `.dotifyplaylist`, which is the playlist written out as JSON — a title,
/// a cover and the tracks with their names, artists and lengths. Muse reads
/// those and finds each song in its own sources, as with a Spotify link.
class DotifyFile {
  static const _channel = MethodChannel('muse/share');

  /// The system picker, replaceable in tests: the file's text, null when
  /// the user backed out, `big` or `error` when it could not be read.
  @visibleForTesting
  static Future<Object?> Function() choose = _choose;

  static Future<Object?> _choose() async {
    try {
      final answer = await _channel.invokeMethod<Object>('playlistFile');
      if (answer is Map) return '${answer['text'] ?? ''}';
      return answer == null ? null : '$answer';
    } on PlatformException catch (e) {
      debugPrint('dotify file: $e');
      return 'error';
    }
  }

  /// Lets the user pick a file and reads it. Null when they backed out.
  static Future<YandexList?> pick() async {
    final got = await choose();
    if (got == null) return null;
    if (got is! String || got == 'error') throw const DotifyError.unreadable();
    if (got == 'big') throw const DotifyError.big();
    return read(got);
  }

  /// The playlist in [text]. Takes the file as Dotify writes it, a bare list
  /// of tracks, and a `{playlists: [...]}` wrapper with every list joined.
  static YandexList read(String text) {
    Object? json;
    try {
      json = jsonDecode(text.startsWith('\ufeff') ? text.substring(1) : text);
    } on FormatException {
      throw const DotifyError.notPlaylist();
    }
    final lists = switch (json) {
      final List l => [
        {'tracks': l},
      ],
      final Map m when m['tracks'] is List => [m],
      final Map m when m['playlists'] is List => [
        for (final p in m['playlists'] as List)
          if (p is Map && p['tracks'] is List) p,
      ],
      final Map m when m['playlist'] is Map => [m['playlist'] as Map],
      _ => const <Map>[],
    };
    if (lists.isEmpty) throw const DotifyError.notPlaylist();
    final rows = <ExternalTrack>[];
    final seen = <String>{};
    for (final l in lists) {
      for (final o in l['tracks'] as List) {
        if (o is! Map) continue;
        final row = _track(o['track'] is Map ? o['track'] as Map : o);
        if (row == null) continue;
        // A song added twice would land in the playlist twice: once is enough.
        final key =
            '${row.artist.toLowerCase()}\u0000${row.title.toLowerCase()}';
        if (seen.add(key)) rows.add(row);
      }
    }
    if (rows.isEmpty) throw const DotifyError.empty();
    final first = lists.first;
    final title = lists.length == 1
        ? _text(first['title'] ?? first['name'])
        : '';
    return (
      title: title.isEmpty ? 'Из Dotify' : title,
      cover: _art(first['cover_art'] ?? first['cover']) ?? rows.first.cover,
      tracks: rows,
    );
  }

  static String _text(Object? v) => v is String ? v.trim() : '';

  static String? _art(Object? v) {
    final s = _text(v);
    if (s.startsWith('https://')) return s;
    if (s.startsWith('http://')) return 'https://${s.substring(7)}';
    if (s.startsWith('//')) return 'https:$s';
    // data: pictures and local paths of the computer that wrote the file.
    return null;
  }

  static ExternalTrack? _track(Map o) {
    final title = _text(o['title'] ?? o['name']);
    final names = [
      for (final a in o['artists'] as List? ?? const [])
        if (a is Map && _text(a['name']).isNotEmpty)
          _text(a['name'])
        else if (a is String && a.trim().isNotEmpty)
          a.trim(),
    ];
    final artist = names.isNotEmpty
        ? names.join(', ')
        : _text(
            o['artist'] is Map ? (o['artist'] as Map)['name'] : o['artist'],
          );
    if (title.isEmpty || artist.isEmpty) return null;
    // Dotify keeps seconds; some lists carry milliseconds instead.
    final raw = o['duration'] ?? o['duration_ms'];
    var length = raw is num ? raw : num.tryParse('${raw ?? ''}') ?? 0;
    if ((o['duration'] == null && o['duration_ms'] != null) || length > 36000) {
      length = length / 1000;
    }
    final album = o['album'];
    return ExternalTrack(
      id: '${o['source'] ?? 'dotify'}:${o['id'] ?? '$artist $title'}',
      title: title,
      artist: artist,
      seconds: length.round(),
      album: album is Map
          ? _text(album['title'] ?? album['name'])
          : _text(album),
      cover: _art(o['cover_art'] ?? o['cover']),
    );
  }
}

/// Why a file did not open, in words.
class DotifyError implements Exception {
  const DotifyError._(this.message);
  const DotifyError.notPlaylist()
    : this._(
        'Это не плейлист Dotify. Нужен файл .dotifyplaylist — '
        'в Dotify: меню плейлиста → «В файл»',
      );
  const DotifyError.empty() : this._('В файле нет треков');
  const DotifyError.big() : this._('Файл больше 16 МБ — это не плейлист');
  const DotifyError.unreadable() : this._('Не получилось прочитать файл');

  final String message;

  @override
  String toString() => 'DotifyError($message)';
}
