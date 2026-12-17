import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../art.dart';
import '../cover.dart';
import '../data.dart';
import '../player.dart';
import '../imports.dart';
import '../motion.dart';
import '../playlists.dart';
import '../theme.dart';
import 'actions.dart' show showMuseSheet;
import 'library.dart' show Mosaic, openOwnPlaylist;
import 'link_import.dart' show startYandexImport;

String tracksWord(int n) {
  final ten = n % 10, hundred = n % 100;
  if (ten == 1 && hundred != 11) return 'трек';
  if (ten >= 2 && ten <= 4 && (hundred < 12 || hundred > 14)) return 'трека';
  return 'треков';
}

String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

String _volume(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb >= 10 ? '${mb.round()} МБ' : '${mb.toStringAsFixed(1)} МБ';
}

/// The library banner that starts an import. While files are copied it
/// shows how far along it is.
class ImportBanner extends StatelessWidget {
  const ImportBanner({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Imports.instance,
    builder: (context, _) {
      final im = Imports.instance;
      final r = BorderRadius.circular(Skin.i.radius(26));
      return Semantics(
        button: true,
        label: 'Импорт своих треков',
        excludeSemantics: true,
        child: Pressable(
          depth: .03,
          onTap: im.busy ? () {} : () => chooseImport(context),
          child: Container(
            height: 92,
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(accent.withValues(alpha: .26), ink),
                  Color.alphaBlend(accent.withValues(alpha: .06), ink),
                ],
              ),
              border: Border.all(
                color: accent.withValues(alpha: .34),
                width: .8,
              ),
            ),
            child: ClipRRect(
              borderRadius: r,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _Waveform(accent.withValues(alpha: .13)),
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: .45),
                                  blurRadius: 20,
                                ),
                              ],
                            ),
                            child: im.busy
                                ? Padding(
                                    padding: const EdgeInsets.all(15),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: onAccent,
                                      value: im.total == 0
                                          ? null
                                          : ((im.done + im.percent / 100) /
                                                    im.total)
                                                .clamp(0.0, 1.0),
                                    ),
                                  )
                                : MIcon(
                                    CupertinoIcons.music_note_2,
                                    size: 24,
                                    color: onAccent,
                                  ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  im.busy
                                      ? (im.video
                                            ? 'Вырезаю звук'
                                            : 'Копирую треки')
                                      : 'Импорт своих треков',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(17, weight: 700, spacing: -.3),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  im.busy
                                      ? _progress(im)
                                      : 'Файлы, видео или Яндекс Музыка',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(13, color: dim),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          MIcon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: dim,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Soft bars on the right of the banner, like a quiet spectrum.
class _Waveform extends CustomPainter {
  const _Waveform(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    const bars = 26;
    final left = size.width * .58, right = size.width - 40;
    final step = (right - left) / (bars - 1);
    for (var i = 0; i < bars; i++) {
      final t = i / (bars - 1);
      final h =
          size.height *
          (.12 + .5 * pow(sin(t * pi), 1.4) * (.55 + .45 * sin(i * 1.9).abs()));
      final x = left + i * step;
      final fade = .35 + .65 * sin(t * pi);
      canvas.drawLine(
        Offset(x, size.height / 2 - h / 2),
        Offset(x, size.height / 2 + h / 2),
        paint..color = color.withValues(alpha: color.a * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_Waveform old) => old.color != color;
}

String _progress(Imports im) {
  if (im.total == 0) return 'Открываю файлы…';
  if (!im.video) return '${im.done} из ${im.total}';
  final now = min(im.done + 1, im.total);
  return im.total == 1
      ? '${im.percent}%'
      : 'Видео $now из ${im.total} · ${im.percent}%';
}

/// Asks what to bring in: audio files or the sound of videos.
Future<void> chooseImport(BuildContext context) {
  Haptics.selectionClick();
  return showMuseSheet(
    context,
    (sheet) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Импорт', style: type(24, weight: 800, spacing: -.6)),
          const SizedBox(height: 4),
          Text(
            'Файлы копируются в Muse и играют без сети',
            style: type(13.5, color: dim),
          ),
          const SizedBox(height: 18),
          for (final (kind, icon, title, hint) in [
            (
              0,
              CupertinoIcons.music_note_2,
              'Аудиофайлы',
              'MP3, FLAC, M4A, OGG, Opus, WAV и другие',
            ),
            (
              1,
              CupertinoIcons.film,
              'Звук из видео',
              'MP4, MKV, WebM, MOV — Muse вырежет звуковую дорожку',
            ),
            (
              2,
              CupertinoIcons.link,
              'Из Яндекс Музыки',
              'Плейлист, альбом или трек по ссылке — найдётся в наших источниках',
            ),
          ])
            ImportOption(
              selected: false,
              radio: false,
              onTap: () {
                Navigator.pop(sheet);
                if (kind == 2) {
                  startYandexImport(context);
                } else {
                  startImport(context, video: kind == 1);
                }
              },
              leading: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Skin.i.radius(16)),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: kind == 2
                        ? const [Color(0xffffdb4d), Color(0xffffb300)]
                        : [
                            Color.alphaBlend(
                              accent.withValues(alpha: kind == 1 ? .5 : .9),
                              ink,
                            ),
                            Color.alphaBlend(
                              accent.withValues(alpha: kind == 1 ? .18 : .45),
                              ink,
                            ),
                          ],
                  ),
                ),
                child: MIcon(
                  icon,
                  size: 23,
                  color: switch (kind) {
                    0 => onAccent,
                    1 => white,
                    _ => const Color(0xff1a1a1a),
                  },
                ),
              ),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: type(16, weight: 650)),
                  const SizedBox(height: 2),
                  Text(hint, style: type(12.5, color: dim)),
                ],
              ),
            ),
        ],
      ),
    ),
    scroll: false,
  );
}

