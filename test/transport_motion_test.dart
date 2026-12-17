import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/motion.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/now_playing.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  testWidgets('arrows animate in both directions, skip starts immediately', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final p = TestPlayer();
    await t.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: NowPlaying()),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    for (final width in [320.0, 390.0]) {
      await t.binding.setSurfaceSize(Size(width, 844));
      await t.pump();
      for (final (i, label) in [
        'Текст песни',
        'Режим ЩП',
        'Сияние',
        'Таймер сна',
        'Где играет',
        'Ещё',
      ].indexed) {
        final axis = 24 + (width - 48) / 6 * (i + .5);
        expect(t.getCenter(find.bySemanticsLabel(label)).dx, closeTo(axis, .1));
      }
      expect(find.bySemanticsLabel('Звук'), findsNothing);
      for (int i = 0; i < 5; i++) {
        final axis = 24 + (width - 48) / 5 * (i + .5);
        final top = [
          'Перемешать',
          'Предыдущий',
          p.playing ? 'Пауза' : 'Слушать',
          'Следующий',
          'Повтор',
        ][i];
        expect(t.getCenter(find.bySemanticsLabel(top)).dx, closeTo(axis, .1));
      }
    }
    for (final name in ['Перемешать', 'Повтор']) {
      final target = find.bySemanticsLabel(name);
      final paint = find
          .descendant(of: target, matching: find.byType(CustomPaint))
          .first;
      CustomPainter? painter() => t.widget<CustomPaint>(paint).painter;
      await t.tap(target);
      await t.pump();
      final start = painter();
      await t.pump(const Duration(milliseconds: 260));
      expect(painter()!.shouldRepaint(start!), isTrue);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(target);
      await t.pump();
      final off = painter();
      await t.pump(const Duration(milliseconds: 170));
      expect(painter()!.shouldRepaint(off!), isTrue);
      await t.pump(const Duration(milliseconds: 150));
      final resting = painter();
      await t.pump(const Duration(milliseconds: 80));
      expect(painter()!.shouldRepaint(resting!), isFalse);
    }
    for (final previous in [false, true]) {
      final target = find.byWidgetPredicate(
        (w) => w is SkipIcon && w.previous == previous,
      );
      await t.tap(target);
      await t.pump();
      expect(p.id, previous ? 1 : 2);
      await t.pump(const Duration(milliseconds: 180));
      expect(t.widget<SkipIcon>(target).phase, inExclusiveRange(0, 1));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.widget<SkipIcon>(target).phase, 1);
    }
    await t.pumpWidget(const SizedBox());
    p.dispose();
  });
}
