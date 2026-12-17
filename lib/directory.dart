part of 'streaming.dart';

enum Category {
  all('Все'),
  artists('Авторы'),
  songs('Треки'),
  albums('Альбомы');

  const Category(this.label);
  final String label;
}

class MusicEntry {
  const MusicEntry(
    this.source,
    this.kind,
    this.id,
    this.name,
    this.by,
    this.art, {
    this.note = '',
  });
  final Source source;
  final Category kind;
  final String id, name, by, note;
  final String? art;
  bool get artist => kind == Category.artists;
  String get subtitle => [
    if (by.isNotEmpty) by,
    if (note.isNotEmpty) note,
    source.label,
  ].join(' · ');
  Future<List<Track>> tracks() =>
      (source == Source.youtube ? _youtubeTracks() : _cloudTracks()).timeout(
        const Duration(seconds: 25),
      );

  static Future<List<MusicEntry>> find(
    String query,
    Source source,
    Category kind,
  ) async {
    final artist = kind == Category.artists;
    if (source == Source.soundcloud) {
      final path = artist ? 'users' : 'albums';
      final json = await Streaming._scJson(
        (key) =>
            '${Streaming._sc}/search/$path?q=${Uri.encodeQueryComponent(query)}&limit=20&offset=0&client_id=$key',
      );
      return cloudEntries(json, kind);
    }
    final response = await _music('search', {
      'query': query,
      'params': artist
          ? 'EgWKAQIgAWoKEAkQBRAKEAMQBA=='
          : 'EgWKAQIYAWoKEAkQBRAKEAMQBA==',
    });
    final results = <String, MusicEntry>{};
    for (final row in _nodes(response, 'musicResponsiveListItemRenderer')) {
      final id =
          row['navigationEndpoint']?['browseEndpoint']?['browseId'] as String?;
      final name = _column(row, 0);
      if (id == null || name.isEmpty || !id.startsWith(artist ? 'UC' : 'MPRE'))
        continue;
      final info = _column(row, 1).split(' • ');
      final by = artist ? '' : (info.length > 1 ? info[1] : '');
      final note = artist
          ? (info.length > 1 ? info.last : '')
          : [info.first, if (info.length > 2) info.last].join(' · ');
      results[id] = MusicEntry(
        source,
        kind,
        id,
        name,
        by,
        _thumb(row),
        note: note,
      );
    }
    return results.values.toList();
  }

  static List<MusicEntry> cloudEntries(Map json, Category kind) {
    final artist = kind == Category.artists;
    final results = <String, MusicEntry>{};
    for (final row in (json['collection'] as List? ?? []).whereType<Map>()) {
      if (!artist && row['is_album'] == false) continue;
      final id = row['id']?.toString();
      final name = (row[artist ? 'username' : 'title'] as String? ?? '').trim();
      if (id == null || name.isEmpty) continue;
      final image = artist
          ? row['avatar_url']
          : row['artwork_url'] ?? row['user']?['avatar_url'];
      results[id] = MusicEntry(
        Source.soundcloud,
        kind,
        id,
        name,
        artist ? '' : row['user']?['username'] ?? '',
        Streaming.realArt(image)?.replaceFirst('-large.', '-t500x500.'),
        note: artist
            ? (row['followers_count'] is num
                  ? '${row['followers_count']} подписч.'
                  : '')
            : row['release_date']?.toString().split('-').first ?? '',
      );
    }
    return results.values.toList();
  }

