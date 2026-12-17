import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'cover.dart' show CoverStyle;
import 'data.dart';
import 'downloads.dart';

/// One picked file, waiting in the staging folder until the user looks it
/// over: the title, artist and cover can still change, or it can be left
/// out altogether.
class ImportDraft {
  ImportDraft._(
    this._raw, {
    required this.title,
    required this.artist,
    required this.seconds,
    required this.bytes,
    required this.name,
    required this.seed,
    this.cover,
    this.album,
    this.genre,
    this.format,
    this.fromVideo = false,
  });

  final Map _raw;
  String title, artist;

  /// A picture on the phone: the one inside the file or one the user chose.
  String? cover;
  final int seconds, bytes, seed;
  final String name;
  final String? album, genre, format;

  /// The sound was cut out of a video.
  final bool fromVideo;
  bool keep = true;

  CoverStyle get style => CoverStyle.values[seed % CoverStyle.values.length];
  String get audio => _raw['path'] as String;
}

/// What came back from the picker: the drafts, and what could not be used.
class ImportBatch {
  ImportBatch._(this.staging);
  final Directory staging;
  final drafts = <ImportDraft>[];
  int notAudio = 0, big = 0, failed = 0, twins = 0, silent = 0;

  List<ImportDraft> get kept => [
    for (final d in drafts)
      if (d.keep) d,
  ];

  /// What was skipped, in words; null when everything came through.
  String? get skipped {
    final parts = [
      if (twins > 0) 'уже есть: $twins',
      if (notAudio > 0) 'не аудио: $notAudio',
      if (silent > 0) 'видео без звука: $silent',
      if (big > 0) 'больше 1 ГБ: $big',
      if (failed > 0) 'не прочитались: $failed',
    ];
    return parts.isEmpty ? null : 'Пропущено — ${parts.join(', ')}';
  }
}

/// The user's own audio files, brought in from the phone. They live beside
/// the downloads (same folder layout, same playback path), so they play
/// offline, show up in the offline catalogue and survive restarts; they
/// only differ by an endpoint starting with `local:`.
class Imports extends ChangeNotifier {
  Imports._();
  static final instance = Imports._();

  static const _channel = MethodChannel('muse/share');
  static const prefix = 'local:';

  /// Formats the phone can usually decode.
  static const formats = 'MP3, FLAC, M4A, AAC, OGG, Opus, WAV, AMR';

  bool busy = false;

  /// Whether the files being read now are videos, whose sound is cut out.
  bool video = false;

  /// Files finished, files picked, and how far into the current one.
  int done = 0, total = 0, percent = 0;

  /// Why the last [pick] gave nothing, if it was not the user backing out.
  String? lastError;

  static bool isLocal(Track t) => t.endpoint?.startsWith(prefix) == true;

  List<Track> get tracks {
    final list = Downloads.instance.saved.values.where(isLocal).toList();
    list.sort((a, b) => a.id.compareTo(b.id)); // Newest first: ids fall.
    return list;
  }

