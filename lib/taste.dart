import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'brain.dart';
import 'data.dart';
import 'store.dart';

/// Where a pick came from.
enum Lane {
  /// Next to songs the listener loves.
  close,

  /// An artist the listener has not heard yet, that their artists' fans play.
  fresh,

  /// A song not heard yet by an artist the listener loves.
  deep,
}

class Pick {
  const Pick(this.track, this.because, {this.lane = Lane.close, this.via});
  final Track track;

  /// The favourite or recently played song this one was found through.
  final Track because;
  final Lane lane;

  /// For a new artist: the loved artist that led to it.
  final String? via;

  /// Why it is here, in a few words.
  String get note => switch (lane) {
    Lane.close => 'Похоже на «${because.title}»',
    Lane.fresh => 'Новое · рядом с ${via ?? artistName(because)}',
    Lane.deep => 'Ещё у ${artistName(because)}',
  };

  Map<String, Object?> toJson() => {
    'track': track.toJson(),
    'because': because.toJson(),
    'lane': lane.name,
    'via': ?via,
  };

  static Pick fromJson(Map m) => Pick(
    Track.fromJson(m['track'] as Map),
    Track.fromJson(m['because'] as Map),
    lane:
        Lane.values.where((l) => l.name == m['lane']).firstOrNull ?? Lane.close,
    via: m['via'] as String?,
  );
}

/// A song and how much it says about the listener.
typedef Seed = ({Track track, double weight});

/// A song in the history: how often it was played through, and how often
/// it was skipped in the first half minute.
typedef Heard = ({Track track, int plays, int skips});

String _first(String artist) => artist
    .split(
      RegExp(
        r',| и | & | x | × | feat\.? | ft\.? | vs\.? | featuring ',
        caseSensitive: false,
      ),
    )
    .first
    .trim();

/// Cyrillic letters that look Latin are read as Latin, so that «РНАRАОН»
/// and «PHARAOH» are one artist.
const _lookalike = {
  'а': 'a',
  'в': 'b',
  'е': 'e',
  'ё': 'e',
  'к': 'k',
  'м': 'm',
  'н': 'h',
  'о': 'o',
  'р': 'p',
  'с': 'c',
  'т': 't',
  'у': 'y',
  'х': 'x',
  'і': 'i',
};

String _plain(String s) => s
    .toLowerCase()
    .split(RegExp(r'[(\[]'))
    .first
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '')
    .split('')
    .map((c) => _lookalike[c] ?? c)
    .join();

String _artistName(String name) => _plain(_first(name));

/// Names known to be artists: credits of the services, their lists of
/// similar artists. They tell which half of «A - B» is the artist.
final _names = <String>{};
final _credits = <int, ({String artist, String title})>{};

/// Remembers [name] as an artist's.
void learnArtist(String name) {
  final k = _artistName(name);
  if (k.length < 2 || _names.length > 20000 || !_names.add(k)) return;
  _credits.clear();
}

/// Packaging around a title: «(Official Video)», «[4K]», «Lyrics»,
/// «текст песни». The audio is the same song.
final _wrapping = RegExp(
  r'\s*[(\[【][^)\]】]*(official|video|audio|lyric|visuali[sz]er|\bhd\b|4k|'
  r'\bhq\b|клип|текст|премьер|letra|\bsub|\bmv\b|full)[^)\]】]*[)\]】]\s*',
  caseSensitive: false,
);
final _tail = RegExp(
  r'[\s\-–—|:]*(official (music )?(video|audio)|lyrics?( video)?|'
  r'текст песни|клип|hd|4k)[\s\-–—]*$',
  caseSensitive: false,
);
final _dash = RegExp(r'\s+[-–—]+\s*|\s*[-–—]+\s+|\s*●\s*');
final _quoted = RegExp(r'^(.+?)\s+["«“](.+)["»”]$');

