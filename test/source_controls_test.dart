import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/downloads.dart';
import 'package:muse/screens/settings.dart';
import 'package:muse/streaming.dart';

void main() {
  testWidgets('source controls protect the last audio provider', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(home: SourcesSettings()));
    await t.pumpAndSettle();
    if (Streaming.youtubeEnabled) {
      final yt = find.text('YouTube');
      await t.scrollUntilVisible(yt, 180);
      await t.tap(yt);
      await t.pumpAndSettle();
      expect(Source.available, isNot(contains(Source.youtube)));
      expect(Source.soundcloud.locked, isTrue);
      Source.soundcloud.toggle();
      expect(Source.soundcloud.enabled, isTrue);
      await t.tap(yt);
      await t.pumpAndSettle();
      expect(Source.youtube.enabled, isTrue);
    }
    await t.scrollUntilVisible(find.text('FLAC'), 180);
    await t.tap(find.text('FLAC'));
    await t.pumpAndSettle();
    expect(Source.flac.enabled, isFalse);
    Source.flac.toggle();
  });
  for (final ranges in [true, false]) {
    test('direct file in order, ranges=$ranges', () async {
      final old = HttpOverrides.current;
      HttpOverrides.global = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final dir = await Directory.systemTemp.createTemp();
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      final data = Uint8List.fromList(List.generate(2097193, (i) => i % 251));
      var active = 0, peak = 0;
      server.listen((r) async {
        final response = r.response;
        response.headers.contentType = ContentType('audio', 'mp4');
        final range = r.headers.value('range');
        active++;
        if (active > peak) peak = active;
        await Future<void>.delayed(const Duration(milliseconds: 40));
        active--;
        if (ranges && range != null) {
          final bounds = range.substring(6).split('-').map(int.parse).toList();
          response.statusCode = 206;
          response.headers.set(
            'content-range',
            'bytes ${range.substring(6)}/${data.length}',
          );
          response.add(data.sublist(bounds.first, bounds.last + 1));
        } else {
          response.add(data);
        }
        await response.close();
      });
      try {
        final n = await saveAudio(
          client,
          dir,
          'http://127.0.0.1:${server.port}/?clen=${data.length}',
          false,
          {},
          null,
          (_) {},
        );
        expect(n, data.length);
        expect(peak, 4);
        expect(
          await File('${dir.path}/audio.bin').readAsBytes(),
          orderedEquals(data),
        );
        expect(dir.listSync().length, 1);
      } finally {
        client.close(force: true);
        await server.close(force: true);
        await dir.delete(recursive: true);
        HttpOverrides.global = old;
      }
    });
  }
}
