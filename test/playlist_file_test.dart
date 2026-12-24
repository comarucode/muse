import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/cover.dart';
import 'package:muse/data.dart';
import 'package:muse/dotify_import.dart';
import 'package:muse/downloads.dart';
import 'package:muse/player.dart';
import 'package:muse/playlist_file.dart';
import 'package:muse/playlists.dart';
import 'package:muse/screens/library.dart' show openOwnPlaylist;
import 'package:muse/screens/shared_playlist.dart';
import 'package:muse/store.dart';
import 'package:muse/yandex_import.dart';

import 'shp_test.dart' show TestPlayer;

Track song(
  int id,
  String title,
  String artist,
  int seconds,
  String endpoint, {
  String? auth,
  String? art,
}) => Track(
  id,
  title,
  artist,
  'Рок',
  seconds,
  CoverStyle.values[(id + 3) % CoverStyle.values.length],
  endpoint: endpoint,
  auth: auth,
  art: art,
  provider: endpoint.startsWith('yt:') ? 'YouTube' : null,
  releaseName: id == 1 ? 'Группа крови' : null,
);

final road = [
  song(1, 'Группа крови', 'Кино', 287, 'yt:abc', art: 'https://i/1.jpg'),
  song(
    2,
    'Искала',
    'Земфира',
    236,
    'https://api-v2.soundcloud.com/media/soundcloud:tracks:7/stream/hls',
    auth: 'sc-track-key',
  ),
  song(3, 'Выхода нет', 'Сплин', 255, 'ya:41262014', auth: 'secret'),
  song(4, 'Мой голос', 'Я сам', 200, 'local:4', art: '/data/user/0/x.jpg'),
];

/// Remembers what it was asked to play.
class Recorder extends TestPlayer {
  Track? played;
  List<Track>? given;