/// Who sings and what, as far as the upload says: on SoundCloud and in
/// YouTube videos the uploader is often not the artist, who is then named
/// in the title, «Artist - Song» or «Song - Artist».
({String artist, String title}) credit(Track t) => _credits[t.id] ??= () {
  var title = t.title.split(RegExp(r'\s*\|')).first;
  title = title.replaceAll(_wrapping, ' ').trim();
  for (var i = 0; i < 3 && _tail.hasMatch(title); i++) {
    title = title.replaceFirst(_tail, '').trim();
  }
  final quoted = _quoted.firstMatch(title);
  if (quoted != null) return (artist: quoted[1]!.trim(), title: quoted[2]!);
  final parts = title
      .split(_dash)
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.length < 2) return (artist: t.artist, title: title);
  final left = parts.first, right = parts.sublist(1).join(' - ');
  final up = _artistName(t.artist);
  bool uploader(String side) {
    final k = _artistName(side);
    return k.isNotEmpty &&
        (k == up ||
            (k.length >= 4 && up.contains(k)) ||
            (up.length >= 4 && k.contains(up)));
  }

  bool known(String side) => _names.contains(_artistName(side));
  final artistLeft =
      uploader(left) || (!uploader(right) && (known(left) || !known(right)));
  return artistLeft
      ? (artist: left, title: right)
      : (artist: right, title: left);
}();

/// The main artist, the same however a service spells the credits.
String artistKey(Track t) => _artistName(credit(t).artist);

/// The artist as people would write it.
String artistName(Track t) => _first(credit(t).artist);

/// The same song on two services counts as one.
String songKey(Track t) => '${_plain(credit(t).title)}|${artistKey(t)}';

/// A changed copy of a song: remixes, covers, slowed and sped-up uploads,
/// live and demo takes. Fine when the listener plays such things.
final _version = RegExp(
  r'(?<![\p{L}\p{N}])(remix|rmx|cover|sped|speed up|slowed|nightcore|karaoke|'
  r'instrumental|inst|8d|reverb|mashup|remake|re-edit|bootleg|pitched|'
  r'bass boosted|demo|soundcheck|rehearsal|early version|unreleased|'
  r'live (at|in|from|recording|version|session)|\d(\.\d+)?x speed|'
  r'ремикс|кавер|караоке|минус|концерт|живое исполнение)(?![\p{L}\p{N}])|'
  r'[(\[][^)\]]*(?<![\p{L}])(live|acoustic|unplugged|loop|flip|vip|rework|'
  r'refix|(?<!radio )edit)(?![\p{L}])[^)\]]*[)\]]',
  unicode: true,
  caseSensitive: false,
);

bool isVersion(Track t) => _version.hasMatch(t.title);

/// Everything Muse knows about the listener's taste, worked out on the phone.
class TasteProfile {
  TasteProfile._(
    this.songs,
    this.artists,
    this.known,
    this.knownArtists,
    this.avoid,
    this.versions,
  );

  /// Songs the listener likes, strongest first.
  final List<Seed> songs;

  /// Artists the listener likes, strongest first, with their best song.
  final List<({String key, String name, double weight, Track sample})> artists;

  /// Songs already liked or heard: never offered as new.
  final Set<String> known;

  /// Artists already heard, liked or not.
  final Set<String> knownArtists;

  /// Artists skipped far more than played.
  final Set<String> avoid;

  /// Whether remixes and other versions are part of the taste.
  final bool versions;

  bool get isEmpty => songs.isEmpty;
}

/// A plain title means the credits are the artists.
void _learnFrom(Track t) {
  if (_dash.hasMatch(t.title)) return;
  for (final name in t.artist.split(RegExp(r',\s*'))) {
    learnArtist(name);
  }
}

