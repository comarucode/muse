import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/downloads.dart';
import 'package:muse/data.dart';
import 'package:muse/cover.dart';
import 'package:muse/store.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test('deduplicate downloads, restart offline, remove local copy', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final dir = await Directory.systemTemp.createTemp('muse-test');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Store.channel,
      (call) async => dir.path,
    );
    int requests = 0;
    server.listen((r) async {
      requests++;
      r.response.headers.contentType = ContentType.binary;
      r.response.add([1, 2, 3, 4]);
      await r.response.close();
    });
    try {
      final d = Downloads();
      await d.init();
      final track = Track(
        1,
        'Title',
        'Artist',
        'Music',
        60,
        CoverStyle.values.first,
        endpoint: 'http://127.0.0.1:${server.port}/track',
      );
      d.paused = true;
      d.add([track, track]);
      expect(d.queue.length, 1);
      d.paused = false;
      await d.run();
      expect(d.bytes, 4);
      expect(requests, 1);
      await server.close(force: true);
      await Store.write('downloadPrefs', {'offline': true});
      final restored = Downloads();
      await restored.init();
      expect(restored.offline, isTrue);
      final file = restored.file(track.id);
      expect(await file.readAsBytes(), [1, 2, 3, 4]);
      await restored.remove([track]);
      expect(await file.exists(), isFalse);
      expect(restored.bytes, 0);
    } finally {
      await server.close(force: true);
      await dir.delete(recursive: true);
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Store.channel,
        null,
      );
      HttpOverrides.global = previous;
    }
  });
}
