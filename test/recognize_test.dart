import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/cover.dart' show CoverStyle;
import 'package:muse/data.dart';
import 'package:muse/listening.dart';
import 'package:muse/player.dart';
import 'package:muse/recognize.dart';
import 'package:muse/screens/recognize_sheet.dart';
import 'package:muse/streaming.dart';

import 'shp_test.dart' show TestPlayer;

/// Square waves and noise in plain integers, so Python and Dart make the
/// very same samples.
List<int> synth([int n = 16000 * 4]) {
  int floorDiv(int a, int b) => (a / b).floor();
  final out = <int>[];
  var x = 12345;
  const periods = [37, 23, 61, 15, 89, 29, 47, 19];
  for (var i = 0; i < n; i++) {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    final noise = (x >> 16) % 801 - 400;
    final k = (i ~/ 4000) % periods.length;
    final p = periods[k];
    final sq = (i % p) * 2 < p ? 9000 : -9000;
    final p2 = periods[(k + 3) % periods.length];
    final sq2 = (i % p2) * 2 < p2 ? 4000 : -4000;
    final env = i % 4000;
    final amp = env < 400 ? env : floorDiv(4000 - env < 0 ? 0 : 4000 - env, 3);
    final v =
        floorDiv(sq * (amp < 1000 ? amp : 1000), 1000) +
        sq2 * ((i ~/ 2000) % 2) +
        noise;
    out.add(v.clamp(-32768, 32767));
  }
  return out;
}

/// The print the reference implementation (numpy) makes of [synth].
const reference =
    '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';

const answer = {
  'matches': [
    {'id': '403303284', 'offset': 66.4585625},
  ],
  'track': {
    'key': '45360071',
    'title': 'Группа крови',
    'subtitle': 'Kino',
    'images': {
      'coverart': 'https://is1-ssl.mzstatic.com/image/thumb/Music125/v4/a2/cover.jpg/400x400cc.jpg',
    },
    'sections': [
      {
        'type': 'SONG',
        'metadata': [
          {'title': 'Album', 'text': 'Группа крови'},
          {'title': 'Label', 'text': 'Наследники'},
          {'title': 'Released', 'text': '1988'},
        ],
      },
    ],
    'url': 'https://www.shazam.com/track/45360071/gruppa-krovi',
    'genres': {'primary': 'Rock'},
    'isrc': 'RUB421401310',
  },
};

