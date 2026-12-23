import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'data.dart';
import 'store.dart';
import 'streaming.dart';

class Downloads extends ChangeNotifier {
  static final instance = Downloads();
  late Directory root;
  Directory? card;
  bool useCard = false, wifi = false, connected = false;
  int mobileQuality = 1, wifiQuality = 2, phoneFree = 0, cardFree = 0;
  int get quality => wifi ? wifiQuality : mobileQuality;
  final locations = <int, Directory>{};
  bool get missing => useCard && card == null;
  bool scanning = false;
  int get cardBytes => sizes.entries
      .where((e) => locations[e.key]?.path == card?.path)
      .fold(0, (s, e) => s + e.value);
  Directory location(int id) => locations[id] ?? root;
  Future<void> refreshDevice() async {
    if (scanning) return;
    scanning = true;
    try {
      final f = File('${root.parent.path}/device.json');
      if (!await f.exists()) return;
      final data = jsonDecode(await f.readAsString());
      wifi = data['wifi'] == true;
      connected = data['connected'] == true;
      phoneFree = data['phone'] ?? 0;
      cardFree = data['free'] ?? 0;
      final sd = data['sd'] as String?;
      if (card?.path != sd) {
        if (card != null) {
          if (active != null && writingTo == card?.path) stop();
          for (final id in locations.keys.toList()) {
            if (locations[id]?.path == card?.path) {
              saved.remove(id);
              sizes.remove(id);
              locations.remove(id);
            }
          }
          card = null;
        }
        if (sd != null) {
          final target = Directory(sd);
          await target.create(recursive: true);
          await _scan(target);
          card = target;
        }
      }
    } catch (e) {
      debugPrint('download storage: $e');
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  Future<void> clearAll() async {
    cancel([...queue.values, ...failedTracks.values]);
    // The user's own files are not downloads: keep them.
    await remove(
      saved.values.where((t) => t.endpoint?.startsWith('local:') != true),
    );
  }

  final failedTracks = <int, Track>{};
  final saved = <int, Track>{},
      queue = <int, Track>{},
      errors = <int, String>{};
  final sizes = <int, int>{};
  int get bytes => sizes.values.fold(0, (a, b) => a + b);
  bool offline = false, paused = false;
  int limit = 0;
  int? active;
  String? writingTo;
  double progress = 0;
  int transferred = 0;
  bool retrying = false;
  String status(int id) {
    if (errors[id] != null) return errors[id]!;
    if (missing) return 'Ожидание SD-карты';
    if (offline || paused) return 'На паузе';
    if (id != active) return 'В очереди';
    if (transferred == 0 && progress == 0)
      return retrying ? 'Повторное подключение' : 'Подключение';
    final bytes = transferred < 1048576
        ? '${(transferred / 1024).ceil()} КБ'
        : '${(transferred / 1048576).toStringAsFixed(1)} МБ';
    return progress == 0 ? bytes : '${(progress * 100).floor()}%  ·  $bytes';
  }

  HttpClient? client;
  bool running = false;
  int epoch = 0;
  File file(int id) => File(
    '${location(id).path}/$id/${saved[id]!.hls ? "audio.m3u8" : "audio.bin"}',
  );
  Future<void> init() async {
    final dir = await Store.channel.invokeMethod<String>('filesDir');
    if (dir == null) return;
    root = Directory('$dir/downloads');
    await root.create(recursive: true);
    final config = await Store.read('downloadPrefs');
    if (config is Map) {
      offline = config['offline'] == true;
      paused = config['paused'] == true;
      limit = config['limit'] ?? 0;
      mobileQuality = (config['mobileQuality'] as int? ?? 1).clamp(0, 2);
      wifiQuality = (config['wifiQuality'] as int? ?? 2).clamp(0, 2);
      useCard = config['useCard'] == true;
      for (final t in Track.listFrom(config['queue'])) {
        queue[t.id] = t;
      }
    }
    await _scan(root);
    await refreshDevice();
    if (Platform.isAndroid) {
      root.parent.watch().where((e) => e.path.contains('/device.')).listen((
        _,
      ) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await refreshDevice();
        unawaited(run());
      }, onError: (_) {});
    } else if (Platform.isIOS) {
      // The iPhone rewrites device.json when the network changes; looked at
      // now and then, since folder watching is not offered there.
      Timer.periodic(const Duration(seconds: 15), (_) async {
        final before = (wifi, connected);
        await refreshDevice();
        if ((wifi, connected) != before) unawaited(run());
      });
    }
    notifyListeners();
    unawaited(run());
  }

  Future<void> _scan(Directory storage) async {
    await for (final d in storage.list()) {
      if (d is! Directory) continue;
      if (d.path.endsWith('.part')) {
        await d.delete(recursive: true);
        continue;
      }
      try {
        final json = jsonDecode(
          await File('${d.path}/track.json').readAsString(),
        );
        final t = Track.fromJson(json['track']);
        if (!await File('${d.path}/${t.hls ? "audio.m3u8" : "audio.bin"}')
            .exists())
          continue;
        if (saved.containsKey(t.id)) continue;
        locations[t.id] = storage;
        saved[t.id] = t;
        sizes[t.id] = json['bytes'];
        queue.remove(t.id);
      } catch (_) {}
    }
  }

  void update() {
    Store.write('downloadPrefs', {
      'offline': offline,
      'paused': paused,
      'limit': limit,
      'mobileQuality': mobileQuality,
      'wifiQuality': wifiQuality,
      'useCard': useCard,
      'queue': [for (final t in queue.values) t.toJson()],
    });
    notifyListeners();
    unawaited(run());
  }

  void add(Iterable<Track> tracks) {
    for (final t in tracks) {
      if (!t.live || t.locked || saved.containsKey(t.id)) continue;
      failedTracks.remove(t.id);
      errors.remove(t.id);
      queue[t.id] = t;
    }
    update();
  }

  void stop() {
    epoch++;
    client?.close(force: true);
  }

  void cancel(Iterable<Track> tracks) {
    for (final t in tracks) {
      queue.remove(t.id);
      failedTracks.remove(t.id);
      errors.remove(t.id);
      if (t.id == active) stop();
    }
    update();
  }

  Future<void> remove(Iterable<Track> tracks) async {
    bool failed = false;
    for (final t in tracks.toList()) {
      if (!saved.containsKey(t.id)) continue;
      try {
        for (final base in [root, if (card != null) card!]) {
          final d = Directory('${base.path}/${t.id}');
          if (await d.exists()) await d.delete(recursive: true);
        }
      } on FileSystemException {
        failed = true;
        continue;
      }
      final released = sizes[t.id] ?? 0;
      if (location(t.id).path == root.path) {
        if (phoneFree > 0) phoneFree += released;
      } else if (cardFree > 0) {
        cardFree += released;
      }
      locations.remove(t.id);
      saved.remove(t.id);
      sizes.remove(t.id);
    }
    notifyListeners();
    if (failed) throw const FileSystemException('Не все файлы удалены');
  }

  Future<void> run() async {
    if (running) return;
    running = true;
    try {
      while (queue.isNotEmpty && !paused && !offline && !missing && !scanning) {
        final dest = useCard ? card! : root;
        final t = queue.values.first;
        final ticket = epoch;
        writingTo = dest.path;
        active = t.id;
        progress = 0;
        transferred = 0;
        retrying = false;
        notifyListeners();
        final dir = Directory('${dest.path}/${t.id}.part');
        try {
          for (int attempt = 0; ; attempt++) {
            try {
              if (attempt > 0) {
                retrying = true;
                transferred = 0;
                progress = 0;
                notifyListeners();
              }
              if (await dir.exists()) await dir.delete(recursive: true);
              await dir.create(recursive: true);
              final profile = quality;
              final source = await Streaming.forDownload(t, profile);
              if (ticket != epoch) throw const FormatException();
              client = HttpClient()
                ..connectionTimeout = const Duration(seconds: 10);
              final updates = Stopwatch()..start();
              final n = await saveAudio(
                client!,
                dir,
                source.url,
                source.hls,
                Streaming.headersFor(t),
                limit == 0 ? null : limit * 1024 * 1024 - bytes,
                (v) {
                  if (ticket != epoch) throw const FormatException();
                  if (v - progress > .009 || v == 1) {
                    progress = v;
                    notifyListeners();
                  }
                },
                quality: profile,
                concurrency: attempt == 0 ? (source.hls ? 6 : 4) : 1,
                received: (n) {
                  if (ticket != epoch) throw const FormatException();
                  final refresh =
                      transferred == 0 || updates.elapsedMilliseconds >= 180;
                  transferred = n;
                  if (refresh) {
                    updates.reset();
                    notifyListeners();
                  }
                },
              );
              await File('${dir.path}/track.json').writeAsString(
                jsonEncode({
                  'track': {
                    ...t.toJson(),
                    'hls': source.hls,
                    'provider': source.info.provider,
                    'format': source.info.format,
                  },
                  'bytes': n,
                }),
                flush: true,
              );
              if (ticket != epoch) throw const FormatException();
              final local = Track.fromJson({
                ...t.toJson(),
                'hls': source.hls,
                'provider': source.info.provider,
                'format': source.info.format,
              });
              await dir.rename('${dest.path}/${t.id}');
              if (ticket != epoch && !queue.containsKey(t.id)) {
                await Directory('${dest.path}/${t.id}').delete(recursive: true);
                break;
              }
              if (dest.path == root.path) {
                if (phoneFree > 0)
                  phoneFree = (phoneFree - n).clamp(0, phoneFree);
              } else if (cardFree > 0) {
                cardFree = (cardFree - n).clamp(0, cardFree);
              }
              locations[t.id] = dest;
              saved[t.id] = local;
              sizes[t.id] = n;
              queue.remove(t.id);
              break;
            } catch (e) {
              if (ticket != epoch ||
                  attempt >= 1 ||
                  e is FormatException ||
                  e is FileSystemException)
                rethrow;
              Streaming.invalidate(t);
            } finally {
              client?.close(force: true);
              client = null;
            }
          }
        } catch (e) {
          if (ticket == epoch) {
            failedTracks[t.id] = t;
            errors[t.id] = e is FormatException && e.message == 'limit'
                ? 'Лимит памяти'
                : e is FileSystemException
                ? 'Ошибка записи'
                : e is SocketException
                ? 'Нет соединения'
                : e is TimeoutException
                ? 'Источник не ответил'
                : e is HttpException && e.message.startsWith('HTTP ')
                ? 'Источник · ${e.message}'
                : e is FormatException
                ? 'Недоступный формат'
                : 'Загрузка не удалась';
            queue.remove(t.id);
          }
        } finally {
          try {
            if (await dir.exists()) await dir.delete(recursive: true);
          } catch (_) {}
          writingTo = null;
          active = null;
          update();
        }
      }
    } finally {
      running = false;
    }
  }
}

String hlsVariant(List<String> lines, int profile) {
  String? chosen;
  int? best;
  int? pending;
  for (final line in lines) {
    if (line.startsWith('#EXT-X-STREAM-INF:')) {
      final fields = line.substring(line.indexOf(':') + 1);
      final match =
          RegExp(r'(?:^|,)AVERAGE-BANDWIDTH=(\d+)').firstMatch(fields) ??
          RegExp(r'(?:^|,)BANDWIDTH=(\d+)').firstMatch(fields);
      pending = int.tryParse(match?[1] ?? '') ?? 0;
    } else if (pending != null && line.isNotEmpty && !line.startsWith('#')) {
      final rate = pending;
      pending = null;
      final score = switch (profile) {
        0 => -rate,
        1 => -(rate - 128000).abs(),
        _ => rate,
      };
      if (chosen == null || rate > 0 && (best == null || score > best)) {
        chosen = line;
        best = rate > 0 ? score : null;
      }
    }
  }
  if (chosen == null) throw const FormatException('No HLS variant');
  return chosen;
}

Future<int> saveAudio(
  HttpClient client,
  Directory dir,
  String address,
  bool hls,
  Map<String, String> headers,
  int? limit,
  void Function(double) progress, {
  int quality = 2,
  int concurrency = 4,
  void Function(int)? received,
}) async {
  int total = 0;
  Future<HttpClientResponse> get(Uri uri, [int offset = 0]) async {
    if (uri.scheme != 'https' && uri.scheme != 'http')
      throw const FormatException();
    final r = await client.getUrl(uri);
    headers.forEach(r.headers.set);
    if (offset > 0) r.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
    final res = await r.close().timeout(const Duration(seconds: 18));
    if (res.statusCode != 200 && res.statusCode != 206)
      throw HttpException('HTTP ${res.statusCode}');
    if (offset > 0 && res.statusCode != 206)
      throw const HttpException('Range ignored');
    return res;
  }

  Future<void> write(
    Uri url,
    String name, [
    void Function(double)? partial,
  ]) async {
    final out = File('${dir.path}/$name').openWrite();
    int count = 0;
    int? expected;
    try {
      do {
        final res = await get(url, count);
        final type = res.headers.contentType?.mimeType ?? '';
        if (type.startsWith('text/') || type.contains('json'))
          throw const FormatException();
        int? end;
        if (res.statusCode == 206) {
          final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
              .firstMatch(res.headers.value('content-range') ?? '');
          if (range == null || int.parse(range[1]!) != count)
            throw const HttpException('Invalid range');
          end = int.parse(range[2]!) + 1;
          final size = int.parse(range[3]!);
          if (end <= count ||
              end > size ||
              expected != null && expected != size)
            throw const HttpException('Inconsistent range');
          expected = size;
        } else if (res.contentLength >= 0) {
          expected = res.contentLength;
        }
        await out.addStream(
          res.timeout(const Duration(seconds: 16)).map((chunk) {
            count += chunk.length;
            total += chunk.length;
            if (limit != null && total > limit)
              throw const FormatException('limit');
            received?.call(total);
            final size = expected;
            if (size != null && size > 0) {
              if (!hls) {
                progress(count / size);
              } else if (count < size) {
                partial?.call(count / size);
              }
            }
            return chunk;
          }),
        );
        if (end != null && count != end)
          throw const HttpException('Incomplete range');
        if (end == null) break;
      } while (count < expected!);
    } catch (_) {
      // A stream error can already have closed the sink. Preserve the cause.
      try {
        await out.close();
      } catch (_) {}
      rethrow;
    }
    await out.close();
    if (count == 0 || expected != null && count != expected)
      throw const HttpException('Incomplete');
  }

  Uri uri = Uri.parse(address);
  if (!hls) {
    // Signed media URLs can advertise the exact object length. Only
    // assemble ranges if every server response confirms the same size.
    final size = int.tryParse(uri.queryParameters['clen'] ?? '') ?? 0;
    if (size >= 2097152 && concurrency > 1) {
      if (limit != null && size > limit) throw const FormatException('limit');
      final parts = concurrency.clamp(2, 4);
      final files = [
        for (var i = 0; i < parts; i++) File('${dir.path}/range-$i'),
      ];
      Future<void> fetch(int i) async {
        final start = size * i ~/ parts;
        final stop = size * (i + 1) ~/ parts;
        final request = await client.getUrl(uri);
        headers.forEach(request.headers.set);
        request.headers.set('Range', 'bytes=$start-${stop - 1}');
        final response = await request.close().timeout(
          const Duration(seconds: 10),
        );
        if (response.statusCode != 206 ||
            response.headers.value('content-range') !=
                'bytes $start-${stop - 1}/$size' ||
            (response.headers.contentType?.mimeType.startsWith('text/') ??
                false)) {
          await response.listen(null).cancel();
          throw const HttpException('Invalid range');
        }
        var count = 0;
        await response
            .timeout(const Duration(seconds: 10))
            .map((bytes) {
              count += bytes.length;
              if (count > stop - start)
                throw const HttpException('Oversized range');
              total += bytes.length;
              received?.call(total);
              progress(total / size);
              return bytes;
            })
            .pipe(files[i].openWrite());
        if (count != stop - start)
          throw const HttpException('Incomplete range');
      }

      try {
        await Future.wait(List.generate(parts, fetch));
        final output = File('${dir.path}/audio.bin').openWrite();
        try {
          for (final file in files) {
            await output.addStream(file.openRead());
          }
        } finally {
          await output.close();
        }
        return total;
      } on HttpException {
        total = 0;
      } finally {
        for (final file in files) {
          if (await file.exists()) await file.delete();
        }
      }
    }
    await write(uri, 'audio.bin');
    return total;
  }
  Future<List<String>> manifest() async {
    final text = await (await get(uri))
        .timeout(const Duration(seconds: 16))
        .transform(utf8.decoder)
        .join();
    if (!text.trimLeft().startsWith('#EXTM3U')) throw const FormatException();
    return const LineSplitter().convert(text).map((s) => s.trim()).toList();
  }

  var lines = await manifest();
  bool media(String line) => line.isNotEmpty && !line.startsWith('#');
  if (lines.any((l) => l.startsWith('#EXT-X-STREAM-INF'))) {
    uri = uri.resolve(hlsVariant(lines, quality));
    lines = await manifest();
  }
  final length = lines.where(media).length;
  if (length == 0 || !lines.contains('#EXT-X-ENDLIST'))
    throw const FormatException();
  final local = <String>[];
  final jobs = <(Uri, String)>[];
  int index = 0, init = 0;
  for (final line in lines) {
    if (line.startsWith('#EXT-X-KEY') && !line.contains('METHOD=NONE'))
      throw const FormatException();
    if (line.startsWith('#EXT-X-MAP:')) {
      final m = RegExp('URI="([^"]+)"').firstMatch(line)!;
      final name = 'init${init++}.mp4';
      jobs.add((uri.resolve(m[1]!), name));
      local.add(line.replaceFirst(m[0]!, 'URI="$name"'));
    } else if (media(line)) {
      final url = uri.resolve(line);
      final suffix =
          RegExp(r'\.(aac|ts|mp3|m4s|mp4)$').firstMatch(url.path)?.group(0) ??
          '.bin';
      final name = 's$index$suffix';
      jobs.add((url, name));
      local.add(name);
      index++;
    } else if (!line.contains('URI=')) {
      local.add(line);
    }
  }
  // Keep the playlist in source order even when later chunks finish first.
  int cursor = 0, finished = 0;
  bool aborted = false;
  double fraction = 0, lastSent = 0;
  void advance(double by) {
    fraction += by;
    final value = finished == jobs.length
        ? 1.0
        : (fraction / jobs.length).clamp(0.0, 1.0);
    if (!aborted && value > lastSent) {
      lastSent = value;
      progress(value);
    }
  }

  Future<void> worker() async {
    while (!aborted && cursor < jobs.length) {
      final (url, name) = jobs[cursor++];
      try {
        double previous = 0;
        await write(url, name, (v) {
          advance(v - previous);
          previous = v;
        });
        finished++;
        advance(1 - previous);
      } catch (_) {
        aborted = true;
        rethrow;
      }
    }
  }

  await Future.wait(
    List.generate(concurrency.clamp(1, jobs.length), (_) => worker()),
  );
  await File('${dir.path}/audio.m3u8')
      .writeAsString(local.join('\n') + '\n', flush: true);
  return total;
}
