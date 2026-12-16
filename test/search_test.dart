import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/search.dart';
import 'package:muse/streaming.dart';

import 'shp_test.dart' show TestPlayer, song;

void main() {
  testWidgets('type tabs preserve the query and respect the source', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final player = TestPlayer();
    var calls = 0;
    final warmed = <Track>[];
    await t.pumpWidget(
      PlayerScope(
        player: player,
        child: MaterialApp(
          home: Scaffold(
            body: SearchScreen(
              const Catalog([], []),
              prefetch: warmed.add,
              lookup: (q, s, k) async {
                calls++;
                return [
                  MusicEntry(s, k, 'id', '${s.name} ${k.name}', '', null),
                ];
              },
              songs: (q, s) => Stream.value([song(1)]),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Никса');
    await t.pump(const Duration(milliseconds: 120));
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Ищем…'), findsNothing);
    await t.pump(const Duration(milliseconds: 380));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Track 1'), findsOneWidget);
    expect(warmed.single.id, song(1).id);
    final n = calls;
    for (final k in [Category.artists, Category.albums, Category.songs]) {
      await t.tap(find.text(k.label).first);
      await t.pump(const Duration(milliseconds: 20));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Никса'), findsOneWidget);
      expect(
        find.text('Track 1'),
        k == Category.songs ? findsOneWidget : findsNothing,
      );
      for (final cat in [Category.artists, Category.albums]) {
        expect(
          find.text('soundcloud ${cat.name}'),
          cat == k ? findsOneWidget : findsNothing,
        );
      }
    }
    expect(calls, n);
    await t.tap(find.text('Авторы').first);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('SoundCloud').first);
    await t.pumpAndSettle();
    await t.tap(find.text('SoundCloud').first);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text('soundcloud artists'), findsOneWidget);
    expect(find.text('youtube artists'), findsNothing);
    await t.pumpWidget(const SizedBox());
    player.dispose();
  });
  test('albums exclude ordinary playlists and repeated identifiers', () {
    final list = MusicEntry.cloudEntries({
      'collection': [
        {'title': 'Album', 'id': 3, 'is_album': true},
        {'title': 'Album', 'id': 3, 'is_album': true},
        {'title': 'Mix', 'id': 2, 'is_album': false},
      ],
    }, Category.albums);
    expect(list.single.name, 'Album');
  });
}
