import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/deck.dart';
import 'package:muse/deck_specs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('render all fifteen widget designs with real fonts', () async {
    for (final f in {
      'Onest': 'assets/fonts/Onest.ttf',
      'packages/cupertino_icons/CupertinoIcons':
          'packages/cupertino_icons/assets/CupertinoIcons.ttf',
    }.entries) {
      await (FontLoader(f.key)..addFont(rootBundle.load(f.value))).load();
    }
    final art = DeckArt(
      'Тихий свет',
      'Muse Wave',
      ['Луна • Эхо', 'До рассвета • Сигнал'],
      .41,
      202,
      false,
      true,
      false,
      false,
      null,
    );
    expect(designs.length, 15);
    for (int i = 0; i < 15; i++) {
      final img = await art.draw(i);
      expect(img.width, designs[i].$1 * 2);
      if (const bool.fromEnvironment('PREVIEW')) {
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
          'android/app/src/main/res/drawable-nodpi/sample$i.png',
        );
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data!.buffer.asUint8List());
      }
      final idle = await DeckArt(
        "Muse",
        "Слушать",
        [],
        0,
        0,
        false,
        false,
        false,
        false,
        null,
      ).draw(i);
      final raw = await idle.toByteData(format: ui.ImageByteFormat.png);
      await File("android/app/src/main/res/drawable-nodpi/rest$i.png")
          .writeAsBytes(raw!.buffer.asUint8List());
      idle.dispose();
      img.dispose();
    }
  });
}