/// What the import ended with, for the message under the library.
typedef ImportResult = ({int count, int? playlist, String? name, bool liked});

/// Where imported tracks go: a new playlist, Любимое, nowhere in
/// particular, or the id of one of the listener's playlists.
const targetNew = -1, targetNone = -2, targetLiked = -3;

/// Files the tracks where [choice] says and reports where they went.
ImportResult applyImportTarget(
  BuildContext context,
  int choice,
  String newName,
  List<Track> tracks,
) {
  int? id;
  String? name;
  var liked = false;
  if (tracks.isNotEmpty) {
    if (choice == targetLiked) {
      final player = PlayerScope.of(context);
      // Backwards, so the first track ends up on top like in the source.
      for (final t in tracks.reversed) {
        if (!player.isLiked(t)) player.like(t);
      }
      liked = true;
    } else if (choice == targetNew) {
      name = newName.trim();
      id = Playlists.instance.create(name);
    } else if (choice != targetNone) {
      id = choice;
      name = Playlists.instance.all.where((p) => p.id == id).firstOrNull?.name;
    }
    if (id != null) Playlists.instance.addAll(id, tracks);
  }
  return (
    count: tracks.length,
    playlist: id,
    name: id == null ? null : name,
    liked: liked,
  );
}

/// The message after an import, and the playlist it filled, opened.
void showImportResult(
  BuildContext context,
  ImportResult result, {
  required String none,
}) {
  final added = 'Добавлено ${result.count} ${tracksWord(result.count)}';
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        result.liked
            ? '$added в «Любимое»'
            : result.name == null
            ? '$added · $none'
            : '$added в «${result.name}»',
        style: type(14),
      ),
      behavior: SnackBarBehavior.floating,
      backgroundColor: panel,
    ),
  );
  if (result.playlist case final id?) openOwnPlaylist(context, id);
}

