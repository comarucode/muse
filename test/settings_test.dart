import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/streaming.dart';
import 'package:muse/orb.dart';
import 'package:muse/screens/settings.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/library.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  testWidgets('Settings opens About and dispatches the repository link', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    const channel = MethodChannel('muse/share');
    final messenger = t.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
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
        child: const MaterialApp(
          home: Scaffold(body: LibraryScreen(Catalog([], []))),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Настройки').hitTestable());
    await t.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    // «Рекомендации» and «Источники» are there only where streaming is.
    expect(
      find.byType(ListTile),
      findsNWidgets(Streaming.youtubeEnabled ? 7 : 5),
    );
    expect(
      find.text('Источники'),
      Streaming.youtubeEnabled ? findsOneWidget : findsNothing,
    );
    // Not signed in: Yandex is not offered as a source.
    expect(Source.available, isNot(contains(Source.yandex)));
    await t.tap(find.text('О приложении'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 650));
    expect(find.byType(Orb), findsOneWidget);
    expect(find.text('2 preview'), findsOneWidget);
    final card = find.byType(Image);
    expect(card, findsOneWidget);
    expect(t.getSize(card).aspectRatio, closeTo(16 / 9, .001));
    await t.tap(card);
    await t.pump();
    expect(calls, ['comaruChannel']);
    await t.ensureVisible(find.text('RxPlayer'));
    await t.pump();
    await t.tap(find.text('RxPlayer'));
    await t.pump();
    expect(find.text('за источники музыки'), findsOneWidget);
    await t.tap(find.text('Liner'));
    await t.pump();
    expect(calls, ['comaruChannel', 'rxPlaya', 'linerRepo']);
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(find.text('Настройки'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Медиатека'), findsWidgets);
    expect(find.byType(SettingsScreen), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
