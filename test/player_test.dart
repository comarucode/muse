import 'package:fake_async/fake_async.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/player.dart';
import 'package:muse/playlists.dart';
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

  Track track(int n, {int seconds = 200, String genre = ''}) =>
      Streaming.make('p$n', 'Song $n', 'Band $n', genre, seconds, null, 'x:$n');

  test('queue edits do not touch the list they came from', () {
    final source = [track(1), track(2), track(3)];
    final player = Player(source)
      ..playNext(source[2])
      ..addToQueue(track(4))
      ..addToQueue(track(4));
    expect(player.queue.map((t) => t.title), [
      'Song 1',
      'Song 3',
      'Song 2',
      'Song 4',
    ]);
    expect(source.map((t) => t.title), ['Song 1', 'Song 2', 'Song 3']);
    player.dispose();
  });

  test('the last session comes back paused at the same place', () {
    final player = Player([track(9)])
      ..restore({
        'queue': [track(1).toJson(), track(2).toJson()],
        'current': track(2).toJson(),
        'playlistOrigin': 'own:42',
        'position': 65000,
        'shuffle': true,
        'repeat': false,
      });
    expect(player.current.title, 'Song 2');
    expect(player.position, const Duration(seconds: 65));
    expect(player.playing, false);
    expect(player.playlistOrigin, 'own:42');
    expect(player.shuffle, true);
    expect(player.queue.length, 2);
    // Dragging the bar before pressing play moves the starting point.
    player.seek(0.5);
    expect(player.position, const Duration(seconds: 100));
    // Garbage is ignored.
    player.restore({
      'queue': [track(1).toJson()],
      'current': track(1).toJson(),
      'position': 'invalid',
    });
    expect(player.current.title, 'Song 2');
    expect(player.playlistOrigin, 'own:42');
    player.dispose();
  });

  test('the queue view starts at the current song', () {
    final player = Player([track(1), track(2), track(3)])
      ..restore({
        'queue': [track(1).toJson(), track(2).toJson(), track(3).toJson()],
        'current': track(2).toJson(),
        'position': 0,
      });
    expect(player.upcoming.map((t) => t.title), ['Song 2', 'Song 3']);
    player
      ..removeFromQueue(track(3))
      ..removeFromQueue(track(2));
    expect(player.upcoming.map((t) => t.title), ['Song 2']);
    player.dispose();
  });

  test('failures are explained in plain words', () {
    expect(
      Player.explain('SignInConfirmNotBotException: LOGIN_REQUIRED'),
      contains('YouTube'),
    );
    expect(Player.explain(const SocketException('x')), 'Нет связи с сервером');
    expect(Player.explain(StateError('x')), 'Не удалось воспроизвести');
  });

  test('upcoming songs can be rearranged, the current one cannot', () {
    final player = Player([track(1), track(2), track(3), track(4)]);
    player.moveUpcoming(3, 1);
    expect(player.upcoming.map((t) => t.title), [
      'Song 1',
      'Song 4',
      'Song 2',
      'Song 3',
    ]);
    player
      ..moveUpcoming(0, 2)
      ..moveUpcoming(1, 0);
    expect(player.upcoming.first.title, 'Song 1');
    expect(player.upcoming[1].title, 'Song 4');
    player.moveUpcoming(1, 99);
    expect(player.upcoming.last.title, 'Song 4');
    player.dispose();
  });

  test('shuffle plays everything once and can go back', () {
    final songs = [
      for (var n = 1; n <= 6; n++)
        Track(900 + n, 'S$n', 'a', 'g', 600, track(n).cover),
    ];
    final player = Player(songs)..toggleShuffle();
    player.play(songs.first, songs);
    final order = [player.current.id];
    for (var i = 0; i < 5; i++) {
      player.skip(1);
      order.add(player.current.id);
    }
    expect(order.toSet(), hasLength(6));
    player.skip(-1);
    expect(player.current.id, order[4]);
    player.skip(-1);
    expect(player.current.id, order[3]);
    player.dispose();
  });

  test('the sleep timer pauses, and can be switched off', () {
    // Tracks without audio, which the player times itself.
    Track silent(int n) {
      final t = track(n);
      return Track(t.id, t.title, t.artist, t.genre, 600, t.cover);
    }

    fakeAsync((time) {
      final player = Player([silent(1), silent(2)]);
      player.toggle();
      expect(player.playing, true);
      player.sleep(after: const Duration(minutes: 1));
      time.elapse(const Duration(seconds: 55));
      expect(player.playing, true);
      time.elapse(const Duration(seconds: 6));
      expect(player.playing, false);
      expect(player.sleeping, false);

      player.toggle();
      player.sleep(after: const Duration(minutes: 1));
      time.elapse(const Duration(seconds: 55));
      player.sleep();
      time.elapse(const Duration(seconds: 30));
      expect(player.playing, true);
      player.dispose();
    });
  });

  test('own playlists are saved', () async {
    final lists = Playlists.instance..create('  Night  ', track(1));
    lists.create('   ');
    final id = lists.all.single.id;
    lists
      ..flip(id, track(2))
      ..flip(id, track(1));
    await Store.write('flush', 1);
    final saved = await Store.read('playlists') as List;
    expect((saved.single as Map)['name'], 'Night');
    expect(((saved.single as Map)['tracks'] as List).length, 1);
    lists.delete(id);
    expect(lists.all, isEmpty);
  });

  test('collections only claim what is in them', () {
    final catalog = LiveRepository.build([
      for (var i = 0; i < 4; i++) track(i, seconds: 120, genre: 'house'),
      for (var i = 4; i < 9; i++) track(i, seconds: 300),
    ]);
    expect(catalog.playlists.map((p) => p.title), [
      'В тренде',
      'House',
      'Короткие',
      'Долгие',
    ]);
  });
}