Track song(int id, String title, String artist, {bool locked = false}) => Track(
  id,
  title,
  artist,
  'Музыка',
  240,
  CoverStyle.values.first,
  endpoint: 'yt:$id',
  locked: locked,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the sound print matches the reference byte for byte', () {
    final p = SoundPrint();
    final pcm = synth();
    // Pieces of odd sizes, as the microphone gives them.
    for (var i = 0; i < pcm.length; i += 1531) {
      p.feed(pcm.sublist(i, (i + 1531).clamp(0, pcm.length)));
    }
    expect(p.samples, 64000);
    expect(p.found, greaterThan(50));
    final bytes = p.encode();
    expect(base64.encode(bytes), reference);
    final head = ByteData.sublistView(bytes);
    expect(head.getUint32(0, Endian.little), 0xcafe2580);
    expect(head.getUint32(12, Endian.little), 0x94119c00);
    expect(head.getUint32(8, Endian.little), bytes.length - 48);
    expect(
      head.getUint32(4, Endian.little),
      SoundPrint.crc32(bytes.sublist(8)),
    );
    expect(SoundPrint.crc32(utf8.encode('123456789')), 0xcbf43926);
  });

  test('Shazam answers are read, empty ones are nothing', () {
    final h = Heard.fromAnswer(answer)!;
    expect(h.title, 'Группа крови');
    expect(h.artist, 'Kino');
    expect(h.details, 'Группа крови · 1988 · Rock');
    expect(h.offset, closeTo(66.46, .01));
    expect(h.bigCover, endsWith('/800x800cc.jpg'));
    expect(Heard.fromAnswer({'matches': [], 'retryms': 4000}), isNull);
    final back = Heard.fromJson(jsonDecode(jsonEncode(h.toJson())))!;
    expect(back.key, '45360071');
    expect(back.year, '1988');
  });

  test('the request carries the print and no real location', () async {
    late Uri url;
    late Map body;
    Recognizer.post = (u, b) async {
      url = u;
      body = b;
      return answer;
    };
    addTearDown(() => Recognizer.post = (u, b) async => const {});
    final p = SoundPrint()..feed(synth());
    final h = await Recognizer.lookup(p);
    expect(h!.title, 'Группа крови');
    expect(url.host, 'amp.shazam.com');
    expect(url.path, startsWith('/discovery/v5/en/US/android/-/tag/'));
    final sig = body['signature'] as Map;
    expect(sig['samplems'], 4000);
    expect(sig['uri'], 'data:audio/vnd.shazam.sig;base64,$reference');
    expect(body['geolocation'], {
      'altitude': 300,
      'latitude': 45,
      'longitude': 2,
    });
  });

  test('a copy in Muse is picked by name, never a remix or another artist', () {
    final h = Heard.fromAnswer(answer)!;
    expect(
      Recognizer.pick(h, [
        song(1, 'Группа крови (Remix 2020)', 'Kino'),
        song(2, 'Группа крови', 'Кино кавер-бэнд', locked: true),
        song(3, 'Группа крови', 'Ария'),
        song(4, 'Группа крови', 'КИНО'),
        song(5, 'Kino - Группа крови', 'Victor Tsoi'),
      ])?.id,
      4,
    );
    expect(Recognizer.pick(h, [song(1, 'Кукушка', 'Kino')]), isNull);
  });

  group('listening', () {
    const channel = MethodChannel('muse/listen.test');
    late List<String> calls;
    late String allow;

    setUp(() {
      calls = [];
      allow = 'yes';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (c) async {
            calls.add(c.method);
            return switch (c.method) {
              'ask' => allow,
              'start' => 'ok',
              _ => null,
            };
          });
    });

    void hear(Listening l, int seconds) {
      final pcm = synth(16000 * seconds);
      for (var i = 0; i < pcm.length; i += 1600) {
        l.take(pcm.sublist(i, i + 1600), .4);
      }
    }

    test('found at the first mark, the microphone stops', () async {
      var asked = 0;
      final l = Listening(
        channel: channel,
        lookup: (p) async {
          asked++;
          return Heard.fromAnswer(answer);
        },
      );
      await l.start();
      expect(l.state, Hearing.listening);
      hear(l, 4);
      await pumpEventQueue();
      expect(asked, 1);
      expect(l.state, Hearing.found);
      expect(l.heard!.title, 'Группа крови');
      expect(calls, containsAllInOrder(['ask', 'start', 'stop']));
      expect(l.songNow.inSeconds, greaterThanOrEqualTo(66));
      expect(Recognizer.instance.history.first.key, '45360071');
      l.dispose();
    });

    test('nothing after four questions and fifteen seconds', () async {
      var asked = 0;
      final l = Listening(
        channel: channel,
        lookup: (p) async {
          asked++;
          return null;
        },
      );
      await l.start();
      for (var s = 0; s < 16; s++) {
        hear(l, 1);
        await pumpEventQueue();
      }
      expect(asked, 4);
      expect(l.state, Hearing.nothing);
      l.dispose();
    });

    test('no answer at all is told apart from an unknown song', () async {
      final l = Listening(
        channel: channel,
        lookup: (p) async => throw const SocketExceptionLike(),
      );
      await l.start();
      for (var s = 0; s < 16; s++) {
        hear(l, 1);
        await pumpEventQueue();
      }
      expect(l.state, Hearing.offline);
      l.dispose();
    });

    test('silence is not sent anywhere', () async {
      var asked = 0;
      final l = Listening(
        channel: channel,
        lookup: (p) async {
          asked++;
          return null;
        },
      );
      await l.start();
      for (var s = 0; s < 16; s++) {
        l.take(List.filled(16000, 0), 0);
        await pumpEventQueue();
      }
      expect(asked, 0);
      expect(l.state, Hearing.nothing);
      l.dispose();
    });

    test(
      'a refused microphone, and one Android no longer asks about',
      () async {
        allow = 'no';
        final l = Listening(channel: channel, lookup: (p) async => null);
        await l.start();
        expect(l.state, Hearing.denied);
        allow = 'never';
        await l.start();
        expect(l.state, Hearing.never);
        expect(calls, isNot(contains('start')));
        l.dispose();
      },
    );

    testWidgets('the sheet listens, shows the song and hushes Muse', (t) async {
      await t.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => t.binding.setSurfaceSize(null));
      // Covers from earlier tests would go to the network.
      Recognizer.instance.history = [];
      final player = TestPlayer();
      final l = Listening(
        channel: channel,
        lookup: (p) async => const Heard(
          key: '45360071',
          title: 'Группа крови',
          artist: 'Kino',
          album: 'Группа крови',
          year: '1988',
          genre: 'Rock',
        ),
      );
      await t.pumpWidget(
        PlayerScope(
          player: player,
          child: const MaterialApp(home: Scaffold(body: SizedBox())),
        ),
      );
      if (!player.playing) player.toggle();
      final wasPlaying = player.playing;
      showRecognize(t.element(find.byType(Scaffold)), listening: l);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Что играет'), findsOneWidget);
      expect(find.text('Слушаю'), findsOneWidget);
      expect(find.byType(HearingOrb), findsOneWidget);
      if (wasPlaying) expect(player.playing, isFalse);
      await t.runAsync(() async {
        final pcm = synth(16000 * 4);
        for (var i = 0; i < pcm.length; i += 1600) {
          l.take(pcm.sublist(i, i + 1600), .5);
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Группа крови · 1988 · Rock'), findsOneWidget);
      expect(find.text('Kino'), findsOneWidget);
      expect(find.text('Ещё раз'), findsOneWidget);
      await t.tap(find.byTooltip('Закрыть'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Что играет'), findsNothing);
      if (wasPlaying) expect(player.playing, isTrue);
      await t.pumpWidget(const SizedBox());
    });
  });

  test('stand-in sources still name things the same way', () {
    expect(Streaming.youtubeEnabled, isA<bool>());
  });
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
