import 'dart:convert';

import '../heart.dart' show HeartMark;
import '../accounts.dart';

import 'dart:async';

import '../store.dart';
import '../shell.dart' show MiniPlayerIsland;
import '../downloads.dart';
import 'import_flow.dart';
import 'download_ui.dart';

import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cover.dart';
import '../data.dart';
import '../motion.dart';
import '../player.dart';
import '../playlists.dart';
import '../streaming.dart';
import '../taste.dart';
import '../theme.dart';
import '../widgets.dart';
import 'actions.dart';
import 'settings.dart';
import 'shared_playlist.dart' show showSharePlaylist;

part 'artist.dart';

String _tracks(int n) {
  final one = n % 10 == 1 && n % 100 != 11;
  final few = n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 12 || n % 100 > 14);
  return '$n ${one
      ? 'трек'
      : few
      ? 'трека'
      : 'треков'}';
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen(this.catalog, {super.key});
  final Catalog catalog;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _section = 0;

  Catalog get catalog => widget.catalog;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // The counts and the history change without the player changing.
    listenable: Listenable.merge([Playlists.instance, Taste.instance]),
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final player = PlayerScope.of(context);
    // A copy: the queue must not shift under the player when a heart is tapped.
    final liked = [...player.likedTracks];

    Widget list(List<Track> tracks, String empty) => tracks.isEmpty
        ? Padding(
            padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
            child: Text(empty, style: type(15, color: dim)),
          )
        : Column(
            children: [
              for (final (i, t) in tracks.indexed)
                TrackRow(
                  t,
                  key: ValueKey(t.id),
                  queue: tracks,
                  index: min(i, 8),
                ),
            ],
          );

    final Widget body = switch (_section) {
      0 => _Collections(catalog, liked),
      1 => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (Taste.instance.history.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton(
                  onPressed: () async {
                    final sure = await confirm(
                      context,
                      'Стереть историю? Подборки перестанут на неё опираться.',
                      'Стереть',
                    );
                    if (sure) Taste.instance.clear();
                  },
                  child: Text(
                    'Очистить историю',
                    style: type(13, color: faint),
                  ),
                ),
              ),
            ),
          list(Taste.instance.history, 'Здесь будет всё, что вы слушали.'),
        ],
      ),
      3 => ListenableBuilder(
        listenable: Downloads.instance,
        builder: (context, _) {
          final d = Downloads.instance;
          final local = d.saved.values.toList().reversed.toList();
          return Column(
            children: [
              for (final t in [...d.queue.values, ...d.failedTracks.values])
                ListTile(
                  key: ValueKey(t.id),
                  title: Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(15),
                  ),
                  subtitle: Text(d.status(t.id), style: type(13, color: dim)),
                  trailing: DownloadButton([t]),
                ),
              list(local, 'Скачанные треки появятся здесь'),
            ],
          );
        },
      ),
      _ => list(liked, 'Нажмите на сердце у трека, и он появится здесь.'),
    };

    return PageScaffold(
      title: 'Медиатека',
      action: const SettingsButton(),
      children: [
        Reveal(
          index: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(
              '${liked.length} в любимом  ·  '
              'своих плейлистов: ${Playlists.instance.all.length}',
              style: type(13, color: dim),
            ),
          ),
        ),
        Reveal(
          index: 2,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _Tabs(
                  const ['Плейлисты', 'История', 'Любимое', 'Скачанное'],
                  _section,
                  (i) => setState(() => _section = i),
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(a),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(key: ValueKey(_section), child: body),
          ),
        ),
      ],
    );
  }
}