/// The choices for where imported tracks go, as option cards.
List<Widget> importTargets(
  BuildContext context, {
  required int choice,
  required ValueChanged<int> onChoose,
  required TextEditingController listName,
  String? none,
}) {
  final lists = Playlists.instance.all;
  final liked = PlayerScope.of(context).likedTracks.length;
  Widget tile(IconData icon, {bool strong = false, Color? tint}) => Container(
    width: 56,
    height: 56,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(Skin.i.radius(16)),
      gradient: strong || tint != null
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tint ?? accent,
                Color.alphaBlend(ink.withValues(alpha: .35), tint ?? accent),
              ],
            )
          : null,
      border: strong || tint != null ? null : Border.all(color: shade(.16)),
    ),
    child: MIcon(
      icon,
      size: 23,
      color: strong ? onAccent : (tint != null ? Colors.white : dim),
    ),
  );
  Widget text(String title, String hint) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: type(16, weight: 650),
      ),
      const SizedBox(height: 2),
      Text(hint, style: type(13, color: dim)),
    ],
  );
  Widget option(int value, Widget leading, Widget body) => ImportOption(
    selected: choice == value,
    onTap: () {
      Haptics.selectionClick();
      onChoose(value);
    },
    leading: leading,
    body: body,
  );
  return [
    option(
      targetNew,
      tile(CupertinoIcons.plus, strong: true),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Новый плейлист', style: type(16, weight: 650)),
          TextField(
            controller: listName,
            maxLength: 40,
            style: type(14, color: dim),
            cursorColor: accent,
            onTap: () => onChoose(targetNew),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: 'Название',
              hintStyle: type(14, color: faint),
              contentPadding: const EdgeInsets.symmetric(vertical: 5),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: shade(.1)),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: accent),
              ),
            ),
          ),
        ],
      ),
    ),
    option(
      targetLiked,
      tile(CupertinoIcons.heart_fill, tint: const Color(0xffff4d6d)),
      text('Любимое', 'Сейчас там $liked ${tracksWord(liked)}'),
    ),
    if (lists.isNotEmpty)
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 16, 0, 12),
        child: Text(
          'Ваши плейлисты',
          style: type(18, weight: 600, spacing: -.3),
        ),
      ),
    for (final p in lists)
      option(
        p.id,
        Mosaic(p.tracks, size: 56, radius: Skin.i.radius(16)),
        text(p.name, '${p.tracks.length} ${tracksWord(p.tracks.length)}'),
      ),
    if (none != null) ...[
      const SizedBox(height: 6),
      option(
        targetNone,
        tile(CupertinoIcons.tray_arrow_down),
        text('Без плейлиста', none),
      ),
    ],
  ];
}

/// Picks files, lets the user look them over and file them into a
/// playlist, then says what happened.
Future<void> startImport(BuildContext context, {bool video = false}) async {
  Haptics.mediumImpact();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  void say(String text) => messenger?.showSnackBar(
    SnackBar(
      content: Text(text, style: type(14)),
      behavior: SnackBarBehavior.floating,
      backgroundColor: panel,
    ),
  );
  final batch = await Imports.instance.pick(video: video);
  if (batch == null) {
    if (Imports.instance.lastError case final e?) say(e);
    return;
  }
  final result = await navigator.push<ImportResult>(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 460),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => ImportScreen(batch),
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
  if (result == null) return;
  if (result.count == 0) {
    say('Не удалось сохранить файлы');
    return;
  }
  if (context.mounted) {
    showImportResult(context, result, none: 'они в «Скачанном»');
  }
}

Widget importHeading(String title, String subtitle, [String? note]) => Padding(
  padding: const EdgeInsets.only(bottom: 18),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: type(32, weight: 800, spacing: -1)),
      const SizedBox(height: 6),
      Text(subtitle, style: type(14, color: dim)),
      if (note != null) ...[
        const SizedBox(height: 4),
        Text(note, style: type(12.5, color: faint)),
      ],
    ],
  ),
);

