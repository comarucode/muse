import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/store.dart';
import 'package:muse/streaming.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Directory.systemTemp.createTempSync('muse');
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('muse/accounts'),
          (c) async => c.method == 'filesDir' ? dir.path : null,
        );
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('a liked search result survives a restart', () async {
    final demo = (await DemoRepository().load()).tracks;
    final found = Streaming.make(
      'ytABC',
      'Flurry',
      'Minecraft',
      '',
      155,
      null,
      'yt:ABC',
    );
    final player = Player(demo)..like(found);
    expect(player.isLiked(found), true);
    await Store.write('flush', 1);
    final saved = await Store.read('likes') as List;
    final back = Track.fromJson(saved.single as Map);
    expect(
      [back.id, back.title, back.endpoint],
      [found.id, 'Flurry', 'yt:ABC'],
    );
    player.like(back);
    await Store.write('flush', 2);
    expect(await Store.read('likes'), isEmpty);
  });
}
