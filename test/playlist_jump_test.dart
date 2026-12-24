import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/playlists.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/shell.dart';
import 'package:muse/widgets.dart';

import 'shp_test.dart' show TestPlayer, song;

class PlaylistPlayer extends TestPlayer {
  String? origin;

  @override
  String? get playlistOrigin => origin;
}

void main() {
  testWidgets('jump follows playback from the open playlist', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final playlists = Playlists.instance;
    final id = playlists.create('Длинный список')!;
    playlists.addAll(id, List.generate(90, (i) => song(i + 1)));
    addTearDown(() => playlists.delete(id));
    final player = PlaylistPlayer()..id = 87;
    addTearDown(player.dispose);
    await tester.pumpWidget(
      PlayerScope(
        player: player,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openOwnPlaylist(context, id),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayer), findsOneWidget);
    final jump = find.text('Где играет?');
    expect(jump, findsNothing);

    player.on = true;
    player.origin = 'own:${id + 1}';
    player.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(jump, findsNothing);

    player.origin = 'own:$id';
    player.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(jump, findsOneWidget);
    await tester.tap(jump);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(
      find.widgetWithText(TrackRow, 'Track 87').hitTestable(),
      findsOneWidget,
    );
    expect(jump, findsNothing);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 440));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(jump, findsOneWidget);
    player.toggle();
    await tester.pumpAndSettle();
    expect(jump, findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    expect(jump, findsOneWidget);
  });
}
