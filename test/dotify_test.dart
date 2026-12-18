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
import 'package:muse/playlists.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/playlist_file.dart';
import 'package:muse/screens/shared_playlist.dart';
import 'package:muse/store.dart';
import 'package:muse/yandex_import.dart';

import 'shp_test.dart' show TestPlayer;

/// A playlist the way Dotify's «В файл» writes it.
String exported() => const JsonEncoder.withIndent('  ').convert({
  'id': 'pl_7f3a',
  'title': 'Ночная дорога',
  'cover_art': 'https://i.scdn.co/image/ab67616d0000b273aa',
  'source': 'local',
  'tracks_count': 4,
  'created_at': 1765000000000,
  'tracks': [
    {
      'id': '4uLU6hMCjMI75M1A2tKUQC',
      'title': 'Группа крови',
      'artist': 'Кино',
      'artists': [
        {'id': '1', 'name': 'Кино'},
      ],
      'album': 'Группа крови',
      'duration': 287,
      'cover_art': 'https://i.scdn.co/image/ab67616d0000b273bb',
      'explicit': false,
      'liked': true,
      'source': 'spotify',
    },
    {
      'id': '41262014',
      'title': 'Искала',
      'artist': 'Земфира',
      'duration': 236,
      'cover_art': 'data:image/png;base64,AAAA',
      'source': 'yandex',
      'url': '',
      'type': 'audio',
    },
    {
      'id': 'dQw4w9WgXcQ',
      'title': 'Выхода нет',
      'artist': 'Сплин',
      'duration': 255,
      'source': 'youtube',
    },
    // The same song once more, and a broken row.
    {'id': 'x', 'title': 'группа крови', 'artist': 'КИНО', 'duration': 287},
    {'id': 'y', 'title': '', 'artist': 'Никто'},
  ],
});

