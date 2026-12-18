import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../dotify_import.dart';
import '../motion.dart';
import '../player.dart';
import '../playlist_file.dart';
import '../theme.dart';
import '../widgets.dart';
import '../yandex_import.dart';
import 'actions.dart' show showMuseSheet;
import 'import_flow.dart';
import 'library.dart' show Mosaic;
import 'link_import.dart' show ImportRow;

/// Opens a playlist someone shared as a file, and reports where it went.
Future<void> openSharedPlaylist(
  BuildContext context,
  YandexList list, {
  String from = 'Вам поделились',
}) async {
  Haptics.mediumImpact();
  final result = await Navigator.of(context, rootNavigator: true)
      .push<ImportResult>(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 460),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (_, _, _) =>
              SharedPlaylistScreen(list: list, from: from),
          transitionsBuilder: (_, a, _, child) {
            final curve = CurvedAnimation(
              parent: a,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return FadeTransition(
              opacity: curve,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, .08),
                  end: Offset.zero,
                ).animate(curve),
                child: child,
              ),
            );
          },
        ),
      );
  if (result == null || result.count == 0 || !context.mounted) return;
  showImportResult(context, result, none: 'готово');
}

/// Picks a playlist file and opens it: a Muse file or Dotify's.
Future<void> startFileImport(BuildContext context) async {
  final YandexList? list;
  try {
    list = await MuseFile.pick();
  } on DotifyError catch (e) {
    if (context.mounted) showFileTrouble(context, e.message);
    return;
  }
  if (list == null || !context.mounted) return;
  await openSharedPlaylist(context, list, from: fileFrom(list));
}

/// Opens a file another app handed to Muse: `{text}`, `big` or `error`.
Future<void> openIncomingFile(BuildContext context, Object? got) async {
  final YandexList list;
  try {
    list = MuseFile.fromNative(got);
  } on DotifyError catch (e) {
    showFileTrouble(context, e.message);
    return;
  }
  await openSharedPlaylist(context, list, from: fileFrom(list));
}

/// Under the name: a Muse file was shared, a Dotify one was exported.
String fileFrom(YandexList list) =>
    list.tracks.any((r) => r.direct != null) ? 'Вам поделились' : 'Из файла';

void showFileTrouble(BuildContext context, String message) {
  Haptics.selectionClick();
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(message, style: type(14)),
      behavior: SnackBarBehavior.floating,
      backgroundColor: panel,
    ),
  );
}

/// A playlist from a file, shown like one of the listener's own: the
/// cover, the name, the songs, which already play. One tap keeps it as a
/// playlist or puts the songs into Любимое. Songs that cannot play here as
/// they are (the sender's own files, a service this phone has not connected)
/// are found again in Muse's sources while the page is open.
class SharedPlaylistScreen extends StatefulWidget {
  const SharedPlaylistScreen({
    super.key,
    required this.list,
    this.from = 'Вам поделились',
  });
  final YandexList list;

  /// Whose it is, shown under the name.
  final String from;

  @override
  State<SharedPlaylistScreen> createState() => _SharedPlaylistScreenState();
}

class _SharedPlaylistScreenState extends State<SharedPlaylistScreen> {
  late final rows = widget.list.tracks;
  bool searching = false, closed = false;
  int settled = 0, asked = 0;

  List<Track> get found => [for (final r in rows) ?r.match];

