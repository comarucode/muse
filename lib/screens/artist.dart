part of 'library.dart';

List<String> artistNames(Track track) {
  if (track.credits.isNotEmpty) return track.credits.keys.toList();
  return track.artist
      .split(
        RegExp(
          r'\s*,\s*|\s+(?:и|&|x|feat\.?|ft\.?|with)\s+',
          caseSensitive: false,
        ),
      )
      .map((v) => v.trim())
      .where((v) => v.isNotEmpty)
      .toSet()
      .toList();
}

Future<void> chooseArtist(BuildContext context, Track track) async {
  final names = artistNames(track);
  if (names.isEmpty) return;
  final nav = Navigator.of(context);
  String? selected = names.first;
  if (names.length > 1) {
    selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: ink,
      useSafeArea: true,
      isScrollControlled: true,
      barrierColor: const Color(0x99000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        side: BorderSide(color: hairline),
      ),
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 410),
        reverseDuration: Duration(milliseconds: 270),
      ),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * .74,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            children: [
              Center(child: Container(width: 34, height: 3, color: faint)),
              const SizedBox(height: 19),
              Text(
                'Выбрать артиста',
                style: type(23, weight: 700, spacing: -.7),
              ),
              const SizedBox(height: 10),
              for (final n in names)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: _portrait(n, null, 44),
                  title: Text(n, style: type(17, weight: 600)),
                  trailing: const Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: dim,
                  ),
                  onTap: () => Navigator.pop(c, n),
                ),
            ],
          ),
        ),
      ),
    );
  }
  if (selected == null || !nav.mounted) return;
  await nav.push(
    MaterialPageRoute<void>(
      builder: (_) => ArtistProfile(selected!, seed: track),
    ),
  );
}

Future<void> openArtist(
  BuildContext context,
  String artist, {
  MusicEntry? entry,
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => ArtistProfile(artist, entry: entry)),
);

Future<void> openTrackAlbum(BuildContext context, Track track) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => _Release(track)),
    );

class _Release extends StatefulWidget {
  const _Release(this.track);
  final Track track;
  @override
  State<_Release> createState() => _ReleaseState();
}

class _ReleaseState extends State<_Release> {
  Future<MusicEntry?> resolve() =>
      MusicEntry.albumOf(widget.track).timeout(const Duration(seconds: 14));
  late Future<MusicEntry?> result = resolve();
  @override
  Widget build(BuildContext context) => FutureBuilder<MusicEntry?>(
    future: result,
    builder: (context, snap) {
      final entry = snap.data;
      if (entry != null) return _EntryView(entry);
      final t = widget.track;
      return Scaffold(
        appBar: AppBar(title: Text('Альбом', style: type(18, weight: 650))),
        body: Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Cover.track(t, size: 168, radius: 20),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    t.title,
                    textAlign: TextAlign.center,
                    style: type(23, weight: 700),
                  ),
                ),
                TextButton(
                  onPressed: () => chooseArtist(context, t),
                  child: Text(t.artist, style: type(16, color: dim)),
                ),
                if (snap.connectionState != ConnectionState.done)
                  const CupertinoActivityIndicator(color: white)
                else ...[
                  Text(
                    snap.hasError
                        ? 'Не удалось загрузить релиз'
                        : 'Источник не указал альбом',
                    style: type(14, color: dim),
                  ),
                  TextButton(
                    onPressed: () => setState(() => result = resolve()),
                    child: Text('Повторить поиск', style: type(15)),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _portrait(String name, String? art, double size) {
  final fallback = Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff424247), Color(0xff101011)],
      ),
    ),
    child: Text(
      name.isEmpty ? '♪' : name.characters.first.toUpperCase(),
      style: type(size * .41, weight: 700),
    ),
  );
  if (art == null || art.isEmpty) return fallback;
  return ClipOval(
    child: Image.network(
      art,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    ),
  );
}

class ArtistLikes extends ChangeNotifier {
  static final instance = ArtistLikes();
  final records = <String, Map<String, String>>{};
  Future<void>? pending;
  Future<void> load() => pending ??= _read();
  Future<void> _read() async {
    final raw = await Store.read('artist_likes');
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        if (item['name'] is String && item.values.every((v) => v is String))
          records[item['name'].toString().toLowerCase()] =
              Map<String, String>.from(item);
      }
      notifyListeners();
    }
  }

  Future<void> toggle(String name, String? art, MusicEntry? entry) async {
    await load();
    final key = name.toLowerCase();
    if (records.remove(key) == null)
      records[key] = {
        'name': name,
        if (art != null) 'art': art,
        if (entry != null) ...{'id': entry.id, 'source': entry.source.name},
      };
    notifyListeners();
    await Store.write('artist_likes', records.values.toList());
  }
}

class _FavoriteArtists extends StatefulWidget {
  const _FavoriteArtists();
  @override
  State<_FavoriteArtists> createState() => _FavoriteArtistsState();
}

