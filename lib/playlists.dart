import 'package:flutter/foundation.dart';

import 'data.dart';
import 'store.dart';

/// The listener's own playlists, kept on the phone.
class Playlists extends ChangeNotifier {
  Playlists._();
  static final instance = Playlists._();

  final List<({int id, String name, List<Track> tracks})> all = [];

  Future<void> load() async {
    final saved = await Store.read('playlists');
    if (saved is! List) return;
    for (final p in saved) {
      try {
        all.add((
          id: (p as Map)['id'] as int,
          name: p['name'] as String,
          tracks: Track.listFrom(p['tracks']),
        ));
      } catch (e) {
        debugPrint('muse: skipping a damaged playlist: $e');
      }
    }
  }

  void _changed() {
    Store.write('playlists', [
      for (final p in all)
        {
          'id': p.id,
          'name': p.name,
          'tracks': [for (final t in p.tracks) t.toJson()],
        },
    ]);
    notifyListeners();
  }

  /// Returns the new playlist's id, or null when the name is blank.
  int? create(String name, [Track? first]) {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    final id = DateTime.now().microsecondsSinceEpoch;
    all.insert(0, (id: id, name: clean, tracks: [?first]));
    _changed();
    return id;
  }

  /// Puts every track at the end of the playlist, skipping ones it has.
  void addAll(int playlist, Iterable<Track> tracks) {
    for (final p in all) {
      if (p.id != playlist) continue;
      for (final t in tracks) {
        if (!p.tracks.any((e) => e.id == t.id)) p.tracks.add(t);
      }
      _changed();
      return;
    }
  }

  bool contains(int playlist, Track t) =>
      all.any((p) => p.id == playlist && p.tracks.any((e) => e.id == t.id));

  /// Adds the track, or takes it out if it is already there.
  void flip(int playlist, Track t) {
    for (final p in all) {
      if (p.id != playlist) continue;
      if (p.tracks.any((e) => e.id == t.id)) {
        p.tracks.removeWhere((e) => e.id == t.id);
      } else {
        p.tracks.add(t);
      }
      _changed();
      return;
    }
  }

  void rename(int playlist, String name) {
    final i = all.indexWhere((p) => p.id == playlist);
    final clean = name.trim();
    if (i < 0 || clean.isEmpty) return;
    all[i] = (id: playlist, name: clean, tracks: all[i].tracks);
    _changed();
  }

  void delete(int playlist) {
    all.removeWhere((p) => p.id == playlist);
    _changed();
  }
}