/// Likes count most and fade slowly with age; songs played through count
/// more each time; songs skipped right away count against the song and its
/// artist.
TasteProfile profileOf(List<Track> liked, List<Heard> history) {
  for (final t in [...liked, for (final h in history) h.track]) {
    _learnFrom(t);
  }
  final weight = <String, double>{};
  final sample = <String, Track>{};
  final likedKeys = <String>{};
  final known = <String>{};
  for (final (i, t) in liked.indexed) {
    if (!t.live) continue;
    final k = songKey(t);
    likedKeys.add(k);
    known.add(k);
    sample[k] ??= t;
    weight[k] = (weight[k] ?? 0) + max(0.8, 3 * pow(0.96, i));
  }
  for (final (j, h) in history.indexed) {
    if (!h.track.live) continue;
    final k = songKey(h.track);
    known.add(k);
    sample[k] ??= h.track;
    var w = 0.0;
    if (h.plays > 0) {
      w += (1 + 0.3 * min(h.plays, 6)) * max(0.25, pow(0.97, j));
    }
    w -= h.skips * (likedKeys.contains(k) ? 0.3 : 0.9);
    weight[k] = (weight[k] ?? 0) + w;
  }
  final artistWeight = <String, double>{};
  final artistSample = <String, Track>{};
  final knownArtists = <String>{};
  for (final MapEntry(key: k, value: w) in weight.entries) {
    final t = sample[k]!;
    final a = artistKey(t);
    if (a.isEmpty) continue;
    knownArtists.add(a);
    artistWeight[a] = (artistWeight[a] ?? 0) + w;
    final best = artistSample[a];
    if (w > 0 && (best == null || w > weight[songKey(best)]!)) {
      artistSample[a] = t;
    }
  }
  final songs = [
    for (final MapEntry(key: k, value: w) in weight.entries)
      if (w > 0) (track: sample[k]!, weight: w),
  ]..sort((a, b) => b.weight.compareTo(a.weight));
  final artists = [
    for (final MapEntry(key: a, value: w) in artistWeight.entries)
      if (w > 0 && artistSample[a] != null)
        (
          key: a,
          name: artistName(artistSample[a]!),
          // Many songs by one artist say more than one, but not linearly.
          weight: sqrt(w) * 1.5,
          sample: artistSample[a]!,
        ),
  ]..sort((a, b) => b.weight.compareTo(a.weight));
  final changed = songs.where((s) => isVersion(s.track)).length;
  final versions = changed >= 2 && changed >= songs.length * 0.25;
  return TasteProfile._(songs, artists, known, knownArtists, {
    for (final MapEntry(key: a, value: w) in artistWeight.entries)
      if (w <= -1.5) a,
  }, versions);
}

/// Picks [count] items: the strongest half as they are, the rest drawn at
/// random by weight, so older favourites get their turn. One artist gives
/// at most two.
List<T> spread<T>(
  List<T> ranked,
  double Function(T) weight,
  String Function(T) artist,
  Random r, {
  required int count,
}) {
  final out = <T>[];
  final per = <String, int>{};
  bool room(T x) => (per[artist(x)] ?? 0) < 2;
  void take(T x) {
    out.add(x);
    per[artist(x)] = (per[artist(x)] ?? 0) + 1;
  }

  for (final x in ranked) {
    if (out.length >= (count + 1) ~/ 2) break;
    if (room(x)) take(x);
  }
  final rest = [
    for (final x in ranked)
      if (!out.contains(x)) x,
  ];
  while (out.length < count && rest.isNotEmpty) {
    final w = [for (final x in rest) pow(max(weight(x), 0.01), 0.6).toDouble()];
    var at = r.nextDouble() * w.fold(0.0, (a, b) => a + b);
    var i = 0;
    while (i < w.length - 1 && at > w[i]) {
      at -= w[i];
      i++;
    }
    final x = rest.removeAt(i);
    if (room(x)) take(x);
  }
  return out;
}

/// Runs at most [width] requests at a time.
class _Gate {
  _Gate(this.width);
  int width;
  final _waiting = <Completer<void>>[];

  Future<T?> run<T>(Future<T> Function() job) async {
    if (width == 0) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      width--;
    }
    try {
      return await job().timeout(const Duration(seconds: 12));
    } catch (e) {
      debugPrint('muse wave: $e');
      return null;
    } finally {
      if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete();
      } else {
        width++;
      }
    }
  }
}

class _Candidate {
  _Candidate(this.track, this.because, this.lane, [this.via]);
  final Track track;
  Track because;
  final Lane lane;
  String? via;
  double score = 0, best = 0;
  int hits = 0;

  void add(double gain, Track from) {
    score += gain;
    hits++;
    if (gain > best) {
      best = gain;
      because = from;
    }
  }
}

/// What a service has found out before, so a rebuild asks less.
final _found = <String, Track?>{};
final _artists = <String, Artist?>{};