  static Future<Map> _music(String method, Map<String, dynamic> data) =>
      Streaming._post('${Streaming._yt}/$method?prettyPrint=false', {
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20250310.01.00',
            'hl': 'ru',
            'gl': 'RU',
          },
        },
        ...data,
      }, ua: Streaming._ua);
  static Iterable<Map> _nodes(dynamic obj, String key) sync* {
    if (obj is Map) {
      if (obj[key] is Map) {
        yield obj[key];
        return;
      }
      for (final child in obj.values) {
        yield* _nodes(child, key);
      }
    } else if (obj is List) {
      for (final child in obj) {
        yield* _nodes(child, key);
      }
    }
  }

  static String _column(Map row, int i, {bool fixed = false}) {
    final cols = row[fixed ? 'fixedColumns' : 'flexColumns'] as List?;
    if (cols == null || i >= cols.length) return '';
    final text =
        cols[i][fixed
            ? 'musicResponsiveListItemFixedColumnRenderer'
            : 'musicResponsiveListItemFlexColumnRenderer']?['text'];
    return (text?['runs'] as List?)
            ?.map((e) => e['text'] ?? '')
            .join()
            .trim() ??
        text?['simpleText'] ??
        '';
  }

  static String? _thumb(Map row) {
    final images =
        row['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails']
            as List?;
    return images?.lastOrNull?['url'];
  }

  Future<List<Track>> _youtubeTracks() async {
    final page = await _music('browse', {'browseId': id});
    final shelf = _nodes(page, 'musicShelfRenderer').firstOrNull;
    final more = shelf?['bottomEndpoint']?['browseEndpoint'];
    if (artist && more?['browseId'] != null) {
      try {
        final expanded = await _music('browse', {
          'browseId': more['browseId'],
          if (more['params'] != null) 'params': more['params'],
        }).timeout(const Duration(seconds: 8));
        final songs = _songs(expanded);
        if (songs.isNotEmpty) return songs;
      } catch (_) {
        /* The artist's featured songs still work. */
      }
    }
    return _songs(shelf ?? page);
  }

  static int rowSeconds(Map row) {
    final flex = row['flexColumns'] as List? ?? const [];
    for (final text in [
      _column(row, 0, fixed: true),
      for (int i = flex.length - 1; i > 0; i--) _column(row, i),
    ]) {
      final match = RegExp(r'(?:^|[•·])\s*((?:\d+:)?\d+:[0-5]\d)\s*$')
          .firstMatch(text);
      if (match != null)
        return match[1]!
            .split(':')
            .fold<int>(0, (n, v) => 60 * n + int.parse(v));
    }
    return 0;
  }

  List<Track> _songs(Map page) {
    final songs = <String, Track>{};
    for (final row in _nodes(page, 'musicResponsiveListItemRenderer')) {
      final video = row['playlistItemData']?['videoId'];
      final title = _column(row, 0);
      if (video == null || title.isEmpty) continue;
      final who = _column(row, 1).split(' • ').first;
      final seconds = rowSeconds(row);
      final refs = links(row['flexColumns']);
      songs[video] = Streaming.make(
        'yt$video',
        title,
        refs.people.isNotEmpty
            ? refs.people.keys.join(', ')
            : artist
            ? name
            : by.isNotEmpty
            ? by
            : who,
        '',
        seconds,
        _thumb(row) ?? art,
        'yt:$video',
        null,
        false,
        null,
        artist ? refs.album : id,
        artist ? refs.name : name,
        refs.people,
      );
    }
    return songs.values.toList();
  }

  Future<List<Track>> _cloudTracks() async {
    final path = artist ? 'users/$id/tracks?limit=50&' : 'playlists/$id?';
    var page = await Streaming._scJson(
      (key) => '${Streaming._sc}/${path}client_id=$key',
    );
    if (artist && (page["collection"] as List? ?? []).isEmpty) {
      page = await Streaming._scJson(
        (key) => "${Streaming._sc}/users/$id/toptracks?limit=50&client_id=$key",
      );
    }
    final rows = (page[artist ? 'collection' : 'tracks'] as List? ?? [])
        .whereType<Map>()
        .toList();
    final missing = [
      for (final r in rows)
        if (r['id'] != null && r['media'] == null) r['id'],
    ];
    final details = <dynamic, Map>{};
    for (var i = 0; i < missing.length; i += 50) {
      final ids = missing.skip(i).take(50).join(',');
      final key = await Streaming._id();
      final data = jsonDecode(
        await Streaming._get('${Streaming._sc}/tracks?ids=$ids&client_id=$key'),
      );
      if (data is List) {
        for (final r in data.whereType<Map>()) {
          details[r['id']] = r;
        }
      }
    }
    return [
      for (final r in rows)
        ?_attach(
          Streaming._soundcloudTrack(details[r['id']] ?? r, keepLocked: true),
        ),
    ];
  }

  Track? _attach(Track? t) => t == null || artist
      ? t
      : Track.fromJson({...t.toJson(), 'releaseId': id, 'releaseName': name});
  static ({String? album, String? name, Map<String, String> people}) links(
    dynamic node,
  ) {
    final people = <String, String>{};
    String? album, name;
    for (final run
        in _nodes(node, 'text')
            .expand((v) => (v['runs'] as List? ?? []).whereType<Map>())
            .followedBy(
              node is Map
                  ? (node['runs'] as List? ?? []).whereType<Map>()
                  : const <Map>[],
            )) {
      final id = run['navigationEndpoint']?['browseEndpoint']?['browseId'];
      final title = (run['text'] ?? '').toString().trim();
      if (title.isEmpty || id is! String) continue;
      if (id.startsWith('UC')) people[title] = 'yt:$id';
      if (id.startsWith('MPRE')) {
        album = id;
        name = title;
      }
    }
    return (album: album, name: name, people: people);
  }

  Future<List<Track>> featured() async {
    if (source == Source.youtube) {
      final page = await _music('browse', {'browseId': id});
      final shelf = _nodes(page, 'musicShelfRenderer').firstOrNull;
      return _songs(shelf ?? page);
    }
    final page = await Streaming._scJson(
      (key) => "${Streaming._sc}/users/$id/toptracks?limit=10&client_id=$key",
    );
    return [
      for (final r in (page['collection'] as List? ?? []).whereType<Map>())
        ?Streaming._soundcloudTrack(r),
    ];
  }

  /// Artists this one's listeners also play: the «Fans might also like»
  /// row of a YouTube Music artist page, SoundCloud's related artists.
  static Future<List<MusicEntry>> similarArtists(
    Source source,
    String id,
  ) async {
    if (source == Source.soundcloud) {
      final json = await Streaming._scJson(
        (key) =>
            '${Streaming._sc}/users/$id/relatedartists?limit=20&client_id=$key',
      );
      return cloudEntries(json, Category.artists);
    }
    final page = await _music('browse', {'browseId': id});
    final out = <String, MusicEntry>{};
    for (final shelf in _nodes(page, 'musicCarouselShelfRenderer')) {
      for (final item in (shelf['contents'] as List? ?? const [])) {
        final row = (item as Map?)?['musicTwoRowItemRenderer'] as Map?;
        final other =
            row?['navigationEndpoint']?['browseEndpoint']?['browseId']
                as String?;
        final name = ((row?['title']?['runs'] as List?) ?? const [])
            .map((e) => '${(e as Map)['text']}')
            .join()
            .trim();
        if (other == null || !other.startsWith('UC') || other == id) continue;
        if (name.isEmpty) continue;
        final images =
            row?['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails']
                as List?;
        out[other] = MusicEntry(
          Source.youtube,
          Category.artists,
          other,
          name,
          '',
          (images?.lastOrNull as Map?)?['url'] as String?,
        );
      }
    }
    return out.values.toList();
  }

  static Future<MusicEntry?> albumOf(Track track) async {
    final yt = track.endpoint?.startsWith('yt:') ?? false;
    final source = yt ? Source.youtube : Source.soundcloud;
    if (track.releaseId != null)
      return MusicEntry(
        source,
        Category.albums,
        track.releaseId!,
        track.releaseName ?? track.title,
        track.artist,
        track.art,
      );
    if (!yt) {
      final id = RegExp(r'(?:soundcloud:tracks:|/tracks/)(\d+)')
          .firstMatch(Uri.decodeFull(track.endpoint ?? ''))
          ?.group(1);
      if (id != null) {
        try {
          final page = await Streaming._scJson(
            (key) =>
                '${Streaming._sc}/tracks/$id/albums?limit=10&client_id=$key',
          ).timeout(const Duration(seconds: 5));
          final results = cloudEntries(page, Category.albums);
          if (results.isNotEmpty) return results.first;
        } catch (_) {}
      }
    }
    if (!Streaming.youtubeEnabled) return null;
    final found = await Streaming.youtubeSearch(
      '${track.artist} ${track.title}',
    );
    final exact = found
        .where((x) => x.endpoint == track.endpoint && x.releaseId != null)
        .firstOrNull;
    final selected =
        exact ??
        Streaming.verifiedMatch(
          track,
          found.where((x) => x.releaseId != null).toList(),
        );
    if (selected == null) return null;
    return albumOf(selected);
  }
}
