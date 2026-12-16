import 'cover.dart';

class Track {
  const Track(
    this.id,
    this.title,
    this.artist,
    this.genre,
    this.seconds,
    this.cover, {
    this.art,
    this.endpoint,
    this.auth,
    this.hls = false,
    this.locked = false,
    this.format,
    this.provider,
    this.releaseId,
    this.releaseName,
    this.credits = const {},
  });

  final int id;
  final String title, artist, genre;
  final int seconds;
  final CoverStyle cover;

  /// Real artwork, when the track comes from the network.
  final String? art;

  /// Where the audio is resolved from. Null for the invented demo tracks.
  final String? endpoint;
  final String? format, provider, releaseId, releaseName;
  final Map<String, String> credits;
  final String? auth;
  final bool hls;

  /// Found, but protected by the rights holder (DRM): it cannot be played.
  final bool locked;

  bool get live => endpoint != null;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'genre': genre,
    'seconds': seconds,
    'cover': cover.name,
    'art': art,
    'endpoint': endpoint,
    'auth': auth,
    'hls': hls,
    if (format != null) 'format': format,
    if (releaseId != null) 'releaseId': releaseId,
    if (releaseName != null) 'releaseName': releaseName,
    if (credits.isNotEmpty) 'credits': credits,
    if (provider != null) 'provider': provider,
  };

  /// Reads a saved list, leaving out anything damaged: one bad record must
  /// not keep the app from starting.
  static List<Track> listFrom(Object? saved) {
    if (saved is! List) return [];
    final out = <Track>[];
    for (final m in saved) {
      try {
        out.add(fromJson(m as Map));
      } catch (_) {}
    }
    return out;
  }

  static Track fromJson(Map m) => Track(
    m['id'] as int,
    m['title'] as String,
    m['artist'] as String,
    m['genre'] as String,
    m['seconds'] as int,
    CoverStyle.values.asNameMap()[m['cover']] ?? CoverStyle.vinyl,
    // Tracks saved earlier may carry the placeholder avatar.
    art: '${m['art']}'.contains('default_avatar') ? null : m['art'] as String?,
    endpoint: m['endpoint'] as String?,
    auth: m['auth'] as String?,
    hls: m['hls'] == true,
    format: m['format'] as String?,
    provider: m['provider'] as String?,
    releaseId: m['releaseId'],
    releaseName: m['releaseName'],
    credits: Map<String, String>.from(m['credits'] ?? {}),
  );

  Duration get length => Duration(seconds: seconds);
}

class Playlist {
  const Playlist(this.title, this.author, this.tracks);
  final String title, author;
  final List<Track> tracks;
}

class Catalog {
  const Catalog(this.tracks, this.playlists);
  final List<Track> tracks;
  final List<Playlist> playlists;
}

/// The server plugs in here: implement [load] over HTTP.
abstract class MusicRepository {
  Future<Catalog> load();
}

/// Invented demo content.
class DemoRepository implements MusicRepository {
  @override
  Future<Catalog> load() async {
    const t = [
      Track(
        1,
        'Последний трамвай',
        'полустанок',
        'Инди',
        214,
        CoverStyle.tiles,
      ),
      Track(2, 'Соль на окне', 'Вера Крон', 'Поп', 187, CoverStyle.corona),
      Track(3, 'Кварталы', 'Антон Мель', 'Хип-хоп', 163, CoverStyle.dunes),
      Track(
        4,
        'Медленный свет',
        'Север и Лампа',
        'Эмбиент',
        342,
        CoverStyle.vinyl,
      ),
      Track(5, 'Помехи', 'кассета 90', 'Электроника', 256, CoverStyle.light),
      Track(6, 'Июль без тебя', 'Мира Лис', 'Поп', 201, CoverStyle.sphere),
      Track(7, 'Двор-колодец', 'полустанок', 'Инди', 229, CoverStyle.orbit),
      Track(
        8,
        'Ночная смена',
        'кассета 90',
        'Электроника',
        298,
        CoverStyle.tiles,
      ),
    ];
    return Catalog(t, [
      Playlist('В дороге', 'ты', [t[0], t[4], t[6], t[7]]),
      Playlist('Тихие вечера', 'ты', [t[3], t[1], t[5]]),
      Playlist('Новые имена', 'Muse', [t[2], t[5], t[7]]),
    ]);
  }
}
