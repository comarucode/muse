import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/streaming.dart';
import 'package:muse/downloads.dart';
import 'package:muse/screens/download_ui.dart';
import 'package:muse/store.dart';
import 'package:muse/data.dart';
import 'package:muse/cover.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test('SoundCloud selects the available profile', () {
    final data = {
      'id': 1,
      'title': 'Test',
      'duration': 120000,
      'media': {
        'transcodings': [
          for (final v in [160, 96, 128, 256])
            {
              'preset': v == 128 ? 'mp3_0_1' : 'aac_${v}k',
              'url': 'https://example.org/$v',
              'format': {
                'protocol': v == 256
                    ? 'encrypted_hls'
                    : v == 128
                    ? 'progressive'
                    : 'hls',
                'mime_type': v == 128 ? 'audio/mpeg' : 'audio/mp4',
              },
            },
        ],
      },
    };
    for (int i = 0; i < 3; i++) {
      expect(
        Streaming.selectSoundCloud(data, i)?.endpoint,
        'https://example.org/${[96, 128, 160][i]}',
      );
    }
  });
  test(
    'network switching, removable storage and clearing both volumes',
    () async {
      final dir = await Directory.systemTemp.createTemp('quality');
      final sd = '${dir.path}/card';
      final messenger = binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        Store.channel,
        (call) async => dir.path,
      );
      Future<void> device(bool wifi, bool mounted) async {
        await File('${dir.path}/device.json')
            .writeAsString(jsonEncode({'wifi': wifi, if (mounted) 'sd': sd}));
      }

      try {
        for (int i = 0; i < 2; i++) {
          final folder = Directory(
            i == 0 ? '${dir.path}/downloads/0' : '$sd/1',
          );
          await folder.create(recursive: true);
          final t = Track(
            i,
            'A',
            'B',
            'C',
            80,
            CoverStyle.values.first,
            endpoint: 'https://example.org/$i',
          );
          await File('${folder.path}/track.json')
              .writeAsString(jsonEncode({'track': t.toJson(), 'bytes': 1}));
          await File('${folder.path}/audio.bin').writeAsBytes([1]);
        }
        await device(true, true);
        final d = Downloads();
        await d.init();
        expect(d.quality, 2);
        expect(d.saved.length, 2);
        d.mobileQuality = 0;
        d.useCard = true;
        d.update();
        await Store.write('flush', true);
        await device(false, false);
        await d.refreshDevice();
        expect(d.quality, 0);
        expect(d.missing, true);
        expect(d.saved.length, 1);
        await device(false, true);
        final other = Downloads();
        await other.init();
        expect(other.quality, 0);
        expect(other.useCard, true);
        expect(other.cardBytes, 1);
        expect(other.file(1).path, startsWith(sd));
        await other.clearAll();
        expect(other.bytes, 0);
        expect(Directory('$sd/1').existsSync(), false);
        expect(Directory('${dir.path}/downloads/0').existsSync(), false);
        await Store.write('flush', true);
      } finally {
        messenger.setMockMethodCallHandler(Store.channel, null);
        await dir.delete(recursive: true);
      }
    },
  );
  testWidgets(
    'download settings fit a narrow screen and select independently',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.runAsync(() async {
        await (FontLoader(
          'Onest',
        )..addFont(rootBundle.load('assets/fonts/Onest.ttf'))).load();
      });
      await t.pumpWidget(const MaterialApp(home: DownloadSettings()));
      await t.pumpAndSettle();
      await t.tap(find.text('Экономия').first);
      await t.pumpAndSettle();
      expect(Downloads.instance.wifiQuality, 0);
      expect(Downloads.instance.mobileQuality, 1);
      await t.scrollUntilVisible(find.text('Удалить все скачанные треки'), 240);
      await t.pumpAndSettle();
      expect(find.text('Удалить все скачанные треки'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
