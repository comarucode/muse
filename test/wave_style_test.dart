import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/screens/wave_style.dart';
import 'package:muse/screens/settings.dart';
import 'package:muse/store.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const pick = MethodChannel('muse/share');
  final messenger = binding.defaultBinaryMessenger;
  tearDown(() {
    WaveStyle.current.value = const WaveStyle();
    messenger.setMockMethodCallHandler(pick, null);
    messenger.setMockMethodCallHandler(Store.channel, null);
  });
  test('private photo survives reload, cancellation and reset', () async {
    final dir = await Directory.systemTemp.createTemp('wave-style-');
    addTearDown(() => dir.delete(recursive: true));
    messenger.setMockMethodCallHandler(Store.channel, (call) async => dir.path);
    final temp = await File('assets/shp/00.webp')
        .copy('${dir.path}/selection.img');
    messenger.setMockMethodCallHandler(pick, (call) async {
      expect(call.method, 'wavePhoto');
      return temp.path;
    });
    final path = await WaveStyle.pick();
    expect(await temp.exists(), false);
    expect(await File(path!).length(), greaterThan(100));
    await WaveStyle(
      photo: path,
      weather: Weather.snow,
      shade: .71,
      crop: Alignment.centerLeft,
    ).save();
    WaveStyle.current.value = const WaveStyle();
    await WaveStyle.load();
    final saved = WaveStyle.current.value;
    expect(saved.photo, path);
    expect(saved.crop, Alignment.centerLeft);
    expect(saved.weather, Weather.snow);
    expect(saved.shade, .71);
    messenger.setMockMethodCallHandler(pick, (call) async => null);
    expect(await WaveStyle.pick(), null);
    expect(WaveStyle.current.value, same(saved));
    await const WaveStyle().save();
    expect(await File(path).exists(), false);
    await WaveStyle.load();
    expect(WaveStyle.current.value.photo, isNull);
    expect(WaveStyle.current.value.weather, Weather.off);
  });
  testWidgets('settings preview on compact phone does not commit on back', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await t.tap(find.text('Фон Muse Wave'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    for (final name in ['Звёзды', 'Снег', 'Без эффекта']) {
      await t.tap(find.text(name));
      await t.pump();
      await t.pump(const Duration(milliseconds: 330));
      expect(
        find.byType(Slider),
        name == 'Без эффекта' ? findsNothing : findsOneWidget,
      );
    }
    await t.tap(find.text('Снег'));
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(WaveStyle.current.value.weather, Weather.off);
    expect(t.takeException(), isNull);
  });
}
