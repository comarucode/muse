import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/downloads.dart';
import 'package:muse/imports.dart';
import 'package:muse/player.dart';
import 'package:muse/playlists.dart';
import 'package:muse/screens/import_flow.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/store.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const share = MethodChannel('muse/share');
  late Directory dir;
  bool? lastVideo;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('muse-import');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Store.channel,
      (call) async => dir.path,
    );
    await Downloads.instance.init();
  });

  tearDownAll(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(share, null);
    await dir.delete(recursive: true);
  });

  /// Answers the picker the way the native side does: files already copied
  /// into the staging folder the app asked for.
  void picker(List<Map<String, Object?>> Function(String staging) answer) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(share, (
      call,
    ) async {
      if (call.method != 'importAudio') return null;
      final args = call.arguments as Map;
      lastVideo = args['video'] as bool;
      final staging = args['dir'] as String;
      Directory(staging).createSync(recursive: true);
      return answer(staging);
    });
  }

  var n = 0;
  Map<String, Object?> file(
    String staging,
    String name, {
    Map<String, Object?> tags = const {},
    bool art = false,
    int ms = 185400,
  }) {
    final path = '$staging/${n++}.audio';
    File(path).writeAsBytesSync(List.filled(32, 7));
    final cover = '$staging/$n.jpg';
    if (art) File(cover).writeAsBytesSync([0xff, 0xd8, 0xff]);
    return {
      'name': name,
      'path': path,
      'bytes': 32,
      'ms': ms,
      if (art) 'art': cover,
      ...tags,
    };
  }

  test('drafts are parsed, edited, left out and then kept', () async {
    picker(
      (s) => [
        file(
          s,
          'track01.flac',
          art: true,
          tags: {
            'title': 'Северный ветер',
            'artist': 'Кто-то',
            'album': 'Альбом',
            'mime': 'audio/flac',
          },
        ),
        file(s, 'Artist Name - Song Title.mp3', tags: {'mime': 'audio/mpeg'}),
        file(s, 'just_a_voice_memo.m4a', tags: {'mime': 'audio/mp4'}),
        // The same song twice in one pick comes in once.
        file(
          s,
          'again.mp3',
          tags: {'title': 'Song Title', 'artist': 'Artist Name'},
        ),
        {'name': 'notes.txt', 'error': 'notAudio'},
        {'name': 'huge.wav', 'error': 'big'},
      ],
    );
    final batch = (await Imports.instance.pick())!;
    expect(
      batch.skipped,
      'Пропущено — уже есть: 1, не аудио: 1, больше 1 ГБ: 1',
    );
    expect(batch.drafts, hasLength(3));
    final [tagged, named, memo] = batch.drafts;
    expect(
      (tagged.title, tagged.artist, tagged.album),
      ('Северный ветер', 'Кто-то', 'Альбом'),
    );
    expect(tagged.format, 'FLAC');
    expect(tagged.seconds, 185);
    expect(tagged.cover, isNotNull);
    expect(
      (named.title, named.artist, named.format),
      ('Song Title', 'Artist Name', 'MP3'),
    );
    expect(
      (memo.title, memo.artist, memo.format),
      ('just a voice memo', 'Неизвестный исполнитель', 'M4A'),
    );
    // Nothing is in the library before the user confirms.
    expect(Imports.instance.tracks, isEmpty);

    named.title = 'Новое имя';
    named.artist = '  ';
    memo.keep = false;
    final tracks = await Imports.instance.commit(batch);
    expect(tracks.map((t) => t.title), ['Северный ветер', 'Новое имя']);
    expect(tracks[1].artist, 'Неизвестный исполнитель');
    expect(tracks[0].art, startsWith('file://'));
    expect(File(Uri.parse(tracks[0].art!).toFilePath()).existsSync(), isTrue);
    expect(tracks[0].provider, 'Файл');
    expect(tracks[0].releaseName, 'Альбом');
    expect(Imports.isLocal(tracks[0]), isTrue);
    expect(Downloads.instance.file(tracks[0].id).existsSync(), isTrue);
    expect(tracks[0].id, isNot(tracks[1].id));
    expect(batch.staging.existsSync(), isFalse);
    final json = jsonDecode(
      File('${Downloads.instance.root.path}/${tracks[0].id}/track.json')
          .readAsStringSync(),
    );
    expect(json['track']['title'], 'Северный ветер');

    // The same song picked again is not copied twice; nothing left to show.
    picker(
      (s) => [
        file(
          s,
          'copy.flac',
          tags: {'title': 'Северный ветер', 'artist': 'Кто-то'},
        ),
      ],
    );
    expect(await Imports.instance.pick(), isNull);
    expect(Imports.instance.lastError, 'Пропущено — уже есть: 1');

    // Backing out of the picker says nothing.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      share,
      (call) async => null,
    );
    expect(await Imports.instance.pick(), isNull);
    expect(Imports.instance.lastError, isNull);

    await Imports.instance.rename(tracks[0], 'Южный ветер', '');
    final renamed = Downloads.instance.saved[tracks[0].id]!;
    expect((renamed.title, renamed.artist), ('Южный ветер', 'Кто-то'));

    // Clearing the downloads keeps the user's own files.
    await Downloads.instance.clearAll();
    expect(Imports.instance.tracks, hasLength(2));
    await Downloads.instance.remove(Imports.instance.tracks);
    expect(Imports.instance.tracks, isEmpty);
  });

  /// Lets real file work finish between frames, then settles.
  Future<void> io(WidgetTester t, [Finder? until]) async {
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
  }

  test('sound cut out of a video comes in as a draft', () async {
    picker(
      (s) => [
        {
          ...file(s, 'VID_20261201_181512.mp4', ms: 63500),
          'video': true,
          'mime': 'audio/aac',
        },
        {
          ...file(s, 'concert.mkv', ms: 240000),
          'video': true,
          'converted': true,
          'mime': 'audio/aac',
          'title': 'Live',
          'artist': 'Band',
        },
        {'name': 'timelapse.mp4', 'error': 'silent'},
      ],
    );
    final batch = (await Imports.instance.pick(video: true))!;
    expect(lastVideo, isTrue);
    expect(batch.skipped, 'Пропущено — видео без звука: 1');
    final [clip, live] = batch.drafts;
    expect(clip.fromVideo, isTrue);
    expect(clip.format, 'AAC');
    expect(clip.title, 'VID 20261201 181512');
    expect(clip.seconds, 64);
    expect((live.title, live.artist), ('Live', 'Band'));
    final tracks = await Imports.instance.commit(batch);
    expect(tracks, hasLength(2));
    expect(tracks.first.endpoint, 'local:VID_20261201_181512.mp4');
    expect(Downloads.instance.file(tracks.first.id).existsSync(), isTrue);
    await Downloads.instance.remove(tracks);

    // A video with no sound at all says so.
    picker(
      (s) => [
        {'name': 'mute.mp4', 'error': 'silent'},
      ],
    );
    expect(await Imports.instance.pick(video: true), isNull);
    expect(Imports.instance.lastError, 'Пропущено — видео без звука: 1');
  });

  testWidgets('banner → review → new playlist', (t) async {
    final semantics = t.ensureSemantics();
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.runAsync(() async {
      final font = FontLoader('Onest')
        ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
      await font.load();
    });
    picker(
      (s) => [
        file(s, 'Night Tram - Halo.mp3', tags: {'mime': 'audio/mpeg'}),
        file(
          s,
          'b.ogg',
          ms: 200000,
          tags: {'title': 'Дождь', 'artist': 'Пыль'},
        ),
      ],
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
    expect(find.text('Мои файлы'), findsNothing);
    await t.tap(find.text('Импорт своих треков'));
    await t.pumpAndSettle();
    expect(find.text('Звук из видео'), findsOneWidget);
    await t.tap(find.text('Аудиофайлы'));
    await io(t);

    expect(find.byType(ImportScreen), findsOneWidget);
    expect(find.text('Новые треки'), findsOneWidget);
    expect(find.text('Halo'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Halo'), 'Halo Drift');
    await t.tap(find.bySemanticsLabel('Не добавлять').last);
    await t.pump();
    expect(find.text('Дальше · 1 трек'), findsOneWidget);
    await t.tap(find.text('Дальше · 1 трек'));
    await t.pumpAndSettle();

    expect(find.text('Куда добавить?'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Мои треки'), 'Ночь');
    await t.tap(find.text('Готово'));
    await io(t);

    expect(find.byType(ImportScreen), findsNothing);
    final made = Playlists.instance.all.firstWhere((p) => p.name == 'Ночь');
    expect(made.tracks.map((e) => (e.title, e.artist)), [
      ('Halo Drift', 'Night Tram'),
    ]);
    expect(Imports.instance.tracks, hasLength(1));
    expect(find.text('Добавлено 1 трек в «Ночь»'), findsOneWidget);
    semantics.dispose();
  });
}
