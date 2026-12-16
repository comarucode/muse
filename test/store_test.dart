import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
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

  test('a damaged record or file does not take the rest with it', () async {
    final good = Streaming.make('g', 'Good', 'A', '', 100, null, 'x:1');
    final list = Track.listFrom([
      good.toJson(),
      {'id': 'oops'},
      7,
    ]);
    expect(list.single.title, 'Good');
    expect(Track.listFrom('nonsense'), isEmpty);

    File('${dir.path}/likes.json').writeAsStringSync('[{"id": 1, ');
    expect(await Store.read('likes'), null);
    expect(File('${dir.path}/likes.json.bad').existsSync(), true);
  });
}