Track source(int id, String title, String artist, int seconds) => Track(
  id,
  title,
  artist,
  'Music',
  seconds,
  CoverStyle.values.first,
  endpoint: 'yt:v$id',
  provider: 'YouTube',
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('a Dotify export becomes the rows of a playlist', () {
    final list = DotifyFile.read(exported());
    expect(list.title, 'Ночная дорога');
    expect(list.cover, 'https://i.scdn.co/image/ab67616d0000b273aa');
    expect(
      [for (final r in list.tracks) '${r.artist} — ${r.title}'],
      ['Кино — Группа крови', 'Земфира — Искала', 'Сплин — Выхода нет'],
    );
    final [kino, zemfira, _] = list.tracks;
    expect(kino.seconds, 287);
    expect(kino.album, 'Группа крови');
    expect(kino.cover, 'https://i.scdn.co/image/ab67616d0000b273bb');
    expect(kino.id, 'spotify:4uLU6hMCjMI75M1A2tKUQC');
    // A picture inlined in the file is not a link Muse can show.
    expect(zemfira.cover, isNull);
    expect(list.tracks.every((r) => r.direct == null), isTrue);
  });

  test('other shapes: a bare list, milliseconds, several playlists', () {
    final bare = DotifyFile.read(
      jsonEncode([
        {
          'name': 'Faded',
          'artists': ['Alan Walker'],
          'duration_ms': 212000,
          'album': {'name': 'Different World'},
        },
      ]),
    );
    expect(bare.title, 'Из Dotify');
    expect(bare.tracks.single.artist, 'Alan Walker');
    expect(bare.tracks.single.seconds, 212);
    expect(bare.tracks.single.album, 'Different World');

    final many = DotifyFile.read(
      '\ufeff${jsonEncode({
        'playlists': [
          {
            'title': 'Один',
            'tracks': [
              {'title': 'A', 'artist': 'X', 'duration': 100},
            ],
          },
          {
            'title': 'Два',
            'tracks': [
              {'title': 'B', 'artist': 'Y', 'duration': 200000},
            ],
          },
        ],
      })}',
    );
    expect(many.title, 'Из Dotify');
    expect([for (final r in many.tracks) r.seconds], [100, 200]);
  });

  test('songs Dotify never played (length 0) still find themselves', () async {
    final list = DotifyFile.read(
      jsonEncode({
        'title': 'Любимые',
        'tracks': [
          {'title': 'дом', 'artist': 'nyan.mp3', 'duration': 0},
          {'title': 'TNT', 'artist': 'whitek3d', 'duration': 0},
          {'title': 'волк', 'artist': 'голодный', 'duration': 0},
        ],
      }),
    );
    YandexImport.search = (q) async => [
      // Only remixes, near titles and other people: nothing is taken.
      if (q.contains('nyan')) ...[
        source(1, 'дом (slowed)', 'nyan.mp3', 140),
        source(2, 'дом 2', 'nyan.mp3', 150),
        source(3, 'дом', 'Кто-то другой', 150),
      ],
      // An «Artist - Title» upload on someone else's channel.
      if (q.contains('whitek3d')) ...[
        source(4, 'TNT (Remix)', 'whitek3d', 120),
        source(5, 'whitek3d - TNT [prod. x]', 'reposts', 131),
      ],
      if (q.contains('голодный')) source(6, 'Волк', 'голодный', 170),
    ];
    final found = [
      for (final r in list.tracks) (await YandexImport.find(r))?.id,
    ];
    expect(found, [null, 5, 6]);
  });

  test('files that are not playlists say why', () {
    String why(String text) {
      try {
        DotifyFile.read(text);
      } on DotifyError catch (e) {
        return e.message;
      }
      return 'opened';
    }

    expect(why('PK\u0003\u0004 not json'), contains('Это не плейлист'));
    expect(why('{"theme": "dark"}'), contains('Это не плейлист'));
    expect(why('{"title": "Пусто", "tracks": []}'), 'В файле нет треков');
  });

  test('the picker: backing out, a big file, a broken one', () async {
    addTearDown(() => MuseFile.native = (_, _) async => null);
    Future<YandexList?> pick(Object? answer) {
      MuseFile.native = (_, _) async => answer;
      return MuseFile.pick();
    }

    expect(await pick(null), isNull);
    expect(pick('big'), throwsA(isA<DotifyError>()));
    expect(pick('error'), throwsA(isA<DotifyError>()));
    expect((await pick({'text': exported()}))!.tracks, hasLength(3));
  });

  testWidgets('Импорт → Плейлист из файла (Dotify) → a new playlist', (
    t,
  ) async {
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('muse-dotify'),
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
    // Covers off: pictures from the network need a cache the test lacks.
    MuseFile.native = (method, _) async => {
      'text': exported().replaceAll('https://i.scdn.co', 'data:'),
    };
    addTearDown(() => MuseFile.native = (_, _) async => null);
    YandexImport.search = (q) async => [
      if (q.contains('Кино')) source(2, 'Группа крови', 'Кино', 288),
      if (q.contains('Земфира')) source(3, 'Искала', 'Земфира', 236),
      // Same title, wrong artist and length: must not be taken.
      if (q.contains('Сплин')) source(4, 'Выхода нет', 'Кавер-группа', 300),
    ];
    final player = TestPlayer();
    addTearDown(player.dispose);
    await t.pumpWidget(
      PlayerScope(
        player: player,
        child: const MaterialApp(
          home: Scaffold(body: LibraryScreen(Catalog([], []))),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Своя музыка'));
    await t.pumpAndSettle();
    expect(find.text('Плейлист из файла'), findsOneWidget);
    await t.tap(find.text('Плейлист из файла'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
    expect(find.byType(SharedPlaylistScreen), findsOneWidget);
    expect(find.text('Ночная дорога'), findsOneWidget);
    expect(find.text('Из файла  ·  3 трека  ·  12 мин'), findsOneWidget);
    expect(find.textContaining('Не нашлось: 1'), findsOneWidget);
    await t.drag(find.byType(ListView).last, const Offset(0, -500));
    await t.pumpAndSettle();
    expect(find.text('Сплин · не нашлось'), findsOneWidget);
    await t.drag(find.byType(ListView).last, const Offset(0, 800));
    await t.pumpAndSettle();

    await t.tap(find.text('Добавить плейлист'));
    await t.pumpAndSettle();

    expect(find.byType(SharedPlaylistScreen), findsNothing);
    final made = Playlists.instance.all.firstWhere(
      (p) => p.name == 'Ночная дорога',
    );
    expect(made.tracks.map((e) => e.title), ['Группа крови', 'Искала']);
    expect(find.text('Добавлено 2 трека в «Ночная дорога»'), findsOneWidget);
  });
}
