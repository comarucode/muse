import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cover.dart' show CoverStyle;
import 'data.dart';
import 'downloads.dart';

/// The user's own audio files, brought in from the phone. They live beside
/// the downloads (same folder layout, same playback path), so they play
/// offline, show up in the offline catalogue and survive restarts; they
/// only differ by an endpoint starting with `local:`.
class Imports extends ChangeNotifier {
  Imports._();
  static final instance = Imports._();

  static const _channel = MethodChannel('muse/share');
  static const prefix = 'local:';

  /// Formats the phone can usually decode; shown in the empty state.
  static const formats = 'MP3, FLAC, M4A, AAC, OGG, Opus, WAV, AMR';

  bool busy = false;
  int done = 0, total = 0;

  static bool isLocal(Track t) => t.endpoint?.startsWith(prefix) == true;

  List<Track> get tracks {
    final list = Downloads.instance.saved.values.where(isLocal).toList();
    list.sort((a, b) => a.id.compareTo(b.id)); // Newest first: ids fall.
    return list;
  }

  /// Opens the system picker and brings in every chosen file. Returns what
  /// happened, in words, or null when the user backed out.
  Future<String?> pick() async {
    if (busy) return null;
    final d = Downloads.instance;
    final staging = Directory('${d.root.path}/.import');
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'importProgress' && call.arguments is List) {
        final a = call.arguments as List;
        done = a[0] as int;
        total = a[1] as int;
        notifyListeners();
      }
    });
    Object? answer;
    try {
      busy = true;
      done = 0;
      total = 0;
      notifyListeners();
      answer = await _channel.invokeMethod<Object>('importAudio', staging.path);
    } on PlatformException catch (e) {
      debugPrint('import: $e');
      answer = 'error';
    } finally {
      busy = false;
      notifyListeners();
    }
    if (answer == null) return null;
    if (answer is! List) return 'Не удалось открыть файлы';
    final added = <Track>[];
    var notAudio = 0, big = 0, failed = 0, twins = 0;
    for (final raw in answer) {
      if (raw is! Map) continue;
      final error = raw['error'];
      if (error != null) {
        if (error == 'notAudio') {
          notAudio++;
        } else if (error == 'big') {
          big++;
        } else {
          failed++;
        }
        continue;
      }
      try {
        final t = await _keep(raw, d);
        if (t == null) {
          twins++;
        } else {
          added.add(t);
        }
      } catch (e) {
        debugPrint('import: $e');
        failed++;
        await _drop(raw);
      }
    }
    if (await staging.exists()) {
      unawaited(staging.delete(recursive: true).catchError((_) => staging));
    }
    d.notifyListeners();
    notifyListeners();
    final parts = [
      if (added.isNotEmpty) 'Добавлено: ${added.length}',
      if (twins > 0) 'уже были: $twins',
      if (notAudio > 0) 'не аудио: $notAudio',
      if (big > 0) 'больше 1 ГБ: $big',
      if (failed > 0) 'не прочитались: $failed',
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  Future<void> _drop(Map raw) async {
    for (final key in ['path', 'art']) {
      final p = raw[key];
      if (p is String) {
        try {
          await File(p).delete();
        } catch (_) {}
      }
    }
  }

  /// Moves one picked file into its own folder and registers it. Null when
  /// the same song is already there.
  Future<Track?> _keep(Map raw, Downloads d) async {
    final name = '${raw['name'] ?? 'audio'}';
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot + 1).toUpperCase() : null;
    var title = '${raw['title'] ?? ''}'.trim();
    var artist = '${raw['artist'] ?? raw['albumArtist'] ?? ''}'.trim();
    // Files without tags are often named "Artist - Title".
    if (title.isEmpty) {
      final split = stem.split(RegExp(r'\s+[-–—]\s+'));
      if (split.length >= 2 && artist.isEmpty) {
        artist = split.first.trim();
        title = split.sublist(1).join(' - ').trim();
      } else {
        title = stem.replaceAll('_', ' ').trim();
      }
    }
    if (artist.isEmpty) artist = 'Неизвестный исполнитель';
    final seconds = ((raw['ms'] as num? ?? 0) / 1000).round();
    for (final t in tracks) {
      if (t.title == title && t.artist == artist && t.seconds == seconds) {
        await _drop(raw);
        return null;
      }
    }
    final id = -DateTime.now().microsecondsSinceEpoch;
    final dir = Directory('${d.root.path}/$id');
    await dir.create(recursive: true);
    await File(raw['path'] as String).rename('${dir.path}/audio.bin');
    String? art;
    if (raw['art'] is String) {
      final moved = await File(raw['art'] as String)
          .rename('${dir.path}/art.jpg');
      art = Uri.file(moved.path).toString();
    }
    final format = _format('${raw['mime'] ?? ''}', ext);
    final track = Track(
      id,
      title,
      artist,
      '${raw['genre'] ?? 'Мои файлы'}',
      seconds,
      CoverStyle.values[id.abs() % CoverStyle.values.length],
      art: art,
      endpoint: '$prefix$name',
      format: format,
      provider: 'Файл',
      releaseName: raw['album'] as String?,
    );
    await _write(dir, track, raw['bytes'] as int? ?? 0);
    d.locations[id] = d.root;
    d.saved[id] = track;
    d.sizes[id] = raw['bytes'] as int? ?? 0;
    return track;
  }

  static String? _format(String mime, String? ext) {
    final m = mime.toLowerCase();
    if (m.contains('flac')) return 'FLAC';
    if (m.contains('mpeg') && !m.contains('mp4')) return 'MP3';
    if (m.contains('opus')) return 'Opus';
    if (m.contains('vorbis') || m.contains('ogg')) return 'OGG';
    if (m.contains('wav')) return 'WAV';
    if (m.contains('mp4') || m.contains('aac') || m.contains('m4a')) {
      return ext == 'M4A' || ext == 'AAC' ? ext : 'AAC';
    }
    return ext;
  }

  Future<void> _write(Directory dir, Track t, int bytes) =>
      File('${dir.path}/track.json').writeAsString(
        jsonEncode({'track': t.toJson(), 'bytes': bytes}),
        flush: true,
      );

  /// Changes the title and artist the app shows; the file stays as it is.
  Future<void> rename(Track t, String title, String artist) async {
    final d = Downloads.instance;
    if (!isLocal(t) || !d.saved.containsKey(t.id)) return;
    final m = t.toJson()
      ..['title'] = title.trim().isEmpty ? t.title : title.trim()
      ..['artist'] = artist.trim().isEmpty ? t.artist : artist.trim();
    final fresh = Track.fromJson(m);
    await _write(
      Directory('${d.root.path}/${t.id}'),
      fresh,
      d.sizes[t.id] ?? 0,
    );
    d.saved[t.id] = fresh;
    d.notifyListeners();
    notifyListeners();
  }
}