  @override
  void initState() {
    super.initState();
    // Copies without the original source, so they are looked for anew.
    final look = <ExternalTrack, ExternalTrack>{};
    for (final r in rows) {
      if (r.direct case final t? when MuseFile.plays(t)) {
        r.match = t;
        r.state = MatchState.found;
      } else {
        look[ExternalTrack(
              id: r.id,
              title: r.title,
              artist: r.artist,
              seconds: r.seconds,
              album: r.album,
              cover: r.cover,
            )] =
            r;
      }
    }
    if (look.isEmpty) return;
    searching = true;
    asked = look.length;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await YandexImport.findAll(
        look.keys.toList(),
        changed: () {
          if (closed) return;
          var done = 0;
          look.forEach((copy, row) {
            row.state = copy.state;
            row.match = copy.match;
            if (copy.state == MatchState.found ||
                copy.state == MatchState.missing) {
              done++;
            }
          });
          if (mounted) setState(() => settled = done);
        },
        stopped: () => closed,
      );
      if (!mounted) return;
      Haptics.lightImpact();
      setState(() => searching = false);
    });
  }

  @override
  void dispose() {
    closed = true;
    super.dispose();
  }

  void keep(int target) {
    final tracks = found;
    if (tracks.isEmpty || searching) return;
    Haptics.mediumImpact();
    final result = applyImportTarget(
      context,
      target,
      widget.list.title,
      tracks,
    );
    Navigator.pop<ImportResult>(context, result);
  }

  void play() {
    final tracks = found;
    if (tracks.isEmpty) return;
    Haptics.mediumImpact();
    PlayerScope.of(context).play(tracks.first, tracks);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.list;
    final tracks = found;
    final side = MediaQuery.sizeOf(context).width * 0.62;
    final minutes = rows.fold<int>(0, (s, r) => s + r.seconds) ~/ 60;
    final missing = rows.where((r) => r.state == MatchState.missing).length;
    final ready = tracks.isNotEmpty && !searching;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 40,
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Semantics(
                  button: true,
                  label: 'Закрыть',
                  child: Pressable(
                    depth: 0.16,
                    onTap: () => Navigator.pop(context),
                    child: SizedBox.square(
                      dimension: 52,
                      child: MIcon(
                        CupertinoIcons.xmark,
                        size: 21,
                        color: white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Reveal(
              index: 0,
              child: Center(child: Mosaic(tracks, size: side, radius: 26)),
            ),
            Reveal(
              index: 1,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
                child: Column(
                  children: [
                    Text(
                      l.title,
                      textAlign: TextAlign.center,
                      style: type(30, weight: 800, spacing: -1),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${widget.from}  ·  ${rows.length} '
                      '${tracksWord(rows.length)}'
                      '${minutes > 0 ? '  ·  $minutes мин' : ''}',
                      textAlign: TextAlign.center,
                      style: type(13.5, color: dim, tabular: true),
                    ),
                  ],
                ),
              ),
            ),
            Reveal(
              index: 2,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 23, 20, 0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 398),
                    child: Row(
                      children: [
                        Expanded(
                          child: _Action(
                            label: 'Добавить плейлист',
                            enabled: ready,
                            onTap: () => keep(targetNew),
                            child: Container(
                              height: 54,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              decoration: BoxDecoration(
                                color: accent,
                                borderRadius: BorderRadius.circular(
                                  Skin.i.radius(30),
                                ),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MIcon(
                                      CupertinoIcons.plus,
                                      size: 21,
                                      color: onAccent,
                                      keepColor: true,
                                    ),
                                    const SizedBox(width: 9),
                                    Text(
                                      'Добавить плейлист',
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
                        _Round(
                          icon: CupertinoIcons.heart,
                          label: 'В Любимое',
                          enabled: ready,
                          onTap: () => keep(targetLiked),
                        ),
                        const SizedBox(width: 10),
                        _Round(
                          icon: CupertinoIcons.play_fill,
                          label: 'Слушать',
                          enabled: tracks.isNotEmpty,
                          onTap: play,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Reveal(
              index: 3,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 6),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: searching
                      ? Column(
                          key: const ValueKey('searching'),
                          children: [
                            Text(
                              'Ищу в источниках Muse · $settled из $asked',
                              textAlign: TextAlign.center,
                              style: type(13, color: dim, tabular: true),
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(
                                  end: asked == 0 ? 0 : settled / asked,
                                ),
                                duration: const Duration(milliseconds: 300),
                                builder: (_, v, _) => LinearProgressIndicator(
                                  value: v,
                                  minHeight: 5,
                                  color: accent,
                                  backgroundColor: shade(.08),
                                ),
                              ),
                            ),
                          ],
                        )
                      : Text(
                          missing == 0
                              ? 'Все песни играют в Muse'
                              : tracks.isEmpty
                              ? 'Ни одна песня не нашлась в источниках Muse'
                              : 'Не нашлось: $missing — их нет в источниках '
                                    'Muse, остальные добавятся',
                          key: ValueKey(missing),
                          textAlign: TextAlign.center,
                          style: type(13, color: dim),
                        ),
                ),
              ),
            ),
            for (final (i, r) in rows.indexed)
              if (r.match case final t?)
                TrackRow(
                  t,
                  key: ObjectKey(r),
                  queue: tracks,
                  index: 4 + (i < 8 ? i : 8),
                )
              else
                Padding(
                  key: ObjectKey(r),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ImportRow(r),
                ),
          ],
        ),
      ),
    );
  }
}

/// A control that dims and stops answering while it cannot be used.
class _Action extends StatelessWidget {
  const _Action({
    required this.label,
    required this.enabled,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: label,
    child: ExcludeSemantics(
      child: IgnorePointer(
        ignoring: !enabled,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: enabled ? 1 : .4,
          child: Pressable(depth: .046, onTap: onTap, child: child),
        ),
      ),
    ),
  );
}

class _Round extends StatelessWidget {
  const _Round({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: _Action(
      label: label,
      enabled: enabled,
      onTap: onTap,
      child: Container(
        height: 54,
        width: 54,
        decoration: BoxDecoration(
          color: tone(0.098),
          shape: BoxShape.circle,
          border: Border.all(color: hairline),
        ),
        child: MIcon(icon, size: 23, color: white),
      ),
    ),
  );
}

/// Sends a playlist as a `.muse` file or saves it on the phone.
Future<void> showSharePlaylist(
  BuildContext context,
  String title,
  List<Track> tracks,
) {
  Haptics.selectionClick();
  final own = tracks.where((t) => t.endpoint?.startsWith('local:') == true);
  void done(Object? ok, String saved) {
    if (ok == null || !context.mounted) return;
    if (ok == true && saved.isEmpty) return;
    showFileTrouble(
      context,
      ok == true ? saved : 'Не получилось — попробуйте ещё раз',
    );
  }

  return showMuseSheet(
    context,
    (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Поделиться', style: type(24, weight: 800, spacing: -.6)),
          const SizedBox(height: 4),
          Text(
            '«$title» · ${tracks.length} ${tracksWord(tracks.length)} — '
            'файлом .muse. У друга он откроется прямо в Muse',
            style: type(13.5, color: dim),
          ),
          const SizedBox(height: 18),
          for (final (send, icon, name, hint) in [
            (
              true,
              CupertinoIcons.share,
              'Отправить',
              'В Telegram, почту или куда угодно',
            ),
            (
              false,
              CupertinoIcons.arrow_down_doc,
              'Сохранить в файл',
              'В «Загрузки» или другую папку на телефоне',
            ),
          ])
            ImportOption(
              selected: false,
              radio: false,
              onTap: () async {
                Navigator.pop(sheet);
                if (send) {
                  done(await MuseFile.share(title, tracks), '');
                } else {
                  done(
                    await MuseFile.save(title, tracks),
                    'Сохранено: ${MuseFile.fileName(title)}',
                  );
                }
              },
              leading: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Skin.i.radius(16)),
                  border: Border.all(color: shade(.16)),
                ),
                child: MIcon(icon, size: 23, color: white),
              ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: type(16, weight: 650)),
                  const SizedBox(height: 2),
                  Text(hint, style: type(12.5, color: dim)),
                ],
              ),
            ),
          if (own.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                'Свои файлы (${own.length}) не уходят с телефона: у друга '
                'они найдутся по названию',
                style: type(12.5, color: faint),
              ),
            ),
        ],
      ),
    ),
  );
}
