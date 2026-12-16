import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/cover.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/home_widgets.dart';
import 'package:muse/store.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test('widget actions are ordered, consumed once and reach player', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(Store.channel, (call) async => dir.path);
    final player = Player([
      for (final i in [1, 2, 3])
        Track(i, 'Song', 'Artist', 'Music', 120, CoverStyle.values.first),
    ]);
    final deck = HomeWidgets(player)..dir = dir;
    void press(String key) {
      deck.path('cmd0$key').createSync();
      deck.scan();
      expect(deck.path('cmd0$key').existsSync(), false);
    }

    try {
      press('l');
      deck.scan();
      expect(player.isLiked(player.current), isTrue);
      press('r');
      expect(player.repeat, isTrue);
      press('r');
      press('s');
      expect(player.shuffle, isTrue);
      press('s');
      press('p');
      expect(player.playing, isTrue);
      press('n');
      expect(player.current.id, 2);
      press('b');
      expect(player.current.id, 1);
      press('p');
      expect(player.playing, isFalse);
      await Store.write('done', true);
    } finally {
      player.dispose();
      messenger.setMockMethodCallHandler(Store.channel, null);
      await dir.delete(recursive: true);
    }
  });
}