/// Two steps: look the files over, then choose where they go.
class ImportScreen extends StatefulWidget {
  const ImportScreen(this.batch, {super.key});
  final ImportBatch batch;

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  int step = 0;
  int choice = targetNew;
  bool saving = false;
  late final titles = [
    for (final d in widget.batch.drafts) TextEditingController(text: d.title),
  ];
  late final artists = [
    for (final d in widget.batch.drafts) TextEditingController(text: d.artist),
  ];
  late final listName = TextEditingController(text: _suggestedName());

  ImportBatch get batch => widget.batch;

  String _suggestedName() {
    final albums = {for (final d in batch.drafts) d.album};
    if (albums.length == 1 && albums.first != null) return albums.first!;
    return 'Мои треки';
  }

  @override
  void dispose() {
    for (final c in [...titles, ...artists, listName]) {
      c.dispose();
    }
    super.dispose();
  }

  void back() {
    if (saving) return;
    Haptics.selectionClick();
    if (step == 1) {
      setState(() => step = 0);
      return;
    }
    Imports.instance.discard(batch);
    Navigator.pop(context);
  }

  void next() {
    if (batch.kept.isEmpty) return;
    Haptics.mediumImpact();
    FocusScope.of(context).unfocus();
    setState(() => step = 1);
  }

  Future<void> finish() async {
    if (saving) return;
    Haptics.mediumImpact();
    FocusScope.of(context).unfocus();
    setState(() => saving = true);
    final tracks = await Imports.instance.commit(batch);
    if (!mounted) return;
    final result = applyImportTarget(
      context,
      choice,
      listName.text.trim().isEmpty ? _suggestedName() : listName.text,
      tracks,
    );
    Navigator.pop<ImportResult>(context, result);
  }

  Future<void> cover(ImportDraft d) async {
    Haptics.selectionClick();
    try {
      if (await Imports.instance.chooseCover(d, batch) && mounted) {
        setState(() {});
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Не удалось открыть картинку')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final kept = batch.kept;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) back();
      },
      child: Scaffold(
        backgroundColor: ink,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 20, 0),
                child: Row(
                  children: [
                    ImportRound(
                      step == 0
                          ? CupertinoIcons.xmark
                          : CupertinoIcons.chevron_left,
                      step == 0 ? 'Отменить импорт' : 'Назад',
                      back,
                    ),
                    const Spacer(),
                    for (var i = 0; i < 2; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.only(left: 6),
                        width: i == step ? 22 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i == step ? accent : shade(.22),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, a) {
                    final forward = child.key == const ValueKey(1);
                    return FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(forward ? .12 : -.12, 0),
                          end: Offset.zero,
                        ).animate(a),
                        child: child,
                      ),
                    );
                  },
                  child: step == 0
                      ? KeyedSubtree(key: const ValueKey(0), child: _review())
                      : KeyedSubtree(key: const ValueKey(1), child: _target()),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(20, 10, 20, bottom + 16),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: hairline, width: .5)),
                ),
                child: ImportButton(
                  label: step == 0
                      ? (kept.isEmpty
                            ? 'Ничего не выбрано'
                            : 'Дальше · ${kept.length} ${tracksWord(kept.length)}')
                      : 'Готово',
                  busy: saving,
                  onTap: kept.isEmpty ? null : (step == 0 ? next : finish),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _review() {
    final kept = batch.kept;
    final seconds = kept.fold<int>(0, (s, d) => s + d.seconds);
    final bytes = kept.fold<int>(0, (s, d) => s + d.bytes);
    return ListView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [
        importHeading(
          'Новые треки',
          '${kept.length} ${tracksWord(kept.length)} · '
              '${(seconds / 60).round()} мин · ${_volume(bytes)}',
          batch.skipped ?? 'Нажмите на обложку, чтобы поменять её',
        ),
        for (final (i, d) in batch.drafts.indexed)
          _DraftCard(
            d,
            titles[i],
            artists[i],
            key: ObjectKey(d),
            onCover: () => cover(d),
            onToggle: () {
              Haptics.selectionClick();
              setState(() => d.keep = !d.keep);
            },
          ),
      ],
    );
  }

  Widget _target() {
    final kept = batch.kept;
    return ListView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [
        importHeading(
          'Куда добавить?',
          '${kept.length} ${tracksWord(kept.length)} из файлов',
        ),
        ImportCoverFan([
          for (final d in kept) (cover: d.cover, style: d.style, seed: d.seed),
        ]),
        const SizedBox(height: 22),
        ...importTargets(
          context,
          choice: choice,
          onChoose: (v) => setState(() => choice = v),
          listName: listName,
          none: 'Треки будут в «Скачанном»',
        ),
      ],
    );
  }
}