class _FavoriteArtistsState extends State<_FavoriteArtists> {
  @override
  void initState() {
    super.initState();
    ArtistLikes.instance.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ArtistLikes.instance,
    builder: (context, _) {
      final entries = ArtistLikes.instance.records.values
          .toList()
          .reversed
          .toList();
      if (entries.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Section('Любимые артисты'),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: entries.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final r = entries[i];
                final name = r['name']!;
                return InkWell(
                  onTap: () => openArtist(
                    context,
                    name,
                    entry: r['id'] == null
                        ? null
                        : MusicEntry(
                            Source.values.asNameMap()[r['source']] ??
                                Source.youtube,
                            Category.artists,
                            r['id']!,
                            name,
                            '',
                            r['art'],
                          ),
                  ),
                  child: SizedBox(
                    width: 86,
                    child: Column(
                      children: [
                        _portrait(name, r['art'], 76),
                        const SizedBox(height: 7),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(13, weight: 600),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

class ArtistProfile extends StatefulWidget {
  const ArtistProfile(this.name, {super.key, this.seed, this.entry});
  final String name;
  final Track? seed;
  final MusicEntry? entry;
  @override
  State<ArtistProfile> createState() => _ArtistProfileState();
}

class _ArtistProfileState extends State<ArtistProfile> {
  final entries = <Source, MusicEntry>{};
  final popular = <Source, List<Track>>{};
  final releases = <Source, List<MusicEntry>>{};
  int pending = 0;
  int revision = 0;
  String? spotify;
  int? followers;
  String get name => widget.name;
  String get normalized => name.trim().toLowerCase();
  MusicEntry? get primary =>
      entries[widget.entry?.source] ??
      entries[Source.youtube] ??
      entries[Source.soundcloud];
  String? get art =>
      primary?.art ??
      entries.values.map((e) => e.art).whereType<String>().firstOrNull;
  @override
  void initState() {
    super.initState();
    ArtistLikes.instance.load();
    reload();
  }

  void reload() {
    final version = ++revision;
    final entry = widget.entry;
    if (entry != null) entries[entry.source] = entry;
    final ref = widget.seed?.credits[name];
    if (ref != null) {
      final src = ref.startsWith('sc:') ? Source.soundcloud : Source.youtube;
      entries[src] = MusicEntry(
        src,
        Category.artists,
        ref.substring(3),
        name,
        '',
        null,
      );
    }
    final sources = Source.available
        .where((s) => s == Source.youtube || s == Source.soundcloud)
        .toList();
    pending = sources.length * 2;
    for (final source in sources) {
      run(version, () => loadTracks(source, version));
      run(version, () async {
        final list = await MusicEntry.find(
          name,
          source,
          Category.albums,
        ).timeout(const Duration(seconds: 10));
        if (version != revision) return;
        releases[source] = list
            .where(
              (m) => m.by
                  .toLowerCase()
                  .split(RegExp(r', | & | и | feat\. '))
                  .contains(normalized),
            )
            .toList();
      });
    }
    unawaited(loadStats(version));
  }

  Future<void> loadStats(int version) async {
    try {
      final accounts = Accounts.instance;
      if (!accounts.connected(Service.spotify)) await accounts.load();
      final result = await accounts
          .artistStats(name)
          .timeout(const Duration(seconds: 6));
      if (mounted && version == revision && result != null)
        setState(() {
          spotify = result.id;
          followers = result.followers;
        });
    } catch (_) {}
  }

  Future<void> run(int version, Future<void> Function() task) async {
    try {
      await task();
    } catch (_) {
    } finally {
      if (mounted && version == revision) setState(() => pending--);
    }
  }

  Future<void> loadTracks(Source src, int version) async {
    var entry = entries[src];
    if (entry == null || entry.art == null || entry.note.isEmpty) {
      try {
        final list = await MusicEntry.find(
          name,
          src,
          Category.artists,
        ).timeout(const Duration(seconds: 8));
        if (!mounted || version != revision) return;
        final id = entry?.id;
        entry =
            list
                .where(
                  (m) => id != null
                      ? m.id == id
                      : m.name.trim().toLowerCase() == normalized,
                )
                .firstOrNull ??
            entry;
      } catch (_) {}
    }
    if (!mounted || version != revision) return;
    List<Track> tracks = [];
    if (entry != null) {
      setState(() => entries[src] = entry!);
      try {
        tracks = await entry.featured().timeout(const Duration(seconds: 9));
      } catch (_) {}
    }
    if (tracks.isEmpty && mounted && version == revision) {
      final list = await Streaming.search(
        name,
        src,
      ).timeout(const Duration(seconds: 10));
      tracks = list
          .where(
            (t) => artistNames(t).any((a) => a.toLowerCase() == normalized),
          )
          .toList();
    }
    if (version == revision)
      popular[src] = tracks.where((t) => !t.locked).toList();
  }

  Future<void> external(bool yt) async {
    final id = entries[Source.youtube]?.id;
    final query = Uri.encodeComponent(name);
    final url = yt
        ? (id != null
              ? 'https://music.youtube.com/channel/$id'
              : 'https://music.youtube.com/search?q=$query')
        : (spotify != null
              ? 'https://open.spotify.com/artist/$spotify'
              : 'https://open.spotify.com/search/$query/artists');
    try {
      await const MethodChannel('muse/share').invokeMethod('artistLink', url);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Ссылка скопирована')));
    }
  }

  List<Track> merge(Iterable<Track> tracks) {
    final seen = <String>{};
    return tracks.where((t) => !t.locked && seen.add(songKey(t))).toList();
  }

  Future<void> allTracks(List<Track> featured) async {
    final artists = entries.values.toList();
    final results = Future.wait(
      artists.map((a) async {
        try {
          return await a.tracks();
        } catch (_) {
          return <Track>[];
        }
      }),
    ).then((lists) => merge([...featured, ...lists.expand((v) => v)]));
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FutureBuilder<List<Track>>(
          future: results,
          builder: (c, s) {
            if (s.connectionState != ConnectionState.done)
              return Scaffold(
                appBar: AppBar(),
                body: const Center(
                  child: CupertinoActivityIndicator(color: white),
                ),
              );
            return _PlaylistPage(
              Playlist(name, 'Все треки', s.data ?? featured),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final ordered = [
      if (widget.entry != null) widget.entry!.source,
      Source.youtube,
      Source.soundcloud,
    ].toSet();
    final tracks = merge([
      for (final src in ordered) ...?popular[src],
      if (widget.seed != null) widget.seed!,
      ...player.likedTracks.where(
        (t) => artistNames(t).any((n) => n.toLowerCase() == normalized),
      ),
    ]);
    final seen = <String>{};
    final albums = [
      for (final src in ordered)
        for (final m in releases[src] ?? const <MusicEntry>[])
          if (seen.add(m.name.toLowerCase())) m,
    ];
    final likes = ArtistLikes.instance;
    Widget link(bool yt) {
      final stat = yt
          ? entries[Source.youtube]?.note
          : (followers == null ? null : '$followers подписч.');
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => external(yt),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xff121212),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        yt ? 'YouTube' : 'Spotify',
                        style: type(15, weight: 650),
                      ),
                    ),
                    const Icon(
                      CupertinoIcons.arrow_up_right,
                      size: 15,
                      color: dim,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  stat?.isNotEmpty == true
                      ? stat!
                      : ((yt ? entries[Source.youtube]?.id : spotify) == null
                            ? 'Найти артиста'
                            : 'Открыть профиль'),
                  style: type(12, color: dim),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: ink,
      body: SafeArea(
        child: RefreshIndicator(
          color: ink,
          backgroundColor: white,
          onRefresh: () async {
            setState(reload);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 36),
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Назад',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(CupertinoIcons.chevron_left, color: white),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        'АРТИСТ',
                        style: type(11, spacing: 2.5, weight: 650, color: dim),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: likes,
                    builder: (_, __) {
                      final liked = likes.records.containsKey(normalized);
                      return IconButton(
                        tooltip: liked ? 'Убрать из любимых' : 'Любимый артист',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          likes.toggle(name, art, primary);
                        },
                        icon: HeartMark(on: liked, size: 25),
                      );
                    },
                  ),
                ],
              ),
              Center(child: _portrait(name, art, 138)),
              const SizedBox(height: 15),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  name,
                  textAlign: TextAlign.center,
                  style: type(31, weight: 750, spacing: -1),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (entries[Source.soundcloud]?.note.isNotEmpty == true)
                Center(
                  child: Text(
                    'SoundCloud · ${entries[Source.soundcloud]!.note}',
                    style: type(12, color: dim),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Row(
                  children: [
                    link(false),
                    const SizedBox(width: 10),
                    link(true),
                  ],
                ),
              ),
              if (pending > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: CupertinoActivityIndicator(radius: 8, color: dim),
                ),
              if (tracks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          popular.values.any((s) => s.isNotEmpty)
                              ? 'Популярные'
                              : 'Треки',
                          style: type(21, weight: 700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => allTracks(tracks),
                        child: Text(
                          'Все треки  ›',
                          style: type(14, color: dim, weight: 550),
                        ),
                      ),
                    ],
                  ),
                ),
                for (final t in tracks.take(5)) TrackRow(t, queue: tracks),
              ],
              if (albums.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
                  child: Text('Альбомы', style: type(21, weight: 700)),
                ),
                SizedBox(
                  height: 208,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    scrollDirection: Axis.horizontal,
                    itemCount: albums.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (c, i) {
                      final m = albums[i];
                      return InkWell(
                        onTap: () => openMusicEntry(context, m),
                        child: SizedBox(
                          width: 138,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Cover(
                                CoverStyle.vinyl,
                                art: m.art,
                                seed: m.id.hashCode,
                                size: 138,
                                radius: 14,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                m.name,
                                style: type(14, weight: 600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                m.note.isEmpty ? m.source.label : m.note,
                                style: type(12, color: dim),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (pending == 0 && tracks.isEmpty && albums.isEmpty)
                TextButton(
                  onPressed: () => setState(reload),
                  child: Text('Обновить профиль', style: type(14, color: dim)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
