import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/downloads.dart';

void main() {
  test('bounded parallel segments preserve order, progress and byte limit', () async {
    final old = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    int active = 0, peak = 0;
    const benchmark = bool.fromEnvironment('LOCAL_AUDIO');
    server.listen((r) async {
      final name = r.uri.pathSegments.last;
      r.response.headers.contentType = ContentType.binary;
      if (name.endsWith('.ts')) {
        active++;
        if (active > peak) peak = active;
        await Future.delayed(
          Duration(milliseconds: (benchmark ? 90 : 8) + name.hashCode % 12),
        );
        active--;
      }
      if (benchmark) {
        await File('/tmp/audiotest/$name').openRead().pipe(r.response);
        return;
      }
      if (name == 'a.m3u8') {
        r.response.write(
          '#EXTM3U\n${List.generate(12, (i) => "#EXTINF:1,\na$i.ts").join("\n")}\n#EXT-X-ENDLIST\n',
        );
      } else {
        r.response.add(name.codeUnits);
      }
      await r.response.close();
    });
    final temp = await Directory.systemTemp.createTemp('multi');
    final client = HttpClient();
    final url = 'http://127.0.0.1:${server.port}/a.m3u8';
    try {
      for (final count in [1, 4]) {
        final folder = await Directory('${temp.path}/$count').create();
        peak = 0;
        double last = 0;
        final timer = Stopwatch()..start();
        final bytes = await saveAudio(client, folder, url, true, {}, null, (v) {
          expect(v, greaterThan(last));
          last = v;
        }, concurrency: count);
        timer.stop();
        print('workers $count, ${timer.elapsedMilliseconds} ms, $bytes bytes');
        expect(peak, count);
        expect(last, 1);
        final local = await File('${folder.path}/audio.m3u8').readAsLines();
        expect(
          local.where((l) => l.endsWith('.ts')).take(12),
          List.generate(12, (i) => 's$i.ts'),
        );
        for (int i = 0; i < 12; i++) {
          expect(
            await File('${folder.path}/s$i.ts').readAsBytes(),
            benchmark
                ? await File('/tmp/audiotest/a$i.ts').readAsBytes()
                : 'a$i.ts'.codeUnits,
          );
        }
      }
      await expectLater(
        saveAudio(client, temp, url, true, {}, 2, (_) {}),
        throwsFormatException,
      );
      await server.close(force: true);
      if (benchmark) {
        final r = await Process.run('ffmpeg', [
          '-v',
          'error',
          '-i',
          '${temp.path}/4/audio.m3u8',
          '-f',
          'null',
          '-',
        ]);
        expect(r.exitCode, 0, reason: r.stderr.toString());
      }
    } finally {
      client.close(force: true);
      await server.close(force: true);
      await temp.delete(recursive: true);
      HttpOverrides.global = old;
    }
  });
}