/// Muse Wave's recipe. The listener's taste is worked out on the phone; the
/// [brain] is only asked what sounds like what.
///
/// Three lanes fill the list:
/// - close: the service's neighbours of a dozen of the listener's songs,
///   blended so that what several of them lead to ranks first;
/// - fresh: artists the listener has never played, that the fans of their
///   favourite artists play; the more favourites point at one, the higher
///   it goes. Their best-known songs come in;
/// - deep: unheard songs by the artists the listener loves most.
///
/// They are woven together, about half, a third and a fifth, with no
/// artist more than twice and never two of one artist close together.
/// Songs the listener knows, skipped artists and remixes (unless the
/// listener plays them) are left out.
Future<List<Pick>> recommend(
  Brain brain,
  TasteProfile p, {
  Random? random,
  int size = 60,
}) async {
  if (p.isEmpty) return const [];
  final r = random ?? Random();
  final gate = _Gate(4);
  final seeds = spread<Seed>(
    p.songs,
    (s) => s.weight,
    (s) => artistKey(s.track),
    r,
    count: 12,
  );
  final loved = spread(p.artists, (a) => a.weight, (a) => a.key, r, count: 6);

  // A long title is one song, whoever uploaded it.
  String? title(Track t) {
    final k = _plain(credit(t).title);
    return k.length >= 6 ? k : null;
  }

  final knownTitles = {for (final k in p.known) k.split('|').first}
    ..removeWhere((k) => k.length < 6);
  bool fits(Track t) =>
      t.live &&
      !t.locked &&
      !p.known.contains(songKey(t)) &&
      !knownTitles.contains(title(t)) &&
      !p.avoid.contains(artistKey(t)) &&
      (p.versions || !isVersion(t)) &&
      (t.seconds == 0 || (t.seconds >= 60 && t.seconds <= 900));

  Future<Track?> own(Track t) async {
    if (brain.owns(t)) return t;
    final k = '${brain.kind.name}|${songKey(t)}';
    if (_found.containsKey(k)) return _found[k];
    var failed = false;
    final found = await gate.run(
      () => brain.find(t).catchError((Object e) {
        failed = true;
        throw e;
      }),
    );
    // A failed request is asked again next time; a miss is remembered.
    if (!failed && _found.length < 4000) _found[k] = found;
    return found;
  }

  /// The service's own id for an artist: from the song's credits when they
  /// name that artist and not an uploader, else by name.
  Artist? credited(Track t) {
    final ref = brain.owns(t) ? brain.artistOf(t) : null;
    return ref != null && _artistName(ref.name) == artistKey(t) ? ref : null;
  }

  Future<Artist?> artist(String name, Track sample) async {
    final mine = credited(sample);
    if (mine != null) return mine;
    final k = '${brain.kind.name}|${_artistName(name)}';
    if (_artists.containsKey(k)) return _artists[k];
    final found = await gate.run(() => brain.artistNamed(name));
    _artists[k] = found;
    return found;
  }

  // Asked all at once, four requests at a time.
  final (near, around, refs) = await (
    Future.wait([
      for (final s in seeds)
        own(s.track).then(
          (o) async => o == null
              ? const <Track>[]
              : await gate.run(() => brain.similar(o)) ?? const <Track>[],
        ),
    ]),
    Future.wait([
      for (final a in loved)
        artist(a.name, a.sample).then(
          (ref) async => ref == null
              ? const <Artist>[]
              : await gate.run(() => brain.similarArtists(ref)) ??
                    const <Artist>[],
        ),
    ]),
    Future.wait([for (final a in p.artists.take(3)) artist(a.name, a.sample)]),
  ).wait;

  for (final list in near) {
    list.forEach(_learnFrom);
  }
  for (final list in around) {
    for (final a in list) {
      learnArtist(a.name);
    }
  }

  // Close: neighbours of the listener's songs.
  final close = <String, _Candidate>{};
  for (final (s, seed) in seeds.indexed) {
    for (final (i, t) in near[s].indexed) {
      if (!fits(t)) continue;
      close
          .putIfAbsent(songKey(t), () => _Candidate(t, seed.track, Lane.close))
          .add(seed.weight / (i + 3), seed.track);
    }
  }

  // Fresh: artists the listener's artists lead to.
  final fresh = <String, ({String key, Artist ref, _Candidate c})>{};
  for (final (s, a) in loved.indexed) {
    for (final (i, other) in around[s].indexed) {
      final k = _artistName(other.name);
      if (k.isEmpty || p.knownArtists.contains(k) || p.avoid.contains(k)) {
        continue;
      }
      final entry = fresh.putIfAbsent(
        k,
        () => (
          key: k,
          ref: other,
          c: _Candidate(a.sample, a.sample, Lane.fresh, a.name),
        ),
      );
      entry.c.add(a.weight / (i + 2), a.sample);
      if (entry.c.because == a.sample) entry.c.via = a.name;
    }
  }
  // A new artist the close lane keeps meeting is a good sign too.
  for (final c in close.values) {
    final k = artistKey(c.track);
    if (c.hits < 2 || p.knownArtists.contains(k)) continue;
    final ref = credited(c.track);
    if (ref == null) continue;
    fresh
        .putIfAbsent(
          k,
          () => (
            key: k,
            ref: ref,
            c: _Candidate(
              c.because,
              c.because,
              Lane.fresh,
              artistName(c.because),
            ),
          ),
        )
        .c
        .add(c.score * 0.5, c.because);
  }
  // Pointed at by several favourites: surely in taste.
  for (final n in fresh.values) {
    n.c.score *= 1 + 0.35 * (n.c.hits - 1);
  }
  final newcomers = fresh.values.toList()
    ..sort((a, b) => b.c.score.compareTo(a.c.score));

  final favourites = [
    for (final (i, a) in p.artists.take(3).indexed)
      if (refs[i] case final ref?) (a: a, ref: ref),
  ];

  /// An artist's best-known songs; where the service has no page of them,
  /// a search for the name, keeping that artist's own songs.
  Future<List<Track>> songsBy(Artist ref, String key) async {
    final top = await gate.run(() => brain.topTracks(ref)) ?? const <Track>[];
    if (top.where((t) => fits(t) && artistKey(t) == key).length >= 2) {
      return top;
    }
    final found = await gate.run(() => brain.search(ref.name)) ?? const [];
    return [
      ...top,
      for (final t in found)
        if (artistKey(t) == key) t,
    ];
  }

  final (hits, deepHits) = await (
    Future.wait([for (final n in newcomers.take(10)) songsBy(n.ref, n.key)]),
    Future.wait([for (final f in favourites) songsBy(f.ref, f.a.key)]),
  ).wait;

  final freshPicks = <_Candidate>[];
  for (final (n, newcomer) in newcomers.take(10).indexed) {
    var taken = 0;
    for (final (i, t) in hits[n].indexed) {
      if (taken == 3) break;
      if (!fits(t)) continue;
      // Uploads by a label or a fan page: only the artist's own songs.
      if (artistKey(t) != newcomer.key) continue;
      final already = close[songKey(t)];
      if (already != null) {
        already.score *= 1.3;
        continue;
      }
      freshPicks.add(
        _Candidate(t, newcomer.c.because, Lane.fresh, newcomer.c.via)
          ..score = newcomer.c.score / (i + 1.5),
      );
      taken++;
    }
  }

  final deepPicks = <_Candidate>[];
  for (final (n, f) in favourites.indexed) {
    var taken = 0;
    for (final (i, t) in deepHits[n].indexed) {
      if (taken == 3) break;
      if (!fits(t) || artistKey(t) != f.a.key) continue;
      if (close.containsKey(songKey(t))) continue;
      deepPicks.add(
        _Candidate(t, f.a.sample, Lane.deep)..score = f.a.weight / (i + 3),
      );
      taken++;
    }
  }

  // A song several of the listener's songs lead to is the surest pick.
  for (final c in close.values) {
    c.score *= 1 + 0.25 * (c.hits - 1);
  }
  int byScore(_Candidate a, _Candidate b) => b.score.compareTo(a.score);
  final lanes = {
    Lane.close: close.values.toList()..sort(byScore),
    Lane.fresh: freshPicks..sort(byScore),
    Lane.deep: deepPicks..sort(byScore),
  };
  return _weave(lanes, size: size);
}

