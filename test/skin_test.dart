import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/customize.dart';
import 'package:muse/screens/settings.dart';
import 'package:muse/skin.dart';
import 'package:muse/skin_icons.dart';
import 'package:muse/theme.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('muse/accounts');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    Skin.i.reset();
  });

  test('every app icon has a glyph in each Material style', () {
    for (final a in appIcons) {
      expect(glyph('m:${a.material}'), isNotNull, reason: a.id);
    }
    for (final set in IconSet.values) {
      Skin.i.change((s) => s.iconSet = set);
      for (final a in appIcons) {
        if (a.glyph != null) {
          expect(skinGlyph(a.glyph, id: a.id), isNotNull, reason: a.id);
        }
      }
    }
    expect(cupertinoCatalog.length, greaterThan(1000));
    expect(materialCatalog.length, greaterThan(8000));
  });

  test('Phosphor and Lucide sets cover every app icon', () {
    for (final set in IconSet.values.where(
      (s) => s.name.startsWith('phosphor') || s.name.startsWith('lucide'),
    )) {
      for (final a in appIcons) {
        final g = glyphIn(a.id, set);
        expect(
          g?.fontPackage,
          anyOf('phosphor_flutter', 'lucide_icons_flutter'),
          reason: '${set.name} ${a.id}',
        );
      }
    }
    // A liked heart must not look like an empty one in a line set.
    expect(
      glyphIn('heart', IconSet.lucide),
      isNot(glyphIn('heart_fill', IconSet.lucide)),
    );
    expect(modernCatalog('p').length, greaterThan(1400));
    expect(modernCatalog('l').length, greaterThan(2000));
    expect(glyph('pb:heart')?.data.fontFamily, 'PhosphorBold');
  });

  test('player layout survives export, presets and themes', () {
    for (final name in PlayerLook.presets.keys) {
      final p = PlayerLook.preset(name);
      expect(PlayerLook.fromJson(p.toJson()).toJson(), p.toJson(), reason: name);
    }
    Skin.i.change((s) {
      s.player = PlayerLook.preset('Пластинка');
      s.player.strip = ['more', 'lyrics'];
      s.player.headerText = 'ночной эфир';
    });
    expect(Skin.i.player.strip, ['more', 'lyrics']);
    final code = Skin.i.export();
    Skin.i.reset();
    expect(Skin.i.player.artShape, ArtShape.rounded);
    expect(Skin.i.import(code), isTrue);
    expect(Skin.i.player.artShape, ArtShape.vinyl);
    expect(Skin.i.player.headerText, 'ночной эфир');
    // Unknown and missing buttons are filled back in, in default order.
    expect(Skin.i.player.strip, [
      'more',
      'lyrics',
      'shp',
      'silk',
      'sleep',
      'output',
    ]);
    // A colour theme leaves the layout alone.
    Skin.i.applyPreset(presets[2]);
    expect(Skin.i.player.artShape, ArtShape.vinyl);
  });

  test('old themes map onto the new fonts, sets and planets', () {
    expect(
      Skin.i.import('{"v": 1, "font": "mono", "iconSet": "original"}'),
      isTrue,
    );
    expect(Skin.i.font, 'PressStart2P');
    expect(Skin.i.iconSet, IconSet.phosphor);
    expect(Skin.i.planetModel, 0);
    Skin.i.change((s) {
      s.planetModel = 5;
      s.font = 'Unbounded';
    });
    final code = Skin.i.export();
    Skin.i.reset();
    expect(Skin.i.import(code), isTrue);
    expect(Skin.i.planetModel, 5);
    expect(Skin.i.font, 'Unbounded');
    expect(type(10).fontSize, closeTo(10 * fontScales['Unbounded']!, .001));
  });

  test('palette getters follow the skin and keep dimmed alpha', () {
    Skin.i.change((s) {
      s.background = const Color(0xFFF4F1EA);
      s.text = const Color(0xFF151515);
      s.accent = const Color(0xFF1C7CD6);
    });
    expect(ink, const Color(0xFFF4F1EA));
    expect(white, const Color(0xFF151515));
    expect(dim.a, closeTo(.6, .01));
    expect(Skin.i.light, isTrue);
    expect(onAccent, const Color(0xFFFFFFFF));
    expect(type(10).fontSize, 10);
    Skin.i.change((s) => s.textScale = 1.2);
    expect(type(10).fontSize, closeTo(12, .001));
  });

  test('a per-icon colour keeps the opacity the screen asked for', () {
    Skin.i.setLook('shuffle', const IconLook(color: Color(0xFFFF0000)));
    final c = iconPaint('shuffle', dim);
    expect(c.r, 1);
    expect(c.a, closeTo(dim.a, .01));
    expect(iconPaint('repeat', dim), dim);
  });

  test('themes survive export and import, pictures stay local', () {
    Skin.i.change((s) {
      s.accent = const Color(0xFFFF2BD6);
      s.font = 'Jura';
      s.iconSet = IconSet.rounded;
      s.hiddenButtons.add('silk');
    });
    Skin.i.setLook(
      'play',
      const IconLook(glyph: 'm:rocket_launch', scale: 1.4),
    );
    Skin.i.setLook('heart', const IconLook(image: 'icon-1.png'));
    final code = Skin.i.export();
    expect(code.contains('icon-1'), isFalse);
    Skin.i.reset();
    expect(Skin.i.accent, const Color(0xFFFFFFFF));
    expect(Skin.i.import(code), isTrue);
    expect(Skin.i.accent, const Color(0xFFFF2BD6));
    expect(Skin.i.font, 'Jura');
    expect(Skin.i.iconSet, IconSet.rounded);
    expect(Skin.i.hiddenButtons, {'silk'});
    expect(Skin.i.look('play').glyph, 'm:rocket_launch');
    expect(Skin.i.look('play').scale, 1.4);
    expect(Skin.i.import('не тема'), isFalse);
  });

  test('presets parse and keep per-icon edits', () {
    Skin.i.setLook('next', const IconLook(glyph: 'c:forward'));
    for (final p in presets) {
      Skin.i.applyPreset(p);
      expect(Skin.i.background, p.background, reason: p.name);
      expect(Skin.i.look('next').glyph, 'c:forward');
    }
  });

  testWidgets('a replaced icon shows its new glyph everywhere', (t) async {
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: MIcon(CupertinoIcons.gear_alt, size: 20)),
      ),
    );
    Icon icon() => t.widget<Icon>(find.byType(Icon));
    expect(icon().icon, glyphIn('settings', IconSet.phosphor));
    Skin.i.setLook(
      'settings',
      const IconLook(glyph: 'm:tune_rounded', scale: 2),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(icon().icon!.codePoint, Icons.tune_rounded.codePoint);
    expect(icon().size, 40);
    Skin.i.setLook('settings', const IconLook(hidden: true));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(Icon), findsNothing);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('customize screen opens every section on a small phone', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(340, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.runAsync(() async {
      final font = FontLoader('Onest')
        ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
      await font.load();
    });
    final player = TestPlayer();
    addTearDown(player.dispose);
    await t.pumpWidget(
      PlayerScope(
        player: player,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await t.tap(find.text('Оформление'));
    await t.pumpAndSettle();
    expect(find.byType(CustomizeScreen), findsOneWidget);
    await t.tap(find.text('Неон'));
    await t.pumpAndSettle();
    expect(Skin.i.accent, const Color(0xFFFF2BD6));
    for (final section in [
      'Цвета',
      'Шрифт',
      'Иконки',
      'Формы и обложки',
      'Стекло',
      'Плеер',
      'Навигация',
      'Анимации',
      'Обмен и сброс',
    ]) {
      await t.dragUntilVisible(
        find.text(section),
        find.byType(ListView).first,
        const Offset(0, -120),
      );
      await t.tap(find.text(section));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(t.takeException(), isNull, reason: section);
      await t.tap(find.byTooltip('Назад').last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    // One icon, start to finish: open it and hide it.
    await t.scrollUntilVisible(
      find.text('Иконки'),
      -150,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pump();
    await t.tap(find.text('Иконки'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.scrollUntilVisible(
      find.text('Таймер сна'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pump();
    await t.tap(find.text('Таймер сна'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.scrollUntilVisible(
      find.text('Скрыть'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await t.pump();
    await t.tap(find.text('Скрыть'));
    await t.pump();
    expect(Skin.i.look('sleep').hidden, isTrue);
    await t.pump(const Duration(seconds: 1));
  });
}
