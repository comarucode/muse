import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/youtube_audio.dart';

void main() {
  test('bounded playback resumes after truncation and seeks to exact bytes', () async {
    final old = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      HttpOverrides.global = old;
    });
    const file = String.fromEnvironment('AUDIO_FIXTURE');
    final data = file.isEmpty
        ? Uint8List.fromList(List.generate(950123, (i) => i % 251))
        : await File(file).readAsBytes();
    final starts = <int>[];
    server.listen((r) async {
      final bounds = r.headers
          .value('range')!
          .substring(6)
          .split('-')
          .map(int.parse)
          .toList();
      final a = bounds.first, b = bounds.last;
      starts.add(a);
      expect(b - a + 1, lessThanOrEqualTo(262144));
      final res = r.response;
      res.statusCode = 206;
      res.headers.set('content-range', 'bytes $a-$b/${data.length}');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      res.add(data.sublist(a, starts.length == 2 ? a + 16384 : b + 1));
      await res.close();
    });
    final source = YouTubeAudio(
      Uri.parse('http://127.0.0.1:${server.port}/?mime=audio/mp4'),
      data.length,
      {},
    );
    final timer = Stopwatch()..start();
    final response = await source.request();
    final result = BytesBuilder();
    await for (final block in response.stream) {
      result.add(block);
    }
    timer.stop();
    expect(starts[2], 262144 + 16384);
    final bytes = result.takeBytes();
    expect(bytes, orderedEquals(data));
    if (file.isNotEmpty) {
      await File('/tmp/muse-received.m4a').writeAsBytes(bytes);
      print(
        '${bytes.length} bytes, ${starts.length} requests in ${timer.elapsedMilliseconds} ms',
      );
    }
    final seek = await source.request(277777, 824342);
    expect(
      await seek.stream.expand((v) => v).toList(),
      orderedEquals(data.sublist(277777, 824342)),
    );
  });
}