/// The lanes in turn, about five close, three fresh and two deep in ten.
/// One artist twice at most; one song once.
List<Pick> _weave(Map<Lane, List<_Candidate>> lanes, {required int size}) {
  const pattern = [
    Lane.close,
    Lane.fresh,
    Lane.close,
    Lane.deep,
    Lane.close,
    Lane.fresh,
    Lane.close,
    Lane.close,
    Lane.fresh,
    Lane.deep,
  ];
  final at = {for (final l in Lane.values) l: 0};
  final per = <String, int>{};
  final seen = <String>{};
  final out = <Pick>[];
  _Candidate? next(Lane l) {
    final list = lanes[l] ?? const [];
    while (at[l]! < list.length) {
      final c = list[at[l]!];
      at[l] = at[l]! + 1;
      final a = artistKey(c.track);
      final name = _plain(credit(c.track).title);
      if ((per[a] ?? 0) >= 2 ||
          seen.contains(songKey(c.track)) ||
          (name.length >= 6 && seen.contains(name))) {
        continue;
      }
      seen
        ..add(songKey(c.track))
        ..add(name);
      per[a] = (per[a] ?? 0) + 1;
      return c;
    }
    return null;
  }

  for (var turn = 0; out.length < size; turn++) {
    final want = pattern[turn % pattern.length];
    final c =
        next(want) ?? next(Lane.close) ?? next(Lane.fresh) ?? next(Lane.deep);
    if (c == null) break;
    out.add(Pick(c.track, c.because, lane: c.lane, via: c.via));
  }
  return apart(out);
}

