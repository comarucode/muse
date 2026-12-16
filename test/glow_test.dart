import "dart:ui" as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/streaming.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/screens/now_playing.dart';

import 'shp_test.dart' show TestPlayer, song;

void main() {
  test(
    'music motion distinguishes lows, attacks, quiet and sustained tones',
    () {
      final m = MusicMotion();
      m.advance(255, .04);
      expect(m.bass, greaterThan(.5));
      expect(m.attack, 0);
      m.advance(0xff0000, .04);
      expect(m.attack, greaterThan(.5));
      for (int i = 0; i < 60; i++) m.advance(0xff00, 1 / 60);
      expect(m.bass, lessThan(.01));
      expect(m.energy, greaterThan(.95));
      expect(m.attack, lessThan(.01));
      for (int i = 0; i < 120; i++) m.advance(0, 1 / 60);
      expect(m.energy, lessThan(.01));
    },
  );
  test('silver shader renders black borders and moving reflections', () async {
    final sh = (await ui.FragmentProgram.fromAsset('shaders/silver.frag'))
        .fragmentShader();
    Future<List<int>> frame(double t) async {
      final r = ui.PictureRecorder();
      final c = Canvas(r);
      SilkPainter(
        AlwaysStoppedAnimation(t),
        .55,
        sh,
        0,
      ).paint(c, const Size(96, 196));
      final pic = r.endRecording();
      final im = await pic.toImage(96, 196);
      final data = (await im.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List()
          .toList();
      im.dispose();
      pic.dispose();
      return data;
    }

    final first = await frame(0);
    expect(first.take(4), [0, 0, 0, 255]);
    expect(
      [for (int i = 0; i < first.length; i += 4) first[i]].any((v) => v > 70),
      true,
    );
    expect(first, isNot(equals(await frame(.02))));
    sh.dispose();
  });

  test('release and both artist IDs survive saved track', () async {
    Map run(String text, String id) => {
      'text': text,
      'navigationEndpoint': {
        'browseEndpoint': {'browseId': id},
      },
    };
    final links = MusicEntry.links([
      {
        'text': {
          'runs': [run('A & B', 'UCa'), run('C', 'UCc'), run('EP', 'MPRE1')],
        },
      },
    ]);
    final track = Track.fromJson({
      ...song(1).toJson(),
      'credits': links.people,
      'releaseName': links.name,
      'releaseId': links.album,
    });
    expect(artistNames(track), ['A & B', 'C']);
    expect(
      (await MusicEntry.albumOf(Track.fromJson(track.toJson())))?.id,
      'MPRE1',
    );
  });
  testWidgets('choose coauthor sheet', (tester) async {
    final t = Track.fromJson({
      ...song(1).toJson(),
      'artist': 'Первый feat. Второй',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => chooseArtist(c, t),
            child: const Text('authors'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('authors'));
    await tester.pumpAndSettle();
    expect(find.text('Первый'), findsOneWidget);
    expect(find.text('Второй'), findsOneWidget);
  });
  testWidgets('ambient animation freezes while paused', (tester) async {
    final p = TestPlayer()..on = true;
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: AmbientScreen()),
      ),
    );
    final clock = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<SilkPainter>()
        .single
        .clock;
    await tester.pump(const Duration(seconds: 1));
    expect(clock.value, greaterThan(0));
    p.toggle();
    await tester.pump();
    final paused = clock.value;
    await tester.pump(const Duration(seconds: 4));
    expect(clock.value, paused);
    await tester.pumpWidget(const SizedBox());
  });
}