/// Plain text tabs. The selected one is white with a short bar under it.
class _Tabs extends StatelessWidget {
  const _Tabs(this.labels, this.index, this.onChanged);
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, l) in labels.indexed)
        Padding(
          padding: EdgeInsets.only(right: i == labels.length - 1 ? 0 : 22),
          child: Semantics(
            button: true,
            selected: i == index,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Haptics.selectionClick();
                onChanged(i);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 250),
                      style: type(
                        18,
                        weight: i == index ? 700 : 500,
                        spacing: -0.3,
                        color: i == index ? white : faint,
                      ),
                      child: Text(l),
                    ),
                    const SizedBox(height: 5),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutBack,
                      height: 2.5,
                      width: i == index ? 22 : 0,
                      decoration: BoxDecoration(
                        color: white,
                        borderRadius: BorderRadius.all(Radius.circular(2)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// The "Плейлисты" tab: favourites as a fan of covers, then a grid.
class _Collections extends StatelessWidget {
  const _Collections(this.catalog, this.liked);
  final Catalog catalog;
  final List<Track> liked;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final w = (MediaQuery.sizeOf(context).width - 40 - 14) / 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(
        // Full width, so a lone tile sits at the left edge.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Reveal(
            index: 3,
            child: Padding(
              padding: EdgeInsets.only(bottom: 22),
              child: ImportBanner(),
            ),
          ),
          Reveal(
            index: 3,
            child: _LikedCard(
              liked.isEmpty ? catalog.tracks.take(3).toList() : liked,
              count: liked.length,
              onTap: () {
                Haptics.selectionClick();
                if (liked.isNotEmpty) {
                  Navigator.push(
                    context,
                    _playlistRoute(Playlist('Любимое', 'ваше', liked)),
                  );
                }
              },
              onPlay: () {
                Haptics.mediumImpact();
                if (liked.isNotEmpty) player.play(liked.first, liked);
              },
            ),
          ),
          const _FavoriteArtists(),
          const _Section('Ваши плейлисты'),
          ListenableBuilder(
            listenable: Playlists.instance,
            builder: (context, _) => Wrap(
              spacing: 14,
              runSpacing: 22,
              children: [
                _NewTile(w),
                for (final p in Playlists.instance.all)
                  _Tile(
                    Playlist(p.name, 'ты', p.tracks),
                    w,
                    own: p.id,
                    key: ValueKey(p.id),
                  ),
              ],
            ),
          ),
          const _Section('Подборки'),
          Wrap(
            spacing: 14,
            runSpacing: 22,
            children: [
              for (final (i, p) in catalog.playlists.indexed)
                Reveal(index: 4 + i, child: _Tile(p, w)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 30, bottom: 14),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(title, style: type(20, weight: 600, spacing: -0.3)),
    ),
  );
}

/// A playlist in the grid.
class _Tile extends StatelessWidget {
  const _Tile(this.playlist, this.width, {super.key, this.own});
  final Playlist playlist;
  final double width;

  /// Id of the listener's own playlist, if it is one.
  final int? own;

  @override
  Widget build(BuildContext context) {
    final p = playlist;
    return SizedBox(
      width: width,
      child: Pressable(
        depth: 0.04,
        onTap: () {
          Haptics.selectionClick();
          Navigator.push(context, _playlistRoute(p, own));
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Mosaic(p.tracks, size: width, radius: 20),
            const SizedBox(height: 10),
            Text(
              p.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(16, weight: 600, spacing: -0.2),
            ),
            const SizedBox(height: 2),
            Text(
              own != null
                  ? _tracks(p.tracks.length)
                  : '${_tracks(p.tracks.length)}  ·  ${p.author}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(12.5, color: dim),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewTile extends StatelessWidget {
  const _NewTile(this.width);
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Pressable(
      depth: 0.04,
      onTap: () async {
        Haptics.selectionClick();
        final name = await askName(context);
        if (name != null) Playlists.instance.create(name);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: width,
            height: width,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: shade(0.2)),
            ),
            child: MIcon(CupertinoIcons.plus, size: 34, color: white),
          ),
          const SizedBox(height: 10),
          Text('Новый плейлист', style: type(16, weight: 600, spacing: -0.2)),
          const SizedBox(height: 2),
          Text('создать свой', style: type(12.5, color: dim)),
        ],
      ),
    ),
  );
}

/// A square made of the covers of up to four tracks.
class Mosaic extends StatelessWidget {
  const Mosaic(this.tracks, {super.key, required this.size, this.radius = 16});
  final List<Track> tracks;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cell = (size - 3) / 2;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(color: shade(0.122)),
            ),
          ),
          child: ColoredBox(
            color: ink,
            child: tracks.isEmpty
                ? MIcon(
                    CupertinoIcons.music_note_2,
                    size: size * 0.26,
                    color: faint,
                  )
                : tracks.length < 4
                ? Cover.track(tracks.first, size: size, radius: 0)
                : Wrap(
                    spacing: 3,
                    runSpacing: 3,
                    children: [
                      for (var i = 0; i < 4; i++)
                        SizedBox.square(
                          dimension: cell,
                          child: Cover.track(tracks[i], size: cell, radius: 0),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Favourites: three covers fanned out like a hand of cards.
class _LikedCard extends StatelessWidget {
  const _LikedCard(
    this.tracks, {
    required this.count,
    required this.onTap,
    required this.onPlay,
  });
  final List<Track> tracks;
  final int count;
  final VoidCallback onTap, onPlay;

  @override
  Widget build(BuildContext context) {
    final fan = tracks.take(3).toList();
    return Pressable(
      depth: 0.03,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: shade(0.2)),
        ),
        child: SizedBox(
          height: 150,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 18, 0),
            child: Row(
              children: [
                SizedBox(
                  width: MediaQuery.sizeOf(context).width < 360 ? 88 : 120,
                  height: 110,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: 120,
                      height: 110,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (var i = fan.length - 1; i >= 0; i--)
                            Positioned(
                              left: i * 18.0,
                              top: 6 + i * 3.0,
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, 0.002)
                                  ..rotateY(-0.35)
                                  ..rotateZ((i - 1) * 0.08),
                                child: Cover.track(
                                  fan[i],
                                  size: 82,
                                  radius: 14,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Любимое',
                          style: type(24, weight: 700, spacing: -0.6),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        count == 0 ? 'Пока пусто' : _tracks(count),
                        style: type(13, color: dim),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Слушать любимое',
                  child: Pressable(
                    depth: 0.12,
                    onTap: onPlay,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: accent,
                        shape: Skin.i.buttonBorder(46),
                      ),
                      child: SizedBox.square(
                        dimension: 46,
                        child: MIcon(
                          CupertinoIcons.play_fill,
                          size: 20,
                          color: onAccent,
                          keepColor: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens one of the listener's own playlists.
void openOwnPlaylist(BuildContext context, int id) {
  final p = Playlists.instance.all.where((e) => e.id == id).firstOrNull;
  if (p == null) return;
  Navigator.push(context, _playlistRoute(Playlist(p.name, 'ты', p.tracks), id));
}

Route<void> _playlistRoute(Playlist p, [int? own]) => PageRouteBuilder<void>(
  transitionDuration: const Duration(milliseconds: 460),
  reverseTransitionDuration: const Duration(milliseconds: 360),
  pageBuilder: (_, _, _) => own == null
      ? _PlaylistPage(p)
      // The listener's own list can change while it is open.
      : ListenableBuilder(
          listenable: Playlists.instance,
          builder: (_, _) {
            final now = Playlists.instance.all.where((e) => e.id == own);
            return _PlaylistPage(
              now.isEmpty
                  ? p
                  : Playlist(now.first.name, 'ты', [...now.first.tracks]),
              own: own,
            );
          },
        ),
  transitionsBuilder: (_, a, _, child) {
    final c = CurvedAnimation(
      parent: a,
      curve: Curves.easeOutQuart,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: c,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0.12, 0),
          end: Offset.zero,
        ).animate(c),
        child: child,
      ),
    );
  },
);

Future<void> openMusicEntry(BuildContext context, MusicEntry entry) {
  if (entry.artist) return openArtist(context, entry.name, entry: entry);
  return Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => _EntryView(entry)));
}

class _EntryView extends StatefulWidget {
  const _EntryView(this.entry);
  final MusicEntry entry;
  @override
  State<_EntryView> createState() => _EntryViewState();
}

class _EntryViewState extends State<_EntryView> {
  late Future<List<Track>> result = widget.entry.tracks();
  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return FutureBuilder<List<Track>>(
      future: result,
      builder: (context, snapshot) {
        final songs = snapshot.data ?? const <Track>[];
        if (songs.isNotEmpty) {
          return _PlaylistPage(
            Playlist(
              entry.name,
              entry.artist ? 'Автор · ${entry.source.label}' : entry.by,
              songs,
            ),
            entry: entry,
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(entry.name)),
          body: Center(
            child: snapshot.connectionState != ConnectionState.done
                ? const CupertinoActivityIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        snapshot.hasError
                            ? 'Не удалось загрузить треки'
                            : 'Здесь пока нет треков',
                        style: type(16, color: dim),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => result = entry.tracks()),
                        child: Text('Попробовать ещё раз', style: type(15)),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _PlaylistPage extends StatefulWidget {
  const _PlaylistPage(this.playlist, {this.own, this.entry});
  final MusicEntry? entry;
  final Playlist playlist;
  final int? own;

  @override
  State<_PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<_PlaylistPage> {
  final scroll = ScrollController();
  final header = GlobalKey();
  bool showJump = false;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final p = widget.playlist;
    final own = widget.own;
    final entry = widget.entry;
    final origin = own != null
        ? 'own:$own'
        : entry != null
        ? 'entry:${entry.source.name}:${entry.id}'
        : p.title == 'Любимое' && p.author == 'ваше'
        ? 'favorites'
        : 'catalog:${jsonEncode([p.title, p.author])}';
    final extent = max(68.0, MediaQuery.textScalerOf(context).scale(32) + 22);
    final index = player.playlistOrigin == origin
        ? p.tracks.indexWhere((t) => t.id == player.current.id)
        : -1;

    double? trackOffset() {
      final box = header.currentContext?.findRenderObject();
      if (index < 0 || box is! RenderBox || !box.hasSize) return null;
      return box.size.height + index * extent;
    }

    void updateVisibility() {
      if (!mounted || !scroll.hasClients) return;
      final top = trackOffset();
      final position = scroll.position;
      final next =
          top != null &&
          (top + extent <= position.pixels ||
              top >= position.pixels + position.viewportDimension);
      if (next != showJump) setState(() => showJump = next);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => updateVisibility());

    final downloads = Downloads.instance;
    final playable = p.tracks
        .where(
          (t) =>
              !t.locked &&
              (!downloads.offline || downloads.saved.containsKey(t.id)),
        )
        .toList();
    final side = MediaQuery.sizeOf(context).width * 0.62;
    final minutes = p.tracks.fold<int>(0, (s, t) => s + t.seconds) ~/ 60;

    void start(bool shuffle) {
      if (playable.isEmpty) return;
      Haptics.mediumImpact();
      player.shuffle = shuffle;
      player.play(
        shuffle ? playable[Random().nextInt(playable.length)] : playable.first,
        playable,
        Duration.zero,
        false,
        origin,
      );
    }

    return Scaffold(
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: const MiniPlayerIsland(),
      ),
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: (_) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => updateVisibility(),
                );
                return false;
              },
              child: CustomScrollView(
                controller: scroll,
                physics: const BouncingScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      key: header,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Semantics(
                                button: true,
                                label: 'Назад',
                                child: Pressable(
                                  depth: 0.16,
                                  onTap: () => Navigator.pop(context),
                                  child: SizedBox.square(
                                    dimension: 52,
                                    child: MIcon(
                                      CupertinoIcons.chevron_left,
                                      size: 22,
                                      color: white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Flexible(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (p.tracks.isNotEmpty)
                                      Tooltip(
                                        message: 'Поделиться',
                                        excludeFromSemantics: true,
                                        child: Semantics(
                                          button: true,
                                          label: 'Поделиться',
                                          child: Pressable(
                                            depth: 0.16,
                                            onTap: () => showSharePlaylist(
                                              context,
                                              p.title,
                                              p.tracks,
                                            ),
                                            child: SizedBox.square(
                                              dimension: 44,
                                              child: MIcon(
                                                CupertinoIcons.share,
                                                size: 21,
                                                color: dim,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (own != null) ...[
                                      TextButton(
                                        onPressed: () async {
                                          final name = await askName(
                                            context,
                                            p.title,
                                          );
                                          if (name != null) {
                                            Playlists.instance.rename(
                                              own,
                                              name,
                                            );
                                          }
                                        },
                                        child: Text(
                                          'Переименовать',
                                          style: type(14, color: dim),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () async {
                                          final navigator = Navigator.of(
                                            context,
                                          );
                                          final id = own;
                                          final sure = await confirm(
                                            context,
                                            'Удалить плейлист «${p.title}»?',
                                            'Удалить',
                                          );
                                          if (!sure) return;
                                          // Leave first, then remove, so the page does not
                                          // change while it slides away.
                                          navigator.pop();
                                          Playlists.instance.delete(id);
                                        },
                                        child: Text(
                                          'Удалить',
                                          style: type(14, color: dim),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Reveal(
                          index: 0,
                          child: Center(
                            child: entry == null
                                ? Mosaic(p.tracks, size: side, radius: 26)
                                : Cover(
                                    CoverStyle.vinyl,
                                    seed: entry.id.hashCode,
                                    art: entry.art,
                                    size: side,
                                    radius: entry.artist ? side / 2 : 26,
                                  ),
                          ),
                        ),
                        Reveal(
                          index: 1,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
                            child: Column(
                              children: [
                                Text(
                                  p.title,
                                  textAlign: TextAlign.center,
                                  style: type(30, weight: 800, spacing: -1),
                                ),
                                const SizedBox(height: 6),
                                ListenableBuilder(
                                  listenable: downloads,
                                  builder: (context, _) {
                                    final items = p.tracks.where(
                                      (t) => t.live && !t.locked,
                                    );
                                    final busy = items.any(
                                      (t) => downloads.queue.containsKey(t.id),
                                    );
                                    final done = items
                                        .where(
                                          (t) =>
                                              downloads.saved.containsKey(t.id),
                                        )
                                        .length;
                                    final state =
                                        downloads.paused ||
                                            downloads.offline ||
                                            downloads.missing
                                        ? 'Пауза'
                                        : 'Скачивание';
                                    return AnimatedSwitcher(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      child: Text(
                                        busy
                                            ? '$state  ·  $done из ${items.length}'
                                            : '${p.author == 'ты' ? 'Ваш плейлист' : p.author}  ·  '
                                                  '${_tracks(p.tracks.length)}  ·  $minutes мин',
                                        key: ValueKey(busy),
                                        textAlign: TextAlign.center,
                                        style: type(
                                          13.5,
                                          color: dim,
                                          tabular: true,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        Reveal(
                          index: 2,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 23, 20, 20),
                            child: PlaylistControls(
                              tracks: p.tracks,
                              enabled: playable.isNotEmpty,
                              start: start,
                            ),
                          ),
                        ),
                        if (p.tracks.isEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(32, 14, 32, 0),
                            child: Text(
                              'Подержите палец на любом треке и выберите «В плейлист».',
                              textAlign: TextAlign.center,
                              style: type(14.5, color: dim, height: 1.4),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SliverFixedExtentList.builder(
                    itemExtent: extent,
                    itemCount: p.tracks.length,
                    itemBuilder: (context, i) {
                      final t = p.tracks[i];
                      final row = TrackRow(
                        t,
                        queue: playable,
                        playlistOrigin: origin,
                        index: 3 + min(i, 8),
                      );
                      if (own == null)
                        return KeyedSubtree(key: ValueKey(t.id), child: row);
                      return Dismissible(
                        key: ValueKey(t.id),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) => Playlists.instance.flip(own, t),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 24),
                          child: Text(
                            'Убрать',
                            style: type(14, weight: 600, color: dim),
                          ),
                        ),
                        child: row,
                      );
                    },
                  ),
                ],
              ),
            ),
            if (showJump && index >= 0)
              Positioned(
                right: 16,
                bottom: 12,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Skin.i.radius(30)),
                    ),
                  ),
                  icon: const Icon(CupertinoIcons.location, size: 17),
                  label: const Text('Где играет?'),
                  onPressed: () {
                    final top = trackOffset();
                    if (top == null || !scroll.hasClients) return;
                    final pos = scroll.position;
                    scroll.animateTo(
                      (top - (pos.viewportDimension - extent) / 2).clamp(
                        pos.minScrollExtent,
                        pos.maxScrollExtent,
                      ),
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutCubic,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PlaylistControls extends StatelessWidget {
  const PlaylistControls({
    super.key,
    required this.tracks,
    required this.enabled,
    required this.start,
  });
  final List<Track> tracks;
  final bool enabled;
  final ValueChanged<bool> start;

  @override
  Widget build(BuildContext context) {
    Widget control(bool shuffle, Widget child) => Semantics(
      button: true,
      enabled: enabled,
      label: shuffle ? 'Вперемешку' : 'Слушать',
      child: ExcludeSemantics(
        child: IgnorePointer(
          ignoring: !enabled,
          child: Opacity(
            opacity: enabled ? 1 : .4,
            child: Pressable(
              depth: shuffle ? .095 : .046,
              onTap: () => start(shuffle),
              child: child,
            ),
          ),
        ),
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 398),
        child: Row(
          children: [
            Expanded(
              child: control(
                false,
                Container(
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(Skin.i.radius(30)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PlayPauseIcon(
                          playing: false,
                          size: 21,
                          color: onAccent,
                          solid: true,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          'Слушать',
                          style: type(
                            17,
                            weight: 700,
                            spacing: -.45,
                            color: onAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Tooltip(
              message: 'Вперемешку',
              excludeFromSemantics: true,
              child: control(
                true,
                Container(
                  height: 54,
                  width: 54,
                  decoration: BoxDecoration(
                    color: tone(0.098),
                    shape: BoxShape.circle,
                    border: Border.all(color: hairline),
                  ),
                  child: MIcon(CupertinoIcons.shuffle, size: 24, color: white),
                ),
              ),
            ),
            if (tracks.any((t) => t.live && !t.locked)) ...[
              const SizedBox(width: 10),
              DownloadButton(tracks, batch: true, round: true),
            ],
          ],
        ),
      ),
    );
  }
}