/// Moves a song down when its artist was among the two before it.
List<Pick> apart(List<Pick> list) {
  final out = [...list];
  for (var i = 1; i < out.length; i++) {
    bool near(int j) =>
        [for (var k = max(0, i - 2); k < i; k++) artistKey(out[k].track)]
            .contains(artistKey(out[j].track));
    if (!near(i)) continue;
    for (var j = i + 1; j < out.length && j < i + 8; j++) {
      if (!near(j)) {
        out.insert(i, out.removeAt(j));
        break;
      }
    }
  }
  return out;
}

/// Blends the "similar songs" lists of all seeds. A song scores higher the
/// nearer the top it is and the more seeds lead to it. Songs the listener
/// already knows are left out, and one artist gets two places at most.
List<Pick> blend(
  List<Seed> seeds,
  List<List<Track>> similar, {
  required Iterable<Track> known,
  int limit = 20,
}) {
  final skip = {for (final t in known) songKey(t)};
  final close = <String, _Candidate>{};
  for (var s = 0; s < seeds.length && s < similar.length; s++) {
    for (final (i, t) in similar[s].indexed) {
      if (t.locked || skip.contains(songKey(t))) continue;
      close
          .putIfAbsent(
            songKey(t),
            () => _Candidate(t, seeds[s].track, Lane.close),
          )
          .add(seeds[s].weight / (i + 4), seeds[s].track);
    }
  }
  final order = close.values.toList()
    ..sort((a, b) => b.score.compareTo(a.score));
  final perArtist = <String, int>{};
  return [
    for (final c in order)
      if ((perArtist[artistKey(c.track)] =
              (perArtist[artistKey(c.track)] ?? 0) + 1) <=
          2)
        Pick(c.track, c.because),
  ].take(limit).toList();
}

/// What the listener plays and likes, and what to offer next. Everything is
/// worked out on the phone; the history never leaves it.
class Taste extends ChangeNotifier {
  Taste._();
  static final instance = Taste._();

  /// Newest first.
  final _history = <Heard>[];
  List<Pick> picks = const [];
  bool busy = false;

  String _builtFor = '';
  DateTime _builtAt = DateTime(2000);
  Timer? _debounce;
  String _wanted = '';
  BrainKind? _brain;

  /// How the listener took this session's picks: by artist, by the song
  /// they were found through, by lane. Positive is good.
  final _mood = <String, double>{};

  List<Track> get recent => [for (final e in _history.take(12)) e.track];

