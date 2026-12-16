import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/downloads.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/actions.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  testWidgets('sleep countdown stays visible, pauses, extends and resumes', (
    t,
  ) async {
    final p = TestPlayer();
    await t.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: Scaffold()),
      ),
    );
    showSleepTimer(t.element(find.byType(Scaffold)));
    await t.pumpAndSettle();
    await t.tap(find.text('Запустить на 30 мин'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    final key = find.byKey(const ValueKey('countdown'));
    String read() => t.widget<Text>(key).data!;
    final first = read();
    await t.pump(const Duration(seconds: 2));
    expect(read(), isNot(first));
    await t.tap(find.byTooltip('Приостановить отсчёт'));
    await t.pump();
    final frozen = read();
    await t.pump(const Duration(seconds: 3));
    expect(read(), frozen);
    final previous = p.remainingSleep;
    await t.tap(find.text('+5 мин'));
    await t.pump();
    expect(p.remainingSleep, previous + const Duration(minutes: 5));
    await t.tap(find.byTooltip('Продолжить отсчёт'));
    await t.pump();
    await t.pump(const Duration(seconds: 3));
    expect(p.remainingSleep, lessThan(previous + const Duration(minutes: 5)));
    await t.tap(find.text('Выключить таймер'));
    await t.pumpAndSettle();
    expect(p.sleeping, false);
    await t.pumpWidget(const SizedBox());
    p.dispose();
  });
  test(
    'join partial responses and report bytes without content length',
    () async {
      final old = HttpOverrides.current;
      HttpOverrides.global = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final dir = await Directory.systemTemp.createTemp('range');
      final client = HttpClient();
      server.listen((req) async {
        final res = req.response;
        res.headers.contentType = ContentType.binary;
        if (req.uri.path == '/range') {
          final offset = req.headers.value('range') == null ? 0 : 3;
          res.statusCode = 206;
          res.headers.set('content-range', 'bytes $offset-${offset + 2}/6');
          res.add([offset, offset + 1, offset + 2]);
        } else {
          res.headers.chunkedTransferEncoding = true;
          res.add([0, 1, 2]);
          await res.flush();
          res.add([3, 4, 5]);
        }
        await res.close();
      });
      try {
        for (final name in ['range', 'chunked']) {
          int received = 0;
          final count = await saveAudio(
            client,
            dir,
            'http://127.0.0.1:${server.port}/$name',
            false,
            {},
            null,
            (_) {},
            received: (n) => received = n,
          );
          expect(count, 6);
          expect(received, 6);
          expect(await File('${dir.path}/audio.bin').readAsBytes(), [
            0,
            1,
            2,
            3,
            4,
            5,
          ]);
        }
      } finally {
        client.close(force: true);
        await server.close(force: true);
        await dir.delete(recursive: true);
        HttpOverrides.global = old;
      }
    },
  );
}
