import 'package:muse/motion.dart' show SkipIcon;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/lyrics.dart';
import 'package:muse/screens/actions.dart';
import 'package:muse/screens/lyrics_sheet.dart';
import 'package:muse/screens/now_playing.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  testWidgets('timer, presets, queue and playlist chooser on narrow screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final p = TestPlayer();
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: Scaffold(body: SizedBox())),
      ),
    );
    final c = tester.element(find.byType(Scaffold));
    showSleepTimer(c);
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Запустить на 20 мин'));
    await tester.pumpAndSettle();
    expect(p.sleeping, true);
    expect(find.byKey(const ValueKey('countdown')), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    showSleepTimer(c);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выключить таймер'));
    await tester.pumpAndSettle();
    expect(p.sleeping, false);
    showTone(c);
    await tester.pumpAndSettle();
    expect(find.text('Эквалайзер'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    showQueue(c);
    await tester.pumpAndSettle();
    expect(find.text('Очередь'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    showTrackActions(c, p.current);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Плейлист'));
    await tester.pumpAndSettle();
    expect(find.text('Новый плейлист'), findsOneWidget);
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Поделиться'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    p.dispose();
  });
  testWidgets('timed lyrics seek and change with the current track', (
    tester,
  ) async {
    final p = TestPlayer();
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 280,
                child: LyricsPane(
                  lookup: (t) async => t.title == 'Track 1'
                      ? Lyrics(
                          List.generate(
                            20,
                            (i) => (
                              text: 'Строка $i',
                              at: Duration(seconds: i * 5),
                            ),
                          ),
                          synced: true,
                        )
                      : const Lyrics([
                          (text: 'Простой текст', at: Duration.zero),
                        ], synced: false),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Строка 1'));
    await tester.pumpAndSettle();
    expect(p.position.inSeconds, 5);
    p.seek(.5);
    await tester.pumpAndSettle();
    expect(find.text('Строка 12').hitTestable(), findsOneWidget);
    p.skip(1);
    await tester.pumpAndSettle();
    expect(find.text('Простой текст'), findsOneWidget);
    expect(find.text('Строка 1'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    p.dispose();
  });
  testWidgets('player controls stay in place during lyric toggle', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final p = TestPlayer();
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: NowPlaying()),
      ),
    );
    final next = find.byWidgetPredicate((w) => w is SkipIcon && !w.previous);
    final before = tester.getCenter(next);
    await tester.tap(find.byIcon(CupertinoIcons.quote_bubble));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LyricsPane), findsOneWidget);
    expect(tester.getCenter(next), before);
    await tester.tap(find.byIcon(CupertinoIcons.quote_bubble_fill));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byType(LyricsPane), findsNothing);
    expect(tester.getCenter(next), before);
    await tester.pumpWidget(const SizedBox());
    p.dispose();
  });
}