  /// Everything remembered, newest first.
  List<Track> get history => [for (final e in _history) e.track];

  /// The service Muse Wave asks.
  BrainKind get brain => _brain ?? BrainKind.fallback;

  /// Whether the listener chose the brain, or it follows the sources.
  bool get brainChosen => _brain != null;

  Future<void> setBrain(BrainKind? kind, List<Track> liked) async {
    _brain = kind;
    await Store.write('brain', kind?.name);
    notifyListeners();
    refresh(liked);
  }

  Future<void> load() async {
    _brain = BrainKind.named(await Store.read('brain'));
    // The picks of the last launch show at once; they are refreshed later.
    final saved = await Store.read('picks');
    if (saved is Map) {
      try {
        picks = [
          for (final p in saved['picks'] as List) Pick.fromJson(p as Map),
        ];
        _builtFor = saved['for'] as String;
        _builtAt = DateTime.fromMillisecondsSinceEpoch(saved['at'] as int);
      } catch (e) {
        debugPrint('muse: cannot read saved picks: $e');
      }
    }
    final m = await Store.read('taste');
    if (m is! List) return;
    for (final e in m) {
      try {
        _history.add((
          track: Track.fromJson((e as Map)['track'] as Map),
          plays: (e['plays'] as int?) ?? 0,
          skips: (e['skips'] as int?) ?? 0,
        ));
      } catch (error) {
        debugPrint('muse: skipping a damaged history entry: $error');
      }
    }
  }

  void _save() => Store.write('taste', [
    for (final e in _history)
      {
        'track': e.track.toJson(),
        'plays': e.plays,
        if (e.skips > 0) 'skips': e.skips,
      },
  ]);

  void clear() {
    _history.clear();
    _mood.clear();
    _save();
    notifyListeners();
  }

  /// A track started playing. [listened] is set once it has been on long
  /// enough to count: a skipped song says nothing good about taste.
  void record(Track t, {bool listened = false}) {
    if (!t.live) return;
    final i = _history.indexWhere((e) => e.track.id == t.id);
    final old = i < 0 ? null : _history.removeAt(i);
    _history.insert(0, (
      track: t,
      plays: (old?.plays ?? 0) + (listened ? 1 : 0),
      skips: old?.skips ?? 0,
    ));
    if (_history.length > 200) _history.removeLast();
    if (listened) _feel(t, 1);
    _save();
    notifyListeners();
  }

  /// The listener moved on within the first half minute.
  void skipped(Track t) {
    if (!t.live) return;
    final i = _history.indexWhere((e) => e.track.id == t.id);
    if (i >= 0) {
      final e = _history[i];
      _history[i] = (track: e.track, plays: e.plays, skips: e.skips + 1);
      _save();
    }
    _feel(t, -1);
  }

  /// A heart from inside the wave: the strongest good sign.
  void loved(Track t) => _feel(t, 2);

  void _feel(Track t, double how) {
    _mood.update('a|${artistKey(t)}', (v) => v + how, ifAbsent: () => how);
    final p = _pickOf(t);
    if (p == null) return;
    _mood.update(
      's|${songKey(p.because)}',
      (v) => v + how * 0.6,
      ifAbsent: () => how * 0.6,
    );
    _mood.update(
      'l|${p.lane.name}',
      (v) => v + how * 0.3,
      ifAbsent: () => how * 0.3,
    );
  }

  Pick? _pickOf(Track t) {
    final k = songKey(t);
    return picks.where((p) => songKey(p.track) == k).firstOrNull;
  }

  double _bias(Track t) {
    final p = _pickOf(t);
    return (_mood['a|${artistKey(t)}'] ?? 0) +
        (p == null
            ? 0
            : (_mood['s|${songKey(p.because)}'] ?? 0) +
                  (_mood['l|${p.lane.name}'] ?? 0));
  }