/// One file to look over: cover, title, artist, and a way to leave it out.
class _DraftCard extends StatelessWidget {
  const _DraftCard(
    this.draft,
    this.title,
    this.artist, {
    super.key,
    required this.onCover,
    required this.onToggle,
  });
  final ImportDraft draft;
  final TextEditingController title, artist;
  final VoidCallback onCover, onToggle;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final radius = Skin.i.radius(22);
    Widget field(
      TextEditingController c,
      String hint,
      TextStyle style,
      ValueChanged<String> changed,
    ) => TextField(
      controller: c,
      enabled: d.keep,
      maxLength: 120,
      maxLines: 1,
      style: style,
      cursorColor: accent,
      textCapitalization: TextCapitalization.sentences,
      onChanged: changed,
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        hintText: hint,
        hintStyle: style.copyWith(color: faint),
        contentPadding: const EdgeInsets.symmetric(vertical: 5),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: shade(.08)),
        ),
        disabledBorder: InputBorder.none,
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: accent, width: 1.4),
        ),
      ),
    );

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 240),
      opacity: d.keep ? 1 : .42,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
        decoration: BoxDecoration(
          color: shade(.05),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: shade(.09), width: .8),
        ),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Сменить обложку',
              child: Pressable(
                depth: .06,
                onTap: d.keep ? onCover : () {},
                child: SizedBox.square(
                  dimension: 76,
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(Skin.i.radius(15)),
                        child: d.cover != null
                            ? Image.file(
                                File(d.cover!),
                                key: ValueKey(d.cover),
                                width: 76,
                                height: 76,
                                fit: BoxFit.cover,
                                cacheWidth: 240,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) => Cover(
                                  d.style,
                                  seed: d.seed,
                                  size: 76,
                                  radius: 0,
                                ),
                              )
                            : Cover(d.style, seed: d.seed, size: 76, radius: 0),
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: ink.withValues(alpha: .72),
                            shape: BoxShape.circle,
                            border: Border.all(color: shade(.25), width: .7),
                          ),
                          child: MIcon(
                            CupertinoIcons.camera_fill,
                            size: 13,
                            color: white,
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  field(
                    title,
                    'Название',
                    type(16.5, weight: 650, spacing: -.2),
                    (v) => d.title = v,
                  ),
                  field(
                    artist,
                    'Исполнитель',
                    type(14, color: dim),
                    (v) => d.artist = v,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    [
                      ?d.format,
                      if (d.seconds > 0) _clock(d.seconds),
                      if (d.bytes > 0) _volume(d.bytes),
                      if (d.fromVideo) 'из видео',
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(12, weight: 550, color: faint),
                  ),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: d.keep ? 'Не добавлять' : 'Вернуть',
              excludeSemantics: true,
              child: Pressable(
                depth: .1,
                onTap: onToggle,
                child: SizedBox.square(
                  dimension: 40,
                  child: MIcon(
                    d.keep
                        ? CupertinoIcons.xmark
                        : CupertinoIcons.arrow_uturn_left,
                    size: 16,
                    color: dim,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Up to five covers of the chosen files, overlapping like a fanned hand.
/// A cover to show while importing: a file path, a web address, or
/// nothing, then drawn from [style] and [seed].
typedef ImportCover = ({String? cover, CoverStyle style, int seed});

/// A square cover for an import row.
Widget importCover(ImportCover c, double side) {
  final fallback = Cover(c.style, seed: c.seed, size: side, radius: 0);
  final src = c.cover;
  if (src == null) return fallback;
  return Image(
    image: src.startsWith('http')
        ? CachedArt.of(src, side)
        : ResizeImage(FileImage(File(src)), width: 240),
    key: ValueKey(src),
    width: side,
    height: side,
    fit: BoxFit.cover,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => fallback,
  );
}

class ImportCoverFan extends StatelessWidget {
  const ImportCoverFan(this.drafts, {super.key});
  final List<ImportCover> drafts;

  @override
  Widget build(BuildContext context) {
    final shown = drafts.take(5).toList();
    const side = 54.0, step = 38.0;
    return SizedBox(
      height: side + 8,
      child: Stack(
        children: [
          for (final (i, d) in shown.indexed)
            Positioned(
              left: i * step,
              top: 4,
              child: Transform.rotate(
                angle: (i - (shown.length - 1) / 2) * .06,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Skin.i.radius(14)),
                    border: Border.all(color: ink, width: 2.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .3),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Skin.i.radius(12)),
                    child: importCover(d, side),
                  ),
                ),
              ),
            ),
          if (drafts.length > shown.length)
            Positioned(
              left: (shown.length - 1) * step + side + 10,
              top: 4,
              height: side,
              child: Center(
                child: Text(
                  '+${drafts.length - shown.length}',
                  style: type(15, weight: 700, color: dim),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ImportOption extends StatelessWidget {
  const ImportOption({
    super.key,
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.body,
    this.radio = true,
  });
  final bool selected, radio;
  final VoidCallback onTap;
  final Widget leading, body;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Pressable(
      depth: .025,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: .12) : shade(.04),
          borderRadius: BorderRadius.circular(Skin.i.radius(20)),
          border: Border.all(
            color: selected ? accent.withValues(alpha: .75) : shade(.08),
            width: selected ? 1.3 : .8,
          ),
        ),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 14),
            Expanded(child: body),
            const SizedBox(width: 10),
            if (!radio)
              MIcon(CupertinoIcons.chevron_right, size: 15, color: dim)
            else
              AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? accent : Colors.transparent,
                  border: Border.all(
                    color: selected ? accent : shade(.3),
                    width: 2,
                  ),
                ),
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  scale: selected ? 1 : 0,
                  child: MIcon(
                    CupertinoIcons.checkmark_alt,
                    size: 14,
                    color: onAccent,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class ImportRound extends StatelessWidget {
  const ImportRound(this.icon, this.label, this.onTap, {super.key});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Tooltip(
      message: label,
      child: Pressable(
        depth: .1,
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: shade(.07),
            border: Border.all(color: shade(.12), width: .7),
          ),
          child: MIcon(icon, size: 18, color: white),
        ),
      ),
    ),
  );
}

class ImportButton extends StatelessWidget {
  const ImportButton({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      depth: .03,
      onTap: busy ? () {} : (onTap ?? () {}),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: onTap == null ? .4 : 1,
        child: Container(
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(Skin.i.radius(28)),
            boxShadow: [
              BoxShadow(color: accent.withValues(alpha: .18), blurRadius: 26),
            ],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: busy
                ? SizedBox.square(
                    key: const ValueKey('busy'),
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: onAccent,
                    ),
                  )
                : Text(
                    label,
                    key: ValueKey(label),
                    style: type(16, weight: 700, color: onAccent),
                  ),
          ),
        ),
      ),
    ),
  );
}
