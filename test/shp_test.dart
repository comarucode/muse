import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/lyrics.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/now_playing.dart';
import 'package:muse/streaming.dart';

Track song(int id) =>
    Streaming.make('yt:$id', 'Track $id', 'Artist', '', 120, null, 'yt:$id');

class TestPlayer extends Player {
  TestPlayer() : super([song(1), song(2)]);
  int id = 1;
  @override
  Track get current => song(id);
  @override
  void skip(int by) {
    id += by;
    notifyListeners();
  }

  @override
  void previous() => skip(-1);
  bool on = false;
  @override
  bool get playing => on;
  @override
  void toggle() {
    on = !on;
    notifyListeners();
  }

  @override
  Duration position = Duration.zero;
  @override
  void seek(double fraction) {
    position = current.length * fraction;
    notifyListeners();
  }
}

void main() {
  final timed = Lyrics(
    LyricsSource.parseLrc('[00:00]One\n[00:05]\n[00:10]Two'),
    synced: true,
  );
  const plain = Lyrics([(at: Duration.zero, text: 'No')], synced: false);
  test('lines follow seeks, gaps and offsets', () {
    expect(plain.atPosition(Duration.zero), '');
    expect(timed.atPosition(const Duration(seconds: 11)), 'Two');
    expect(timed.atPosition(const Duration(seconds: 7)), '');
    expect(timed.atPosition(Duration.zero), 'One');
    expect(
      LyricsSource.parseLrc('[offset:+50]\n[00:01.12]<00:01.12>Test').single,
      (at: const Duration(milliseconds: 1070), text: 'Test'),
    );
    expect(Source.available.map((s) => s.name), [
      'all',
      if (Streaming.youtubeEnabled) 'youtube',
      'soundcloud',
    ]);
  });
  for (final kind in ['timed', 'plain', 'missing', 'late']) {
    testWidgets('slides and controls $kind', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final p = TestPlayer();
      final pending = Completer<Lyrics?>();
      await tester.pumpWidget(
        PlayerScope(
          player: p,
          child: MaterialApp(
            home: ShpScreen(
              lookup: (t) async {
                if (t.title == 'Track 2') return null;
                if (kind == 'late') return pending.future;
                return kind == 'timed'
                    ? timed
                    : kind == 'plain'
                    ? plain
                    : null;
              },
            ),
          ),
        ),
      );
      await tester.pump();
      ImageProvider frame() =>
          tester.widget<Image>(find.byType(Image).last).image;
      final initial = frame();
      await tester.pump(const Duration(seconds: 3));
      expect(frame(), initial);
      p.toggle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      p.toggle();
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(frame(), initial);
      p.toggle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 599));
      expect(frame(), initial);
      await tester.pump(const Duration(milliseconds: 1));
      expect(frame(), isNot(initial));
      p.toggle();
      await tester.pump();
      expect(find.text('No'), findsNothing);
      await tester.tapAt(const Offset(90, 150));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      if (kind == 'timed') {
        expect(find.text('One'), findsOneWidget);
        expect(tester.getCenter(find.text('One')), const Offset(160, 320));
        expect(
          tester.widget<Text>(find.text('One')).style?.fontFamily,
          'OldStandard',
        );
        await tester.tap(find.byTooltip('Скрыть текст'));
        await tester.pump();
        expect(find.text('One'), findsNothing);
        await tester.tap(find.byTooltip('Показать текст'));
        await tester.pump();
        p.seek(.5);
        await tester.pump();
        expect(find.text('Two'), findsOneWidget);
      } else {
        expect(
          tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (w) =>
                      w is IconButton && w.tooltip == 'Нет синхронного текста',
                ),
              )
              .onPressed,
          isNull,
        );
      }
      await tester.tap(find.byTooltip('Слушать'));
      await tester.pump();
      expect(p.playing, true);
      await tester.tap(find.byTooltip('Пауза'));
      await tester.pump();
      expect(p.playing, false);
      final paused = frame();
      await tester.pump(const Duration(seconds: 2));
      expect(frame(), paused);
      await tester.tap(find.byTooltip('Следующий'));
      await tester.pump();
      pending.complete(timed);
      await tester.pump();
      expect(find.text('Track 2'), findsOneWidget);
      expect(find.text('One'), findsNothing);
      expect(find.text('Two'), findsNothing);
      await tester.tap(find.byTooltip('Предыдущий'));
      await tester.pump();
      expect(find.text('Track 1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester
            .widget<AnimatedOpacity>(find.byType(AnimatedOpacity).first)
            .opacity,
        0,
      );
      await tester.pumpWidget(const SizedBox());
      p.dispose();
    });
  }
}
