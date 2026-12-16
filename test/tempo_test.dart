import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/now_playing.dart';

import 'shp_test.dart' show TestPlayer, song;

void main() {
  testWidgets('open sound from More and change all rates on narrow screen', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final p = TestPlayer();
    await t.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: NowPlaying()),
      ),
    );
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pump();
      await t.pump(const Duration(milliseconds: 550));
      await t.pump(const Duration(milliseconds: 330));
    }

    await t.pump(const Duration(seconds: 1));
    await tap(find.bySemanticsLabel('Ещё'));
    expect(find.text('Громкость Muse'), findsOneWidget);
    await t.tap(find.byType(Slider));
    await t.pump();
    expect(p.volume.value, closeTo(.5, .02));
    await tap(find.byTooltip('Выключить звук Muse'));
    expect(p.volume.value, 0);
    await tap(find.byTooltip('Включить звук Muse'));
    expect(p.volume.value, closeTo(.5, .02));
    await tap(find.text('Эквалайзер'));
    await tap(find.text('Скорость'));
    expect(p.rate, 1);
    for (final r in [.8, 1.0, 1.5, 2.0, 1.25]) {
      await tap(find.text('$r×').last);
      expect(p.rate, r);
    }
    await tap(find.text('Частоты'));
    await tap(find.text('Скорость'));
    expect(p.rate, 1.25);
    await tap(find.byTooltip('Назад'));
    expect(find.text('Поделиться'), findsOneWidget);
    p.skip(1);
    expect(p.rate, 1.25);
    await t.pumpWidget(const SizedBox());
    p.dispose();
  });
  test('session rate validation', () {
    final p = Player([song(1)]);
    p.restore({'current': song(1).toJson(), 'position': 0, 'rate': 1.5});
    expect(p.rate, 1.5);
    p.changeRate(-1);
    expect(p.rate, 1.5);
    p.dispose();
  });
}
