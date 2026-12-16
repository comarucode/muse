import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'data.dart';
import 'store.dart';
import 'streaming.dart';

class Pick {
  const Pick(this.track, this.because);
  final Track track;

  /// The favourite or recently played song this one was found through.
  final Track because;
}

/// A song and how much it says about the listener.
typedef Seed = ({Track track, double weight});

String _plain(String s) => s
    .toLowerCase()
    .split(RegExp(r'[(\[]'))
    .first
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

String _artist(Track t) => _plain(t.artist.split(RegExp(r',| и | & ')).first);

/// The same song on two services counts as one.
String songKey(Track t) => '${_plain(t.title)}|${_artist(t)}';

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
  final score = <String, double>{};
  final best = <String, double>{};
  final picks = <String, Pick>{};
  for (var s = 0; s < seeds.length && s < similar.length; s++) {
    for (final (i, t) in similar[s].indexed) {
      final k = songKey(t);
      if (t.locked || skip.contains(k)) continue;
      final gain = seeds[s].weight / (i + 4);
      score[k] = (score[k] ?? 0) + gain;
      if (gain > (best[k] ?? 0)) {
        best[k] = gain;
        picks[k] = Pick(picks[k]?.track ?? t, seeds[s].track);
      }
    }
  }
  final order = score.keys.toList()
    ..sort((a, b) => score[b]!.compareTo(score[a]!));
  final perArtist = <String, int>{};
  return [
    for (final k in order)
      if ((perArtist[_artist(picks[k]!.track)] =
              (perArtist[_artist(picks[k]!.track)] ?? 0) + 1) <=
          2)
        picks[k]!,
  ].take(limit).toList();
}

/// What the listener plays and likes, and what to offer next. Everything is
/// worked out on the phone; the history never leaves it.
class Taste extends ChangeNotifier {
  Taste._();
  static final instance = Taste._();

  /// Newest first.
  final _history = <({Track track, int plays})>[];
  List<Pick> picks = const [];
  bool busy = false;

  String _builtFor = '';
  DateTime _builtAt = DateTime(2000);
  Timer? _debounce;
  String _wanted = '';

  List<Track> get recent => [for (final e in _history.take(12)) e.track];

  /// Everything remembered, newest first.
  List<Track> get history => [for (final e in _history) e.track];

  Future<void> load() async {
    // The picks of the last launch show at once; they are refreshed later.
    final saved = await Store.read('picks');
    if (saved is Map) {
      try {
        picks = [
          for (final p in saved['picks'] as List)
            Pick(
              Track.fromJson((p as Map)['track'] as Map),
              Track.fromJson(p['because'] as Map),
            ),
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
        ));
      } catch (error) {
        debugPrint('muse: skipping a damaged history entry: $error');
      }
    }
  }

  void _save() => Store.write('taste', [
    for (final e in _history) {'track': e.track.toJson(), 'plays': e.plays},
  ]);

  void clear() {
    _history.clear();
    _save();
    notifyListeners();
  }

  /// A track started playing. [listened] is set once it has been on long
  /// enough to count: a skipped song says nothing about taste.
  void record(Track t, {bool listened = false}) {
    if (!t.live) return;
    final i = _history.indexWhere((e) => e.track.id == t.id);
    final plays = (i < 0 ? 0 : _history.removeAt(i).plays) + (listened ? 1 : 0);
    _history.insert(0, (track: t, plays: plays));
    if (_history.length > 100) _history.removeLast();
    _save();
    notifyListeners();
  }

  /// Favourites first, then what was really listened to.
  List<Seed> seeds(List<Track> liked) {
    final out = <Seed>[];
    final seen = <String>{};
    void add(Track t, double w) {
      if (t.live && seen.add(songKey(t))) out.add((track: t, weight: w));
    }

    for (final (i, t) in liked.take(5).indexed) {
      add(t, 2.0 - i * 0.15);
    }
    final played = [
      for (final e in _history)
        if (e.plays > 0) e,
    ];
    for (final (i, e) in played.take(8).indexed) {
      if (out.length >= 8) break;
      add(e.track, (1.0 - i * 0.08) + e.plays.clamp(0, 5) * 0.1);
    }
    return out;
  }

  /// The opening of Muse Wave: the picks with a favourite now and then, or
  /// the chart while nothing is known about the listener.
  List<Track> wave(List<Track> liked, List<Track> chart, [Random? random]) {
    final r = random ?? Random();
    final found = [for (final p in picks) p.track]..shuffle(r);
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
      // Three new songs, then a familiar one.
      final familiar =
          k < known.length && (out.length % 4 == 3 || f >= found.length);
      final t = familiar ? known[k++] : found[f++];
      if (seen.add(songKey(t))) out.add(t);
    }
    return out;
  }

  /// Builds the picks anew even if nothing has changed.
  void refresh(List<Track> liked) {
    _builtFor = '-';
    update(liked);
  }

  /// Rebuilds the picks when the seeds have changed or gone stale.
  void update(List<Track> liked) {
    final from = seeds(liked);
    final key = [for (final s in from) s.track.id].join(',');
    final age = DateTime.now().difference(_builtAt);
    if (key == _wanted && (busy || _debounce?.isActive == true)) return;
    if (key == _builtFor &&
        age <
            (picks.isEmpty && key.isNotEmpty
                ? const Duration(minutes: 2)
                : const Duration(hours: 6))) {
      return;
    }
    _wanted = key;
    _debounce?.cancel();
    _debounce = Timer(
      Duration(seconds: picks.isEmpty ? 0 : 3),
      () => _build(from, key, liked),
    );
  }

  Future<void> _build(List<Seed> from, String key, List<Track> liked) async {
    busy = from.isNotEmpty;
    notifyListeners();
    final similar = await Future.wait([
      for (final s in from)
        Streaming.related(s.track)
            .timeout(const Duration(seconds: 15))
            .catchError((Object e) {
              debugPrint('muse: nothing similar to ${s.track.title}: $e');
              return <Track>[];
            }),
    ]);
    // The seeds changed while this was loading: a newer build follows.
    if (key != _wanted) return;
    final fresh = blend(
      from,
      similar,
      known: [...liked, for (final e in _history) e.track],
    );
    _builtFor = key;
    _builtAt = DateTime.now();
    // A dead network must not wipe the picks already on screen.
    final reached = similar.any((l) => l.isNotEmpty);
    if (reached || from.isEmpty) {
      picks = fresh;
      Store.write('picks', {
        'for': key,
        'at': _builtAt.millisecondsSinceEpoch,
        'picks': [
          for (final p in picks)
            {'track': p.track.toJson(), 'because': p.because.toJson()},
        ],
      });
    } else {
      // Try again in a couple of minutes.
      _builtAt = DateTime.now().subtract(const Duration(hours: 6, minutes: -2));
    }
    busy = false;
    notifyListeners();
  }
}
