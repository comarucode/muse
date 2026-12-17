import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/output.dart';
import 'package:muse/player.dart';
import 'package:muse/player_look.dart';
import 'package:muse/screens/output_sheet.dart';

import 'shp_test.dart' show TestPlayer;

const channel = MethodChannel('muse/output');

Map<String, Object?> phone({int? active, int? chosen}) => {
  'devices': [
    {'id': 7, 'type': 8, 'kind': 'bluetooth', 'name': 'WH-1000XM4'},
    {'id': 2, 'type': 2, 'kind': 'speaker', 'name': 'Pixel 8'},
    {'id': 9, 'type': 8, 'kind': 'bluetooth', 'name': 'JBL Charge 5'},
    {'id': 4, 'type': 4, 'kind': 'wired', 'name': ''},
    {'id': 5, 'type': 99, 'kind': 'nothing we know', 'name': 'x'},
  ],
  'active': ?active,
  'chosen': ?chosen,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the phone list reads in the order people reach for things', () {
    final out = AudioOutput.instance..take(phone(active: 7));
    expect(out.devices.map((d) => d.id), [2, 4, 7, 9]);
    expect(out.current!.title, 'WH-1000XM4');
    expect(out.devices.first.title, 'Этот телефон');
    expect(out.devices.first.detail, 'Динамик · Pixel 8');
    expect(out.devices[1].title, 'Наушники по проводу');
    expect(out.chosen, isNull);
  });

  test('without a playing track the active device comes by its type', () {
    final out = AudioOutput.instance..take({...phone(), 'activeType': 4});
    expect(out.current!.kind, OutputKind.wired);
  });

  test('pictures follow what the Bluetooth name says', () {
    OutputDevice bt(String name) =>
        OutputDevice(1, 8, OutputKind.bluetooth, name);
    expect(outputIcon(bt('JBL Flip 6')), CupertinoIcons.hifispeaker);
    expect(outputIcon(bt('Яндекс Станция Мини')), CupertinoIcons.hifispeaker);
    expect(outputIcon(bt('Galaxy Buds2 Pro')), CupertinoIcons.headphones);
    expect(outputIcon(bt('JBL Tune 510BT')), CupertinoIcons.headphones);
    expect(outputIcon(bt('Toyota Camry')), CupertinoIcons.car_detailed);
    expect(
      outputIcon(const OutputDevice(2, 2, OutputKind.speaker, 'Pixel')),
      CupertinoIcons.device_phone_portrait,
    );
  });

  test('old player layouts get «Где играет» before «Ещё»', () {
    expect(
      PlayerLook.fromJson({
        'strip': ['lyrics', 'shp', 'silk', 'sleep', 'more'],
      }).strip,
      ['lyrics', 'shp', 'silk', 'sleep', 'output', 'more'],
    );
    expect(
      PlayerLook.fromJson({
        'strip': ['more', 'lyrics', 'shp', 'silk', 'sleep'],
      }).strip,
      ['more', 'lyrics', 'shp', 'silk', 'sleep', 'output'],
    );
    expect(PlayerLook().strip, stripButtons);
    expect(stripButtons.indexOf('output'), stripButtons.indexOf('more') - 1);
  });

  testWidgets('the sheet switches where the music plays', (t) async {
    final calls = <MethodCall>[];
    var active = 2;
    int? chosen;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      c,
    ) async {
      calls.add(c);
      if (c.method == 'choose') {
        chosen = c.arguments as int?;
        active = chosen ?? 7;
      }
      if (c.method == 'system') return true;
      if (c.method == 'bluetooth') return true;
      return phone(active: active, chosen: chosen);
    });
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await t.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final p = TestPlayer();
    await t.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(
          home: Scaffold(body: Center(child: OutputButton(size: 1))),
        ),
      ),
    );
    await AudioOutput.instance.refresh();
    await t.pump();
    expect(find.bySemanticsLabel('Где играет: Этот телефон'), findsOneWidget);
    await t.tap(find.byType(OutputButton));
    await t.pumpAndSettle();
    expect(find.text('Где играет'), findsOneWidget);
    expect(find.text('Сейчас — Этот телефон'), findsOneWidget);
    expect(find.text('Играет здесь'), findsOneWidget);
    expect(find.text('JBL Charge 5'), findsOneWidget);
    expect(find.text('WH-1000XM4'), findsOneWidget);
    expect(find.byType(LiveBars), findsOneWidget);

    await t.tap(find.text('WH-1000XM4'));
    await t.pumpAndSettle();
    expect(calls.last.method, 'choose');
    expect(calls.last.arguments, 7);
    expect(find.text('Сейчас — WH-1000XM4'), findsOneWidget);
    expect(AudioOutput.instance.chosen, 7);
    expect(find.textContaining('Пусть решает телефон'), findsOneWidget);

    await t.tap(find.textContaining('Пусть решает телефон'));
    await t.pumpAndSettle();
    expect(calls.last.arguments, isNull);
    expect(AudioOutput.instance.chosen, isNull);
    expect(find.textContaining('Пусть решает телефон'), findsNothing);

    await t.tap(find.text('Подключить'));
    await t.pump();
    expect(calls.last.method, 'bluetooth');
    await t.tap(find.text('Другие'));
    await t.pump();
    expect(calls.last.method, 'system');

    // Headphones taken away: the phone says so and the sheet follows.
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'muse/output',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('changed', {
          'devices': [
            {'id': 2, 'type': 2, 'kind': 'speaker', 'name': 'Pixel 8'},
          ],
          'active': 2,
        }),
      ),
      (_) {},
    );
    await t.pumpAndSettle();
    expect(find.text('WH-1000XM4'), findsNothing);
    expect(find.text('Сейчас — Этот телефон'), findsOneWidget);
    await t.tap(find.byTooltip('Закрыть'));
    await t.pumpAndSettle();
  });
}
