import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/lyrics.dart';
import 'package:muse/translation.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/lyrics_sheet.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  test('preserve repeats, unchanged lines and breaks', () async {
    final lines = await LyricTranslation.batches(
      ['Ready', '', 'Run', 'Ready', 'Muse'],
      (text) async {
        expect(text, 'Ready\nRun\nMuse');
        return 'Готов\nБеги\nMuse';
      },
    );
    expect(lines, ['Готов', '', 'Беги', 'Готов', '']);
  });
  test('merged response is retried in smaller batches', () async {
    expect(
      await LyricTranslation.batches(
        ['a', 'b'],
        (q) async => q == 'a'
            ? 'один'
            : q == 'b'
            ? 'два'
            : 'merged',
      ),
      ['один', 'два'],
    );
  });
  for (final timed in [true, false]) {
    testWidgets('bilingual text, retry, hide and seek timed=$timed', (t) async {
      final p = TestPlayer();
      var attempts = 0;
      await t.pumpWidget(
        PlayerScope(
          player: p,
          child: MaterialApp(
            home: Scaffold(
              body: LyricsPane(
                lookup: (_) async => Lyrics(const [
                  (at: Duration.zero, text: 'Start'),
                  (at: Duration(seconds: 10), text: 'Next'),
                ], synced: timed),
                translate: (_, lang) async {
                  expect(lang, 'ru');
                  if (++attempts == 1) throw const FormatException();
                  return ['Начало', 'Дальше'];
                },
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump();
      expect(attempts, 0);
      await t.tap(find.text('Перевод'));
      await t.pump();
      await t.pump();
      expect(find.text('Start'), findsOneWidget);
      await t.tap(find.text('Повторить перевод'));
      await t.pump();
      await t.pump();
      expect(find.text('Дальше'), findsOneWidget);
      await t.pumpAndSettle();
      await t.tap(find.text('Дальше'));
      await t.pump();
      expect(p.position.inSeconds, timed ? 10 : 0);
      await t.tap(find.text('Перевод'));
      await t.pump();
      expect(find.text('Дальше'), findsNothing);
      await t.pumpWidget(const SizedBox());
      p.dispose();
    });
  }
  testWidgets('ignore stale translation after skip', (t) async {
    final p = TestPlayer();
    final response = Completer<List<String>>();
    await t.pumpWidget(
      PlayerScope(
        player: p,
        child: MaterialApp(
          home: Scaffold(
            body: LyricsPane(
              lookup: (track) async => Lyrics([
                (at: Duration.zero, text: track.title),
              ], synced: false),
              translate: (_, _) => response.future,
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
    await t.tap(find.text('Перевод'));
    await t.pump();
    p.skip(1);
    await t.pump();
    await t.pump();
    response.complete(['stale']);
    await t.pump();
    expect(find.text('Track 2'), findsOneWidget);
    expect(find.text('stale'), findsNothing);
    await t.pumpWidget(const SizedBox());
    p.dispose();
  });
}
