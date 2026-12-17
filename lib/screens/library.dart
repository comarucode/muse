import '../heart.dart' show HeartMark;
import '../accounts.dart';

import 'dart:async';

import '../store.dart';
import '../downloads.dart';
import '../imports.dart';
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
          final local = d.saved.values
              .where((t) => !Imports.isLocal(t))
              .toList()
              .reversed
              .toList();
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
      4 => _MyFiles(list),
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
          // Five tabs do not fit a phone at a readable size: they scroll.
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 6),
            child: _Tabs(
              const [
                'Плейлисты',
                'История',
                'Любимое',
                'Скачанное',
                'Мои файлы',
              ],
              _section,
              (i) => setState(() => _section = i),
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

/// The "Мои файлы" tab: the user's own audio, brought in from the phone.
class _MyFiles extends StatelessWidget {
  const _MyFiles(this.list);
  final Widget Function(List<Track>, String) list;

  Future<void> _import(BuildContext context) async {
    Haptics.mediumImpact();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final said = await Imports.instance.pick();
    if (said == null) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(said, style: type(14)),
        behavior: SnackBarBehavior.floating,
        backgroundColor: panel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Imports.instance, Downloads.instance]),
    builder: (context, _) {
      final imports = Imports.instance;
      final tracks = imports.tracks;
      final player = PlayerScope.of(context);
      final minutes = tracks.fold<int>(0, (s, t) => s + t.seconds) ~/ 60;

      void start(bool shuffle) {
        if (tracks.isEmpty) return;
        Haptics.mediumImpact();
        player.shuffle = shuffle;
        player.play(
          shuffle ? tracks[Random().nextInt(tracks.length)] : tracks.first,
          tracks,
        );
      }

      Widget chip(
        String label,
        IconData icon,
        VoidCallback? onTap, {
        bool strong = false,
      }) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap ?? () {},
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: onTap == null ? .45 : 1,
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: strong ? accent : shade(.08),
                borderRadius: BorderRadius.circular(Skin.i.radius(21)),
                border: strong
                    ? null
                    : Border.all(color: shade(.14), width: .7),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MIcon(icon, size: 18, color: strong ? onAccent : white),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: type(
                      14,
                      weight: 600,
                      color: strong ? onAccent : white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: chip(
                      imports.busy ? 'Копирую…' : 'Добавить файлы',
                      CupertinoIcons.add,
                      imports.busy ? null : () => _import(context),
                      strong: true,
                    ),
                  ),
                ),
                if (tracks.isNotEmpty)
                  for (final (shuffle, label, icon) in [
                    (false, 'Слушать', CupertinoIcons.play_fill),
                    (true, 'Вперемешку', CupertinoIcons.shuffle),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Semantics(
                        button: true,
                        label: label,
                        excludeSemantics: true,
                        child: Tooltip(
                          message: label,
                          child: Pressable(
                            depth: .095,
                            onTap: () => start(shuffle),
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: shade(.08),
                                border: Border.all(
                                  color: shade(.14),
                                  width: .7,
                                ),
                              ),
                              child: MIcon(icon, size: 19, color: white),
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            child: imports.busy
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          imports.total == 0
                              ? 'Открываю файлы…'
                              : 'Копирую ${imports.done} из ${imports.total}',
                          style: type(13, color: dim),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            value: imports.total == 0
                                ? null
                                : imports.done / imports.total,
                            color: accent,
                            backgroundColor: shade(.1),
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          if (tracks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
              child: Text(
                '${tracks.length} ${_plural(tracks.length)}  ·  $minutes мин',
                style: type(13, color: faint),
              ),
            ),
          list(
            tracks,
            'Свои треки с телефона: ${Imports.formats} и другие форматы, '
            'которые понимает система. Они играют без сети и остаются '
            'только на этом устройстве.',
          ),
        ],
      );
    },
  );

  static String _plural(int n) {
    final ten = n % 10, hundred = n % 100;
    if (ten == 1 && hundred != 11) return 'трек';
    if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) return 'трека';
    return 'треков';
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

class _PlaylistPage extends StatelessWidget {
  const _PlaylistPage(this.playlist, {this.own, this.entry});
  final MusicEntry? entry;
  final Playlist playlist;
  final int? own;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final p = playlist;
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
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 40,
          ),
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
                if (own != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () async {
                            final name = await askName(context, p.title);
                            if (name != null) {
                              Playlists.instance.rename(own!, name);
                            }
                          },
                          child: Text(
                            'Переименовать',
                            style: type(14, color: dim),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            final id = own!;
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
                          child: Text('Удалить', style: type(14, color: dim)),
                        ),
                      ],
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
                        seed: entry!.id.hashCode,
                        art: entry!.art,
                        size: side,
                        radius: entry!.artist ? side / 2 : 26,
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
                            .where((t) => downloads.saved.containsKey(t.id))
                            .length;
                        final state =
                            downloads.paused ||
                                downloads.offline ||
                                downloads.missing
                            ? 'Пауза'
                            : 'Скачивание';
                        return AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: Text(
                            busy
                                ? '$state  ·  $done из ${items.length}'
                                : '${p.author == 'ты' ? 'Ваш плейлист' : p.author}  ·  '
                                      '${_tracks(p.tracks.length)}  ·  $minutes мин',
                            key: ValueKey(busy),
                            textAlign: TextAlign.center,
                            style: type(13.5, color: dim, tabular: true),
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
            for (final (i, t) in p.tracks.indexed)
              if (own == null)
                TrackRow(
                  t,
                  key: ValueKey(t.id),
                  queue: p.tracks,
                  index: 3 + min(i, 8),
                )
              else
                // Own playlist: swipe a song out of it.
                Dismissible(
                  key: ValueKey(t.id),
                  direction: DismissDirection.endToStart,
                  onDismissed: (_) => Playlists.instance.flip(own!, t),
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: Text(
                      'Убрать',
                      style: type(14, weight: 600, color: dim),
                    ),
                  ),
                  child: TrackRow(t, queue: playable, index: 3 + min(i, 8)),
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
