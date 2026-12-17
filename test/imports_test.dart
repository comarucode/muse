import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/downloads.dart';
import 'package:muse/imports.dart';
import 'package:muse/player.dart';
import 'package:muse/screens/library.dart';
import 'package:muse/store.dart';

import 'shp_test.dart' show TestPlayer;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const share = MethodChannel('muse/share');
  late Directory dir;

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
      final staging = call.arguments as String;
      await Directory(staging).create(recursive: true);
      return answer(staging);
    });
  }

  Map<String, Object?> file(
    String staging,
    String name, {
    Map<String, Object?> tags = const {},
    bool art = false,
  }) {
    final path = '$staging/${name.hashCode}.audio';
    File(path).writeAsBytesSync(List.filled(32, 7));
    final cover = '$staging/${name.hashCode}.jpg';
    if (art) File(cover).writeAsBytesSync([0xff, 0xd8, 0xff]);
    return {
      'name': name,
      'path': path,
      'bytes': 32,
      'ms': 185400,
      if (art) 'art': cover,
      ...tags,
    };
  }

  test('imports tagged and untagged files, skips twins and junk', () async {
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
        {'name': 'notes.txt', 'error': 'notAudio'},
        {'name': 'huge.wav', 'error': 'big'},
      ],
    );
    final said = await Imports.instance.pick();
    expect(said, 'Добавлено: 3, не аудио: 1, больше 1 ГБ: 1');
    final tracks = Imports.instance.tracks;
    expect(tracks, hasLength(3));
    final byTitle = {for (final t in tracks) t.title: t};

    final tagged = byTitle['Северный ветер']!;
    expect(tagged.artist, 'Кто-то');
    expect(tagged.releaseName, 'Альбом');
    expect(tagged.format, 'FLAC');
    expect(tagged.provider, 'Файл');
    expect(tagged.seconds, 185);
    expect(tagged.art, startsWith('file://'));
    expect(File(Uri.parse(tagged.art!).toFilePath()).existsSync(), isTrue);
    expect(Imports.isLocal(tagged), isTrue);
    expect(Downloads.instance.file(tagged.id).existsSync(), isTrue);

    final named = byTitle['Song Title']!;
    expect(named.artist, 'Artist Name');
    expect(named.format, 'MP3');

    final memo = byTitle['just a voice memo']!;
    expect(memo.artist, 'Неизвестный исполнитель');
    expect(memo.format, 'M4A');

    // The staging folder is cleaned up, the metadata survives a restart.
    expect(
      Directory('${Downloads.instance.root.path}/.import').existsSync(),
      isFalse,
    );
    final json = jsonDecode(
      File('${Downloads.instance.root.path}/${tagged.id}/track.json')
          .readAsStringSync(),
    );
    expect(json['track']['title'], 'Северный ветер');

    // The same song picked again is not copied twice.
    picker(
      (s) => [
        file(
          s,
          'copy.flac',
          tags: {'title': 'Северный ветер', 'artist': 'Кто-то'},
        ),
      ],
    );
    expect(await Imports.instance.pick(), 'уже были: 1');
    expect(Imports.instance.tracks, hasLength(3));

    // Backing out of the picker says nothing.
    picker((s) => throw PlatformException(code: 'x'));
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      share,
      (call) async => null,
    );
    expect(await Imports.instance.pick(), isNull);

    await Imports.instance.rename(tagged, 'Южный ветер', '');
    final renamed = Downloads.instance.saved[tagged.id]!;
    expect(renamed.title, 'Южный ветер');
    expect(renamed.artist, 'Кто-то');

    // Clearing the downloads keeps the user's own files.
    await Downloads.instance.clearAll();
    expect(Imports.instance.tracks, hasLength(3));

    await Downloads.instance.remove([renamed]);
    expect(Imports.instance.tracks, hasLength(2));
  });

  testWidgets('the library has a tab for the user\'s own files', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.runAsync(() async {
      final font = FontLoader('Onest')
        ..addFont(rootBundle.load('assets/fonts/Onest.ttf'));
      await font.load();
    });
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
    // The tabs scroll sideways on a narrow phone.
    await t.drag(find.text('История'), const Offset(-300, 0));
    await t.pumpAndSettle();
    await t.tap(find.text('Мои файлы'));
    await t.pumpAndSettle();
    expect(find.text('Добавить файлы'), findsOneWidget);
    expect(find.byTooltip('Вперемешку'), findsOneWidget);
    expect(find.textContaining('2 трека'), findsOneWidget);
    // Downloads stay apart from imports.
    await t.tap(find.text('Скачанное'));
    await t.pumpAndSettle();
    expect(find.text('Скачанные треки появятся здесь'), findsOneWidget);
  });
}
