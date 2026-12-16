import 'package:muse/cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/shell.dart';
import 'package:muse/screens/now_playing.dart';
import 'package:muse/player_morph.dart';
import 'package:muse/streaming.dart';

void main() {
  testWidgets('mini player expands, cancels a pull, closes and reopens', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final p = Player([
      Streaming.make(
        't',
        'Название длинного трека для перехода',
        'Артист',
        '',
        120,
        null,
        'yt:t',
      ),
    ]);
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 78),
                child: MiniPlayer(),
              ),
            ),
          ),
        ),
      ),
    );
    final art = find.byWidgetPredicate(
      (w) => w is PlayerMorph && w.part == PlayerPart.artwork,
    );
    for (final swipe in [false, true]) {
      expect(tester.getSize(art).width, 40);
      await tester.tap(find.byType(MiniPlayer));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(tester.takeException(), isNull);
      final widths = tester
          .widgetList<Cover>(find.byType(Cover))
          .map((w) => tester.getSize(find.byWidget(w)).width);
      expect(widths.any((w) => w > 45 && w < 240), isTrue);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.byType(NowPlaying), findsOneWidget);
      expect(tester.getSize(art).width, greaterThan(150));
      if (swipe) {
        await tester.timedDrag(
          art,
          const Offset(0, 76),
          const Duration(milliseconds: 400),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(find.byType(NowPlaying), findsOneWidget);
        await tester.timedDrag(
          art,
          const Offset(0, 285),
          const Duration(milliseconds: 420),
        );
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.byType(NowPlaying), findsNothing);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(art).width, 40);
    }
    await tester.pumpWidget(const SizedBox());
    p.dispose();
  });
}
