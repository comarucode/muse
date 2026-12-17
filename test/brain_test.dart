import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/brain.dart';
import 'package:muse/data.dart';
import 'package:muse/streaming.dart';
import 'package:muse/taste.dart';

/// A small world of music: two scenes, eight artists each, six songs each.
/// Neighbours are found inside a scene, with a little noise from the other
/// one and a lyric-video copy now and then, like the real services.
class World extends Brain {
  World() {
    for (final scene in ['Rock', 'Rap']) {
      for (var a = 1; a <= 8; a++) {
        final name = '$scene $a';
        songs[name] = [
          for (var s = 1; s <= 6; s++)
            Streaming.make(
              '$name/$s',
              '$name song $s',
              name,
              '',
              200,
              null,
              'yt:$name/$s',
              null,
              false,
              null,
              null,
              null,
              {name: 'yt:$name'},
            ),
        ];
      }
    }
  }

  final songs = <String, List<Track>>{};
  final asked = <String>[];

  @override
  BrainKind get kind => BrainKind.youtube;

  int _n(String artist) => int.parse(artist.split(' ').last);
  String _scene(String artist) => artist.split(' ').first;

  /// Artists of the same scene, nearest numbers first.
  List<String> _near(String artist) {
    final scene = _scene(artist), n = _n(artist);
    return [for (var a = 1; a <= 8; a++) '$scene $a']
      ..remove(artist)
      ..sort((a, b) => (_n(a) - n).abs().compareTo((_n(b) - n).abs()));
  }

  @override
  Future<Track?> find(Track t) async => t;

  @override
  Future<List<Track>> search(String query) async => const [];

  @override
  Future<List<Track>> similar(Track own) async {
    asked.add('similar ${own.title}');
    final artist = own.artist;
    final song = int.parse(own.title.split(' ').last);
    final other = _scene(artist) == 'Rock' ? 'Rap' : 'Rock';
    return [
      for (final a in _near(artist).take(4)) songs[a]![song % 6],
      songs['$other ${_n(artist)}']![0],
      Streaming.make(
        'lyr$artist',
        '${songs[_near(artist).first]![1].title} (текст песни)',
        _near(artist).first,
        '',
        200,
        null,
        'yt:lyr$artist',
      ),
      for (final a in _near(artist).take(4)) songs[a]![(song + 1) % 6],
    ];
  }

  @override
  Future<Artist?> artistNamed(String name) async =>
      songs.containsKey(name) ? (id: name, name: name) : null;

  @override
  Future<List<Artist>> similarArtists(Artist a) async {
    asked.add('artists ${a.name}');
    return [for (final n in _near(a.id).take(5)) (id: n, name: n)];
  }

