import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/cover.dart';
import 'package:muse/data.dart';
import 'package:muse/downloads.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/screens/link_import.dart';
import 'package:muse/store.dart';
import 'package:muse/streaming.dart' show audioInfo;
import 'package:muse/yandex_import.dart';

import 'shp_test.dart' show TestPlayer;

Map<String, Object?> ya(
  String id,
  String title,
  String artist,
  int seconds, {
  String? album,
  bool cover = true,
}) => {
  'id': id,
  'title': title,
  'durationMs': seconds * 1000,
  if (cover) 'coverUri': 'avatars.yandex.net/get-music-content/$id/%%',
  'artists': [
    {'name': artist},
  ],
  'albums': [
    {'id': 9, 'title': album ?? 'Альбом'},
  ],
};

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
  final asked = <String>[];

  /// Answers like the Yandex API would, recording what was asked.
  void yandex(Map<String, Object?> Function(String path, String? form) answer) {
    YandexImport.send = (url, {form}) async {
      final path = url.replaceFirst('https://api.music.yandex.net', '');
      asked.add(form == null ? path : '$path <- $form');
      return jsonEncode(answer(path, form));
    };
  }

  /// A catalogue with the right songs and a few traps around them.
  void catalogue() {
    YandexImport.search = (q) async => [
      if (q.contains('Кино')) ...[
        source(1, 'Группа крови (Remix)', 'Кино', 290),
        source(2, 'Группа крови', 'Кино', 288),
      ],
      if (q.contains('Земфира')) source(3, 'Искала', 'Земфира', 236),
      // Same title, wrong artist and length: must not be taken.
      if (q.contains('Сплин')) source(4, 'Выхода нет', 'Кавер-группа', 300),
    ];
  }

  setUp(asked.clear);

  test('links are found in pasted text and turned into API paths', () {
    String? path(String s) => YandexLink.parse(s)?.path;
    expect(
      path(
        'Слушаю https://music.yandex.ru/users/ya.listener/playlists/1003?utm_source=share',
      ),
      '/users/ya.listener/playlists/1003',
    );
    expect(
      path('https://music.yandex.ru/playlists/lk.0a1b-2c3d'),
      '/playlist/lk.0a1b-2c3d',
    );
    expect(path('https://music.yandex.com/album/123/track/456'), '/tracks/456');
    expect(
      path('https://music.yandex.ru/album/123'),
      '/albums/123/with-tracks',
    );
    expect(path('https://music.yandex.by/track/77'), '/tracks/77');
    expect(path('https://evil.example/users/a/playlists/1'), isNull);
    expect(path('просто текст'), isNull);
    expect(YandexLink.parse('https://music.yandex.ru/album/1')!.kind, 'Альбом');
  });

  test('a big playlist fetches the rows given by id only', () async {
    yandex(
      (path, form) => path == '/tracks'
          ? {
              'result': [ya('30', 'Выхода нет', 'Сплин', 255)],
            }
          : {
              'result': {
                'title': 'Дорога',
                'cover': {'uri': 'avatars.yandex.net/get-music-user/x/%%'},
                'tracks': [
                  {'id': 10, 'track': ya('10', 'Группа крови', 'Кино', 287)},
                  {'id': 30, 'albumId': 7},
                  {'id': 20, 'track': ya('20', 'Искала', 'Земфира', 236)},
                ],
              },
            },
    );
    final list = await YandexImport.open(
      YandexLink.parse('https://music.yandex.ru/users/me/playlists/3')!,
    );
    expect(asked, ['/users/me/playlists/3', '/tracks <- track-ids=30%3A7']);
    expect(list.title, 'Дорога');
    expect(list.cover, 'https://avatars.yandex.net/get-music-user/x/400x400');
    expect(list.tracks.map((t) => t.title), [
      'Группа крови',
      'Выхода нет',
      'Искала',
    ]);
    expect(list.tracks.first.seconds, 287);
    expect(
      list.tracks.first.cover,
      'https://avatars.yandex.net/get-music-content/10/400x400',
    );
  });

  test('albums read every disc; refusals become plain words', () async {
    yandex(
      (path, form) => {
        'result': {
          'title': 'Звезда по имени Солнце',
          'coverUri': 'avatars.yandex.net/a/%%',
          'volumes': [
            [ya('1', 'Звезда по имени Солнце', 'Кино', 225)],
            [ya('2', 'Пачка сигарет', 'Кино', 268)],
          ],
        },
      },
    );
    final album = await YandexImport.open(
      YandexLink.parse('https://music.yandex.ru/album/1')!,
    );
    expect(album.tracks, hasLength(2));
    expect(album.title, 'Звезда по имени Солнце');

    YandexImport.send = (url, {form}) async => throw const YandexError(451);
    await expectLater(
      YandexImport.open(YandexLink.parse('https://music.yandex.ru/track/1')!),
      throwsA(
        isA<YandexError>().having(
          (e) => e.message,
          'message',
          contains('из этой страны'),
        ),
      ),
    );
    expect(const YandexError(403).message, contains('закрыт'));
  });

  test('only the same recording is taken', () async {
    catalogue();
    final rows = [
      ExternalTrack(
        id: '10',
        title: 'Группа крови',
        artist: 'Кино',
        seconds: 287,
        cover: 'https://y/10',
      ),
      ExternalTrack(
        id: '30',
        title: 'Выхода нет',
        artist: 'Сплин',
        seconds: 255,
      ),
      ExternalTrack(id: '20', title: 'Искала', artist: 'Земфира', seconds: 236),
    ];
    var changes = 0;
    await YandexImport.findAll(
      rows,
      changed: () => changes++,
      stopped: () => false,
    );
    expect(rows.map((r) => r.state), [
      MatchState.found,
      MatchState.missing,
      MatchState.found,
    ]);
    // The original, not the remix next to it.
    expect(rows[0].match!.id, 2);
    // The source had no cover: Yandex's is kept.
    expect(rows[0].match!.art, 'https://y/10');
    expect(rows[0].match!.endpoint, 'yt:v2');
    expect(changes, greaterThanOrEqualTo(6));
  });

  test(
    'with Yandex as a source, its own tracks are taken as they are',
    () async {
      final searched = <String>[];
      YandexImport.search = (q) async {
        searched.add(q);
        return [source(3, 'Искала', 'Земфира', 236)];
      };
      YandexImport.direct = () => true;
      addTearDown(() => YandexImport.direct = () => false);
      yandex(
        (path, form) => {
          'result': {
            'title': 'Дорога',
            'tracks': [
              {'id': 10, 'track': ya('10', 'Группа крови', 'Кино', 287)},
              // Yandex cannot play this one: it is looked for elsewhere.
              {
                'id': 20,
                'track': {
                  ...ya('20', 'Искала', 'Земфира', 236),
                  'available': false,
                },
              },
            ],
          },
        },
      );
      final list = await YandexImport.open(
        YandexLink.parse('https://music.yandex.ru/users/me/playlists/3')!,
      );
      await YandexImport.findAll(
        list.tracks,
        changed: () {},
        stopped: () => false,
      );
      final rows = list.tracks;
      expect(rows.map((r) => r.state), [MatchState.found, MatchState.found]);
      expect(rows[0].match!.endpoint, 'ya:10');
      expect(audioInfo(rows[0].match!).provider, 'Яндекс Музыка');
      expect(
        rows[0].match!.art,
        'https://avatars.yandex.net/get-music-content/10/400x400',
      );
      expect(rows[1].match!.endpoint, 'yt:v3');
      expect(searched, hasLength(1));
      expect(searched.single, contains('Земфира'));
    },
  );

  testWidgets('link → found tracks → Любимое', (t) async {
    final dir = await t.runAsync(
      () => Directory.systemTemp.createTemp('muse-ya'),
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Store.channel,
      (call) async => dir!.path,
    );
    await t.runAsync(() async {
      await Downloads.instance.init();
      final font = FontLoader('Onest')
        ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
      await font.load();
    });
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    catalogue();
    yandex(
      (path, form) => {
        'result': {
          'title': 'Дорога',
          'tracks': [
            {
              'id': 10,
              'track': ya('10', 'Группа крови', 'Кино', 287, cover: false),
            },
            {
              'id': 30,
              'track': ya('30', 'Выхода нет', 'Сплин', 255, cover: false),
            },
            {
              'id': 20,
              'track': ya('20', 'Искала', 'Земфира', 236, cover: false),
            },
          ],
        },
      },
    );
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
    await t.tap(find.text('Из Яндекс Музыки'));
    await t.pumpAndSettle();
    expect(find.byType(YandexImportScreen), findsOneWidget);

    await t.tap(find.text('Найти треки'));
    await t.pump();
    expect(find.textContaining('Нужна ссылка'), findsOneWidget);

    await t.enterText(
      find.byType(TextField),
      'https://music.yandex.ru/users/me/playlists/3',
    );
    await t.tap(find.text('Найти треки'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
    expect(
      find.text('Нашлось 2 из 3 · нажмите, чтобы убрать лишнее'),
      findsOneWidget,
    );
    expect(find.text('Сплин · не нашлось'), findsOneWidget);
    expect(find.text('Кино · YouTube'), findsOneWidget);

    await t.tap(find.text('Дальше · 2 трека'));
    await t.pumpAndSettle();
    expect(find.text('Куда добавить?'), findsOneWidget);
    // The new playlist is named after the Yandex one.
    expect(find.widgetWithText(TextField, 'Дорога'), findsOneWidget);
    await t.tap(find.text('Любимое'));
    await t.pump();
    await t.tap(find.text('Готово'));
    await t.pumpAndSettle();

    expect(find.byType(YandexImportScreen), findsNothing);
    expect(player.likedTracks.map((e) => e.title), ['Группа крови', 'Искала']);
    expect(find.text('Добавлено 2 трека в «Любимое»'), findsOneWidget);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Store.channel,
      null,
    );
  });
}
