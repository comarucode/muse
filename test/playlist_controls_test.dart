import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/screens/download_ui.dart';
import 'package:muse/downloads.dart';

import 'shp_test.dart' show song;

void main() {
  testWidgets(
    'playlist actions fit 320dp, invoke distinct modes and keep a round progress indicator',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final calls = <bool>[];
      final tracks = [song(1), song(2)];
      final d = Downloads.instance;
      addTearDown(() {
        d.queue.clear();
        d.active = null;
        d.progress = 0;
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: PlaylistControls(
                tracks: tracks,
                enabled: true,
                start: calls.add,
              ),
            ),
          ),
        ),
      );
      final download = find.byType(DownloadButton);
      final shuffle = find.byIcon(CupertinoIcons.shuffle);
      expect(t.getSize(download), const Size.square(54));
      expect(t.getCenter(download).dy, t.getCenter(shuffle).dy);
      await t.tap(find.text('Слушать'));
      await t.pumpAndSettle();
      await t.tap(shuffle);
      await t.pumpAndSettle();
      expect(calls, [false, true]);
      d.queue[tracks.first.id] = tracks.first;
      d.active = tracks.first.id;
      d.progress = .6;
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(
        t
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .value,
        closeTo(.3, .001),
      );
      expect(t.getSize(download), const Size.square(54));
      expect(t.takeException(), isNull);
    },
  );
}