  @override
  Future<List<Track>> topTracks(Artist a) async {
    asked.add('top ${a.name}');
    return songs[a.id]!;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final world = World();
  Track song(String artist, int n) => world.songs[artist]![n - 1];

  // Loves Rock 1 and Rock 2, played Rock 3 through, keeps skipping Rap 1.
  final liked = [song('Rock 1', 1), song('Rock 1', 2), song('Rock 2', 1)];
  final history = <Heard>[
    (track: song('Rock 3', 1), plays: 4, skips: 0),
    (track: song('Rock 3', 2), plays: 2, skips: 0),
    (track: song('Rap 1', 1), plays: 0, skips: 3),
    (track: song('Rap 1', 2), plays: 0, skips: 2),
    (track: song('Rock 8', 1), plays: 0, skips: 1),
  ];

  test('the profile weighs likes, plays and skips', () {
    final p = profileOf(liked, history);
    expect(p.songs.first.track.artist, 'Rock 1');
    expect(p.artists.first.name, 'Rock 1');
    // Four plays through of two songs say as much as a heart.
    expect(p.artists.map((a) => a.name).take(3).toSet(), {
      'Rock 1',
      'Rock 2',
      'Rock 3',
    });
    expect(p.avoid, contains(artistKey(song('Rap 1', 1))));
    // One skip is not a verdict on the artist.
    expect(p.avoid, isNot(contains(artistKey(song('Rock 8', 1)))));
    expect(p.known, contains(songKey(song('Rock 8', 1))));
    expect(p.versions, isFalse);
  });

  test('the recipe brings new artists, deep cuts and neighbours', () async {
    final picks = await recommend(
      world,
      profileOf(liked, history),
      random: Random(7),
    );
    final p = profileOf(liked, history);
    // Seven open artists of the scene, two songs each at most.
    expect(picks.length, greaterThanOrEqualTo(12));
    for (final pick in picks) {
      expect(p.known, isNot(contains(songKey(pick.track))));
      expect(pick.track.artist, isNot('Rap 1'));
      expect(isVersion(pick.track), isFalse, reason: pick.track.title);
    }
    final per = <String, int>{};
    for (final pick in picks) {
      per.update(pick.track.artist, (v) => v + 1, ifAbsent: () => 1);
    }
    expect(per.values.every((n) => n <= 2), isTrue, reason: '$per');
    // No artist twice within three songs.
    for (var i = 2; i < picks.length; i++) {
      final a = picks[i].track.artist;
      expect([
        picks[i - 1].track.artist,
        picks[i - 2].track.artist,
      ], isNot(contains(a)));
    }
    final lanes = {
      for (final l in Lane.values) l: picks.where((x) => x.lane == l).toList(),
    };
    expect(lanes[Lane.close], isNotEmpty);
    expect(lanes[Lane.deep], isNotEmpty);
    expect(lanes[Lane.fresh], isNotEmpty);
    // Fresh means artists the listener never played.
    for (final f in lanes[Lane.fresh]!) {
      expect(p.knownArtists, isNot(contains(artistKey(f.track))));
      expect(f.via, isNotNull);
    }
    // Deep cuts are unheard songs of the loved artists.
    for (final d in lanes[Lane.deep]!) {
      expect(['Rock 1', 'Rock 2', 'Rock 3'], contains(d.track.artist));
    }
    // Rock 4 is next to all three favourites and leads the new artists;
    // the other scene stays out of the top.
    expect(lanes[Lane.fresh]!.first.track.artist, 'Rock 4');
    expect(
      picks.take(10).where((x) => x.track.artist.startsWith('Rap')),
      isEmpty,
    );
    // The first ten already mix the lanes.
    expect(picks.take(10).map((x) => x.lane).toSet(), Lane.values.toSet());
  });

  test('nothing to go on, nothing asked', () async {
    world.asked.clear();
    expect(await recommend(world, profileOf(const [], const [])), isEmpty);
    expect(world.asked, isEmpty);
  });

  test('a failing service still gives what it could', () async {
    final picks = await recommend(_Broken(world), profileOf(liked, history));
    expect(picks, isNotEmpty);
    expect(picks.every((p) => p.lane == Lane.close), isTrue);
  });

  test('the wave bends to skips and hearts', () {
    final taste = Taste.instance;
    taste.picks = [
      Pick(song('Rock 4', 1), liked[0], lane: Lane.fresh, via: 'Rock 1'),
      Pick(song('Rock 5', 1), liked[2], lane: Lane.close),
      Pick(song('Rock 4', 2), liked[0], lane: Lane.fresh, via: 'Rock 1'),
      Pick(song('Rock 6', 1), liked[2], lane: Lane.close),
      Pick(song('Rock 7', 1), liked[1], lane: Lane.deep),
    ];
    final upcoming = [for (final p in taste.picks) p.track];
    expect(taste.adapt(upcoming), upcoming);
    taste.skipped(song('Rock 4', 3));
    final once = taste.adapt(upcoming);
    expect(once.last.artist, 'Rock 4');
    taste.skipped(song('Rock 4', 4));
    expect(
      taste.adapt(upcoming).map((t) => t.artist),
      isNot(contains('Rock 4')),
    );
    taste.loved(song('Rock 6', 2));
    expect(taste.adapt(upcoming).first.artist, 'Rock 6');
    taste.clear();
  });

  test('the wave weaves favourites in and goes on from the picks', () {
    final taste = Taste.instance;
    taste.picks = [
      for (var a = 4; a <= 8; a++)
        for (var s = 1; s <= 2; s++) Pick(song('Rock $a', s), liked[0]),
    ];
    final wave = taste.wave(liked, const [], Random(3));
    expect(wave.length, 13);
    expect(liked, contains(wave[4]));
    expect(liked, contains(wave[9]));
    final more = taste.more(wave, liked, count: 4);
    expect(more, isEmpty);
    final short = taste.more(wave.take(5).toList(), liked, count: 4);
    expect(short, hasLength(4));
    expect(short.every((t) => !wave.take(5).contains(t)), isTrue);
  });

  group('Yandex', () {
    Map<String, Object?> ya(
      String id,
      String title,
      String artist,
      int artistId,
    ) => {
      'id': id,
      'title': title,
      'durationMs': 200000,
      'artists': [
        {'id': artistId, 'name': artist},
      ],
    };
    final asked = <String>[];
    setUp(() {
      asked.clear();
      YandexBrain.send = (url) async {
        asked.add(url.replaceFirst('https://api.music.yandex.net', ''));
        final path = Uri.parse(url).path;
        final Object? result = switch (path) {
          '/search' when url.contains('type=track') => {
            'tracks': {
              'results': [
                ya('7', 'Звезда по имени Солнце (Remix)', 'Кино', 3),
                ya('8', 'Звезда по имени Солнце', 'Кино', 3),
              ],
            },
          },
          '/search' => {
            'artists': {
              'results': [
                {'id': 3, 'name': 'КИНО'},
              ],
            },
          },
          '/rotor/station/track:8/tracks' when !url.contains('queue=') => {
            'sequence': [
              {'track': ya('9', 'Пачка сигарет', 'Кино', 3)},
              {
                'track': {
                  ...ya('40', 'Выпуск 12', 'Подкаст', 40),
                  'type': 'podcast-episode',
                },
              },
              {'track': ya('11', 'Город', 'Аквариум', 5)},
            ],
          },
          '/rotor/station/track:8/tracks' => {
            'sequence': [
              {'track': ya('11', 'Город', 'Аквариум', 5)},
              {'track': ya('12', 'Скованные одной цепью', 'Наутилус', 6)},
              {'track': ya('13', 'Поезд в огне', 'Аквариум', 5)},
            ],
          },
          '/tracks/8/similar' => {
            'similarTracks': [ya('14', 'Хочу перемен', 'Кино', 3)],
          },
          '/artists/3/brief-info' => {
            'similarArtists': [
              {'id': 5, 'name': 'Аквариум'},
              {'id': 6, 'name': 'Наутилус Помпилиус'},
            ],
            'popularTracks': [ya('8', 'Звезда по имени Солнце', 'Кино', 3)],
          },
          _ => null,
        };
        return jsonEncode({'result': result});
      };
    });
    tearDown(
      () => YandexBrain.send = (url) async => throw UnimplementedError(),
    );

    test('asks the radio from a song, then the artist pages', () async {
      final brain = YandexBrain();
      final seed = Streaming.make(
        'x',
        'Звезда по имени Солнце',
        'Кино',
        '',
        201,
        null,
        'yt:x',
      );
      final own = await brain.find(seed);
      expect(own!.endpoint, 'ya:8');
      expect(brain.artistOf(own), (id: '3', name: 'Кино'));
      // Yandex's radio from the song, two batches, no podcasts, no repeats.
      final near = await brain.similar(own);
      expect(near.map((t) => t.title), [
        'Пачка сигарет',
        'Город',
        'Скованные одной цепью',
        'Поезд в огне',
      ]);
      expect(near[1].endpoint, 'ya:11');
      expect(asked.where((p) => p.contains('queue=11')), hasLength(1));
      expect(asked.where((p) => p.contains('/similar')), isEmpty);
      expect(await brain.artistNamed('Кино'), (id: '3', name: 'КИНО'));
      final ref = (id: '3', name: 'Кино');
      expect((await brain.similarArtists(ref)).map((a) => a.name), [
        'Аквариум',
        'Наутилус Помпилиус',
      ]);
      expect((await brain.topTracks(ref)).single.endpoint, 'ya:8');
      // One artist page serves both questions.
      expect(asked.where((p) => p.contains('brief-info')), hasLength(1));
    });
  });
}

/// Knows neighbours of songs but nothing about artists.
class _Broken extends Brain {
  _Broken(this.world);
  final World world;
  @override
  BrainKind get kind => BrainKind.youtube;
  @override
  Future<Track?> find(Track t) => world.find(t);
  @override
  Future<List<Track>> search(String query) async => throw Exception('down');
  @override
  Future<List<Track>> similar(Track own) => world.similar(own);
  @override
  Future<Artist?> artistNamed(String name) async => throw Exception('down');
  @override
  Future<List<Artist>> similarArtists(Artist a) async =>
      throw Exception('down');
  @override
  Future<List<Track>> topTracks(Artist a) async => throw Exception('down');
  @override
  Artist? artistOf(Track own) => null;
}