  /// Opens the system picker and copies every chosen file into a staging
  /// folder. Null when the user backed out or nothing could be used (then
  /// [lastError] says why).
  Future<ImportBatch?> pick({bool video = false}) async {
    lastError = null;
    if (busy) return null;
    final d = Downloads.instance;
    final staging = Directory('${d.root.path}/.import');
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'importProgress' && call.arguments is List) {
        final a = call.arguments as List;
        done = a[0] as int;
        total = a[1] as int;
        percent = a.length > 2 ? a[2] as int : 0;
        notifyListeners();
      }
    });
    Object? answer;
    try {
      busy = true;
      this.video = video;
      done = 0;
      total = 0;
      percent = 0;
      notifyListeners();
      if (await staging.exists()) await staging.delete(recursive: true);
      answer = await _channel.invokeMethod<Object>('importAudio', {
        'dir': staging.path,
        'video': video,
      });
    } on PlatformException catch (e) {
      debugPrint('import: $e');
      answer = 'error';
    } finally {
      busy = false;
      notifyListeners();
    }
    if (answer == null) return null;
    if (answer is! List) {
      lastError = 'Не удалось открыть файлы';
      return null;
    }
    final batch = ImportBatch._(staging);
    for (final raw in answer) {
      if (raw is! Map) continue;
      final error = raw['error'];
      if (error == 'notAudio') {
        batch.notAudio++;
      } else if (error == 'big') {
        batch.big++;
      } else if (error == 'silent') {
        batch.silent++;
      } else if (error != null) {
        batch.failed++;
      } else {
        final draft = _draft(raw);
        final known = [
          for (final t in tracks) (t.title, t.artist, t.seconds),
          for (final o in batch.drafts) (o.title, o.artist, o.seconds),
        ];
        if (known.contains((draft.title, draft.artist, draft.seconds))) {
          batch.twins++;
          await _forget(draft);
        } else {
          batch.drafts.add(draft);
        }
      }
    }
    if (batch.drafts.isEmpty) {
      lastError =
          batch.skipped ??
          (video ? 'В видео не нашлось звука' : 'Не нашлось аудио');
      await discard(batch);
      return null;
    }
    return batch;
  }

  ImportDraft _draft(Map raw) {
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
    if (title.isEmpty) title = 'Без названия';
    if (artist.isEmpty) artist = 'Неизвестный исполнитель';
    String? text(String key) {
      final v = '${raw[key] ?? ''}'.trim();
      return v.isEmpty ? null : v;
    }

    return ImportDraft._(
      raw,
      title: title,
      artist: artist,
      seconds: ((raw['ms'] as num? ?? 0) / 1000).round(),
      bytes: raw['bytes'] as int? ?? 0,
      name: name,
      seed: '${raw['path']}'.hashCode.abs(),
      cover: raw['art'] as String?,
      album: text('album'),
      genre: text('genre'),
      format: _format('${raw['mime'] ?? ''}', ext),
      fromVideo: raw['video'] == true,
    );
  }

  Future<void> _forget(ImportDraft d) async {
    for (final p in [d.audio, d.cover]) {
      if (p == null) continue;
      try {
        await File(p).delete();
      } catch (_) {}
    }
  }

  /// Lets the user choose a picture from the phone for [draft]. False when
  /// nothing was chosen; throws when the picture could not be read.
  Future<bool> chooseCover(ImportDraft draft, ImportBatch batch) async {
    final src = await _channel.invokeMethod<String>('wavePhoto');
    if (src == null) return false;
    if (src == 'error') throw const FormatException();
    try {
      final png = await _square(src, 800);
      final out = File(
        '${batch.staging.path}/cover-${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(png, flush: true);
      draft.cover = out.path;
      return true;
    } finally {
      try {
        await File(src).delete();
      } catch (_) {}
    }
  }

  /// Crops a picture to its centre square, no larger than [side].
  static Future<Uint8List> _square(String path, int side) async {
    final bytes = await ui.ImmutableBuffer.fromFilePath(path);
    final desc = await ui.ImageDescriptor.encoded(bytes);
    final ratio = math.min(1.0, side / math.min(desc.width, desc.height));
    final codec = await desc.instantiateCodec(
      targetWidth: math.max(1, (desc.width * ratio).round()),
      targetHeight: math.max(1, (desc.height * ratio).round()),
    );
    final image = (await codec.getNextFrame()).image;
    try {
      final edge = math.min(image.width, image.height).toDouble();
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        image,
        ui.Rect.fromCenter(
          center: ui.Offset(image.width / 2, image.height / 2),
          width: edge,
          height: edge,
        ),
        ui.Rect.fromLTWH(0, 0, edge, edge),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final square = await recorder.endRecording().toImage(
        edge.round(),
        edge.round(),
      );
      try {
        final data = await square.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw const FormatException();
        return data.buffer.asUint8List();
      } finally {
        square.dispose();
      }
    } finally {
      image.dispose();
      codec.dispose();
      desc.dispose();
      bytes.dispose();
    }
  }

  /// Keeps the drafts still marked [ImportDraft.keep] and throws the rest
  /// away. Returns the new tracks in the order they were shown.
  Future<List<Track>> commit(ImportBatch batch) async {
    final d = Downloads.instance;
    final out = <Track>[];
    for (final draft in batch.drafts) {
      if (!draft.keep) {
        await _forget(draft);
        continue;
      }
      try {
        out.add(await _store(draft, d));
      } catch (e) {
        debugPrint('import: $e');
        await _forget(draft);
      }
    }
    await discard(batch);
    d.notifyListeners();
    notifyListeners();
    return out;
  }

  /// Drops everything still in the staging folder.
  Future<void> discard(ImportBatch batch) async {
    try {
      if (await batch.staging.exists()) {
        await batch.staging.delete(recursive: true);
      }
    } catch (_) {}
  }

  int _last = 0;

  Future<Track> _store(ImportDraft draft, Downloads d) async {
    // Negative and falling, so imports never meet catalogue ids and the
    // newest sorts first; two in the same microsecond still differ.
    final id = math.min(-DateTime.now().microsecondsSinceEpoch, _last - 1);
    _last = id;
    final dir = Directory('${d.root.path}/$id');
    await dir.create(recursive: true);
    await File(draft.audio).rename('${dir.path}/audio.bin');
    String? art;
    if (draft.cover case final cover?) {
      final ext = cover.endsWith('.png') ? 'png' : 'jpg';
      final moved = await File(cover).rename('${dir.path}/art.$ext');
      art = Uri.file(moved.path).toString();
    }
    final title = draft.title.trim(), artist = draft.artist.trim();
    final track = Track(
      id,
      title.isEmpty ? 'Без названия' : title,
      artist.isEmpty ? 'Неизвестный исполнитель' : artist,
      draft.genre ?? 'Мои файлы',
      draft.seconds,
      draft.style,
      art: art,
      endpoint: '$prefix${draft.name}',
      format: draft.format,
      provider: 'Файл',
      releaseName: draft.album,
    );
    await _write(dir, track, draft.bytes);
    d.locations[id] = d.root;
    d.saved[id] = track;
    d.sizes[id] = draft.bytes;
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
