import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/streaming.dart';
import 'package:muse/screens/actions.dart';
import 'package:muse/screens/now_playing.dart';

import 'shp_test.dart' show TestPlayer, song;

void main() {
  test('Read stream codec and keep fallback provider offline', () {
    expect(youtubeFormat('https://example.org/?itag=251'), 'Opus');
    expect(youtubeFormat('https://example.org/?itag=140'), 'AAC');
    expect(youtubeFormat('https://example.org/?itag=123456'), isNull);
    final t = Streaming.make('yt:a', 'x', 'y', '', 123, null, 'yt:a');
    expect(audioInfo(t).provider, 'YouTube');
    final saved = Track.fromJson({
      ...t.toJson(),
      'provider': 'SoundCloud',
      'format': 'MP3',
    });
    expect(audioInfo(saved), (provider: 'SoundCloud', format: 'MP3'));
  });
  testWidgets('codec details only in menu, even for known quality', (
    tester,
  ) async {
    final track = Track.fromJson({
      ...song(1).toJson(),
      'format': 'AAC · 160 кбит/с',
    });
    final p = Player([track]);
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: NowPlaying()),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('AAC'), findsNothing);
    expect(find.textContaining('160 кбит'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Ещё'));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Кодек'), findsOneWidget);
    expect(find.text('AAC · 160 кбит/с'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    p.dispose();
  });
  testWidgets('source lives in track menu', (tester) async {
    final p = TestPlayer();
    await tester.pumpWidget(
      PlayerScope(
        player: p,
        child: const MaterialApp(home: Scaffold()),
      ),
    );
    showTrackActions(tester.element(find.byType(Scaffold)), p.current);
    await tester.pumpAndSettle();
    expect(find.text('Источник'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
  });
}