  /// The rest of the wave, reordered by how this session went: what is
  /// related to skipped songs sinks, an artist skipped twice leaves, what is
  /// related to songs played through or loved comes closer.
  List<Track> adapt(List<Track> upcoming) {
    final kept = [
      for (final t in upcoming)
        if ((_mood['a|${artistKey(t)}'] ?? 0) > -2 || _pickOf(t) == null) t,
    ];
    final place = {
      for (final (i, t) in kept.indexed) t.id: i - _bias(t).clamp(-4, 4) * 3,
    };
    return kept..sort((a, b) => place[a.id]!.compareTo(place[b.id]!));
  }

  /// Favourites first, then what was really listened to.
  List<Seed> seeds(List<Track> liked) =>
      profileOf(liked, _history).songs.take(12).toList();

  /// The opening of Muse Wave: the picks with a favourite now and then, or
  /// the chart while nothing is known about the listener.
  List<Track> wave(List<Track> liked, List<Track> chart, [Random? random]) {
    final r = random ?? Random();
    // Shuffled a little, inside groups, so each start sounds new but the
    // lanes stay woven.
    final found = <Track>[];
    final all = [for (final p in picks) p.track];
    for (var i = 0; i < all.length; i += 6) {
      found.addAll(all.sublist(i, min(i + 6, all.length))..shuffle(r));
    }
    final known = [
      for (final t in liked)
        if (t.live && !t.locked) t,
    ]..shuffle(r);
    if (found.isEmpty && known.isEmpty) {
      return [
        for (final t in chart)
          if (!t.locked) t,
      ]..shuffle(r);
    }
    final out = <Track>[];
    final seen = <String>{};
    var f = 0, k = 0;
    while (f < found.length || k < known.length) {
      // Four new songs, then a familiar one.
      final familiar =
          k < known.length && (out.length % 5 == 4 || f >= found.length);
      final t = familiar ? known[k++] : found[f++];
      if (seen.add(songKey(t))) out.add(t);
      if (out.length >= 30) break;
    }
    return adapt(out);
  }

  /// More picks for a wave that is running out, none already in [queue].
  /// When few are left, new ones are built from other songs.
  List<Track> more(List<Track> queue, List<Track> liked, {int count = 10}) {
    final have = {for (final t in queue) songKey(t)};
    final left = [
      for (final p in picks)
        if (!have.contains(songKey(p.track))) p.track,
    ];
    if (left.length < count * 2) refresh(liked);
    return adapt(left).take(count).toList();
  }

  /// Builds the picks anew even if nothing has changed.
  void refresh(List<Track> liked) {
    _builtFor = '-';
    update(liked);
  }

  String _keyFor(List<Track> liked) =>
      [brain.name, for (final s in seeds(liked)) s.track.id].join(',');

  /// Rebuilds the picks when the seeds have changed or gone stale.
  void update(List<Track> liked) {
    final key = _keyFor(liked);
    final age = DateTime.now().difference(_builtAt);
    if (key == _wanted && (busy || _debounce?.isActive == true)) return;
    if (key == _builtFor &&
        age <
            (picks.isEmpty && key.contains(',')
                ? const Duration(minutes: 2)
                : const Duration(hours: 6))) {
      return;
    }
    _wanted = key;
    _debounce?.cancel();
    _debounce = Timer(
      Duration(seconds: picks.isEmpty ? 0 : 3),
      () => _build(key, liked),
    );
  }

  Future<void> _build(String key, List<Track> liked) async {
    final profile = profileOf(liked, _history);
    busy = !profile.isEmpty;
    notifyListeners();
    List<Pick> fresh;
    try {
      fresh = await recommend(Brain.of(brain), profile);
    } catch (e) {
      debugPrint('muse wave: build failed: $e');
      fresh = const [];
    }
    // The seeds changed while this was loading: a newer build follows.
    if (key != _wanted) return;
    _builtFor = key;
    _builtAt = DateTime.now();
    // A dead network must not wipe the picks already on screen.
    if (fresh.isNotEmpty || profile.isEmpty) {
      picks = fresh;
      Store.write('picks', {
        'for': key,
        'at': _builtAt.millisecondsSinceEpoch,
        'picks': [for (final p in picks) p.toJson()],
      });
    } else {
      // Try again in a couple of minutes.
      _builtAt = DateTime.now().subtract(const Duration(hours: 6, minutes: -2));
    }
    busy = false;
    notifyListeners();
  }
}