  @override
  Future<void> play(
    Track track, [
    List<Track>? queue,
    Duration from = Duration.zero,
    bool asWave = false,
    String? playlistOrigin,
  ]) async {
    played = track;
    given = queue;
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('a .muse file keeps where songs play, and nothing personal', () {
    final text = MuseFile.encode(
      'Дорога',
      road,
      now: DateTime.utc(2026, 12, 18, 16, 40),
    );
    final json = jsonDecode(text) as Map;
    expect(json['muse'], 'playlist');
    expect(json['version'], 1);
    expect(json['made'], '2026-12-18T16:40:00.000Z');
    expect(json['count'], 4);
    final [kino, zemfira, splin, mine] = json['tracks'] as List;
    expect(kino, containsPair('endpoint', 'yt:abc'));
    expect(kino, containsPair('album', 'Группа крови'));
    expect(kino, containsPair('art', 'https://i/1.jpg'));
    // SoundCloud's per-track key goes along; account keys never do.
    expect(zemfira, containsPair('auth', 'sc-track-key'));
    expect((splin as Map).containsKey('auth'), isFalse);
    // The sender's own file stays home: only its name travels.
    expect((mine as Map).containsKey('endpoint'), isFalse);
    expect(mine.containsKey('art'), isFalse);
    expect(mine['title'], 'Мой голос');

    final back = MuseFile.read(text);
    expect(back.title, 'Дорога');
    expect(back.cover, 'https://i/1.jpg');
    expect(
      [for (final r in back.tracks) r.title],
      ['Группа крови', 'Искала', 'Выхода нет', 'Мой голос'],
    );
    final t = back.tracks.first.direct!;
    expect(t.id, 1);
    expect(t.endpoint, 'yt:abc');
    expect(t.seconds, 287);
    expect(t.provider, 'YouTube');
    expect(t.cover, road.first.cover);
    expect(back.tracks[1].direct!.auth, 'sc-track-key');
    expect(back.tracks.last.direct, isNull);
  });

  test('what plays here as it is, and file names', () {
    expect(MuseFile.plays(road[0]), isTrue); // YouTube is on in tests.
    expect(MuseFile.plays(road[1]), isTrue);
    expect(MuseFile.plays(road[2]), isFalse); // Yandex is not connected.
    expect(MuseFile.plays(road[3]), isFalse);
    expect(MuseFile.fileName('Ночная дорога'), 'Ночная дорога.muse');
    expect(MuseFile.fileName('AC/DC: лучшее?'), 'AC DC лучшее.muse');
    expect(MuseFile.fileName('  '), 'Плейлист.muse');
    expect(MuseFile.fileName('.скрытый'), 'Плейлист .скрытый.muse');
    expect(MuseFile.fileName('а' * 200).length, 80 + '.muse'.length);
  });

  test('Dotify files and nonsense go through the same door', () {
    final dotify = MuseFile.read(
      jsonEncode({
        'title': 'Любимые',
        'tracks': [
          {'title': 'дом', 'artist': 'nyan.mp3', 'duration': 0},
        ],
      }),
    );
    expect(dotify.title, 'Любимые');
    expect(dotify.tracks.single.direct, isNull);
    expect(() => MuseFile.read('not json'), throwsA(isA<DotifyError>()));
    expect(
      () => MuseFile.read('{"muse": "playlist", "tracks": []}'),
      throwsA(isA<DotifyError>()),
    );
    expect(
      () => MuseFile.fromNative('big'),
      throwsA(
        isA<DotifyError>().having((e) => e.message, 'message', contains('16')),
      ),
    );
  });

  Future<Recorder> app(WidgetTester t, Widget home) async {
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('muse-file'),
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Store.channel,
      (call) async => dir!.path,
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Store.channel,
        null,
      ),
    );
    await t.runAsync(() async {
      await Downloads.instance.init();
      final font = FontLoader('Onest')
        ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
      await font.load();
    });
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final player = Recorder();
    addTearDown(player.dispose);
    await t.pumpWidget(
      PlayerScope(
        player: player,
        child: MaterialApp(home: Scaffold(body: home)),
      ),
    );
    await t.pumpAndSettle();
    return player;
  }

  // Pictures from the network need a cache the tests lack.
  List<Track> plain(List<Track> l) => [
    for (final t in l) Track.fromJson(t.toJson()..['art'] = null),
  ];

  testWidgets('a playlist page sends and saves itself as a file', (t) async {
    final calls = <(String, Map<String, String>)>[];
    Object? answer = true;
    MuseFile.native = (method, args) async {
      calls.add((method, args));
      return answer;
    };
    addTearDown(() => MuseFile.native = (_, _) async => null);
    await app(
      t,
      Builder(
        builder: (context) => TextButton(
          onPressed: () {
            final id = Playlists.instance.create('Дорога')!;
            Playlists.instance.addAll(id, plain(road));
            openOwnPlaylist(context, id);
          },
          child: const Text('open'),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Поделиться'));
    await t.pumpAndSettle();
    expect(find.text('Отправить'), findsOneWidget);
    expect(find.text('Сохранить в файл'), findsOneWidget);
    expect(find.textContaining('Свои файлы (1)'), findsOneWidget);
    await t.tap(find.text('Отправить'));
    await t.pumpAndSettle();
    final (method, args) = calls.single;
    expect(method, 'playlistShare');
    expect(args['name'], 'Дорога.muse');
    expect(MuseFile.read(args['text']!).tracks, hasLength(4));

    await t.tap(find.byTooltip('Поделиться'));
    await t.pumpAndSettle();
    await t.tap(find.text('Сохранить в файл'));
    await t.pumpAndSettle();
    expect(calls.last.$1, 'playlistSave');
    expect(find.text('Сохранено: Дорога.muse'), findsOneWidget);

    // Backing out of the save dialog says nothing.
    answer = null;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Поделиться'));
    await t.pumpAndSettle();
    await t.tap(find.text('Сохранить в файл'));
    await t.pumpAndSettle();
    expect(find.textContaining('Не получилось'), findsNothing);
  });

  testWidgets('an opened file: songs play at once, then go into Любимое', (
    t,
  ) async {
    YandexImport.search = (q) async => [
      if (q.contains('Сплин'))
        Track(
          9,
          'Выхода нет',
          'Сплин',
          'Рок',
          256,
          CoverStyle.values.first,
          endpoint: 'yt:splin',
          provider: 'YouTube',
        ),
    ];
    final text = MuseFile.encode('Дорога', plain(road));
    late BuildContext context;
    final player = await app(
      t,
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    openIncomingFile(context, {'text': text});
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();

    expect(find.byType(SharedPlaylistScreen), findsOneWidget);
    expect(find.text('Дорога'), findsOneWidget);
    expect(find.text('Вам поделились  ·  4 трека  ·  16 мин'), findsOneWidget);
    // YouTube and SoundCloud as they came; Yandex (not connected here) found
    // again; the sender's own song is nowhere.
    expect(find.textContaining('Не нашлось: 1'), findsOneWidget);

    await t.tap(find.byTooltip('Слушать'));
    await t.pump();
    expect(player.played?.title, 'Группа крови');
    expect(player.given, hasLength(3));

    await t.tap(find.byTooltip('В Любимое'));
    await t.pumpAndSettle();
    expect(find.byType(SharedPlaylistScreen), findsNothing);
    expect(player.likedTracks.map((e) => e.title), [
      'Группа крови',
      'Искала',
      'Выхода нет',
    ]);
    expect(find.text('Добавлено 3 трека в «Любимое»'), findsOneWidget);
  });

  testWidgets('a file that is not a playlist says so', (t) async {
    late BuildContext context;
    await app(
      t,
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    openIncomingFile(context, {'text': 'PK\u0003\u0004'});
    await t.pumpAndSettle();
    expect(find.byType(SharedPlaylistScreen), findsNothing);
    expect(find.textContaining('Это не плейлист'), findsOneWidget);
  });
}
