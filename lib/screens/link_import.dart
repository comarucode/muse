import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts.dart' show Service;
import '../data.dart';
import '../dotify_import.dart';
import '../motion.dart';
import '../theme.dart';
import '../streaming.dart' show Source, audioInfo;
import '../yandex_import.dart';
import 'import_flow.dart';

/// Opens the link import and reports where the tracks went.
Future<void> startYandexImport(
  BuildContext context, {
  Service? liked,
  YandexList? file,
}) async {
  Haptics.mediumImpact();
  final result = await Navigator.of(context, rootNavigator: true)
      .push<ImportResult>(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 460),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (_, _, _) =>
              YandexImportScreen(liked: liked, file: file),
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

/// Picks a Dotify playlist file, then goes on as the link import does.
Future<void> startDotifyImport(BuildContext context) async {
  final YandexList? list;
  try {
    list = await DotifyFile.pick();
  } on DotifyError catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(e.message)));
    }
    return;
  }
  if (list == null || !context.mounted) return;
  await startYandexImport(context, file: list);
}

/// Three steps: a link, the tracks found for it, where they go.
class YandexImportScreen extends StatefulWidget {
  const YandexImportScreen({super.key, this.liked, this.file});

  /// Opens the account's own liked songs in this service straight away.
  final Service? liked;

  /// A playlist already read from a Dotify file: its tracks are searched
  /// for straight away.
  final YandexList? file;

  @override
  State<YandexImportScreen> createState() => _YandexImportScreenState();
}

class _YandexImportScreenState extends State<YandexImportScreen> {
  int step = 0;
  final link = TextEditingController();
  final listName = TextEditingController();
  String? error;
  bool loading = false, searching = false, closed = false;
  YandexList? list;
  String from = 'Яндекс Музыка';
  int choice = targetNew;

  List<ExternalTrack> get rows => list?.tracks ?? const [];
  List<ExternalTrack> get found => [
    for (final r in rows)
      if (r.match != null) r,
  ];
  List<ExternalTrack> get kept => [
    for (final r in found)
      if (r.keep) r,
  ];
  int get settled => rows
      .where(
        (r) => r.state == MatchState.found || r.state == MatchState.missing,
      )
      .length;

  @override
  void initState() {
    super.initState();
    if (widget.file case final f?) {
      from = 'Dotify';
      WidgetsBinding.instance.addPostFrameCallback((_) => search(f));
      return;
    }
    if (widget.liked case final s?) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => load(YandexLink.liked(s)),
      );
      return;
    }
    // A link already copied is the usual reason to be here.
    Clipboard.getData(Clipboard.kTextPlain).then((data) {
      final text = data?.text ?? '';
      if (mounted && link.text.isEmpty && YandexLink.parse(text) != null) {
        setState(() => link.text = text.trim());
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    closed = true;
    link.dispose();
    listName.dispose();
    super.dispose();
  }

  Future<void> paste() async {
    Haptics.selectionClick();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text case final text? when mounted) {
      setState(() {
        link.text = text.trim();
        error = null;
      });
    }
  }

  Future<void> load([YandexLink? given]) async {
    if (loading) return;
    final parsed = given ?? YandexLink.parse(link.text);
    if (parsed == null) {
      Haptics.selectionClick();
      setState(
        () => error =
            'Нужна ссылка на плейлист, альбом или трек из Яндекс Музыки, '
            'Spotify или ВК',
      );
      return;
    }
    from = parsed.from;
    Haptics.mediumImpact();
    FocusScope.of(context).unfocus();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final opened = await YandexImport.open(parsed);
      if (!mounted) return;
      await search(opened);
    } on YandexError catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = e.message;
        });
      }
    } catch (e) {
      debugPrint('yandex import: $e');
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Не получилось открыть ссылку. Проверьте интернет';
        });
      }
    }
  }

  /// Shows what [opened] holds and finds each of its tracks.
  Future<void> search(YandexList opened) async {
    if (!mounted) return;
    setState(() {
      list = opened;
      listName.text = opened.title;
      step = 1;
      loading = false;
      searching = true;
    });
    await YandexImport.findAll(
      opened.tracks,
      changed: () {
        if (mounted) setState(() {});
      },
      stopped: () => closed || list != opened,
    );
    if (mounted && list == opened) {
      Haptics.lightImpact();
      setState(() => searching = false);
    }
  }

  void back() {
    Haptics.selectionClick();
    if (step == 2) {
      setState(() => step = 1);
    } else if (step == 1 && widget.file == null) {
      // Back to the link: whatever was still being searched stops.
      setState(() {
        list = null;
        searching = false;
        step = 0;
      });
    } else {
      Navigator.pop(context);
    }
  }

  void finish() {
    Haptics.mediumImpact();
    FocusScope.of(context).unfocus();
    final tracks = [for (final r in kept) r.match!];
    final result = applyImportTarget(
      context,
      choice,
      listName.text.trim().isEmpty ? list!.title : listName.text,
      tracks,
    );
    Navigator.pop<ImportResult>(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    // A file has no link step: its first screen is the tracks.
    final first = step == 0 || (step == 1 && widget.file != null);
    final (String label, VoidCallback? onTap) = switch (step) {
      0 => ('Найти треки', loading ? null : load),
      1 when searching => ('Ищу · $settled из ${rows.length}', null),
      1 when kept.isEmpty => (
        found.isEmpty ? 'Ничего не нашлось' : 'Ничего не выбрано',
        null,
      ),
      1 => (
        'Дальше · ${kept.length} ${tracksWord(kept.length)}',
        () {
          Haptics.mediumImpact();
          setState(() => step = 2);
        },
      ),
      _ => ('Готово', finish),
    };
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
                      first
                          ? CupertinoIcons.xmark
                          : CupertinoIcons.chevron_left,
                      first ? 'Закрыть' : 'Назад',
                      back,
                    ),
                    const Spacer(),
                    for (var i = 0; i < 3; i++)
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
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(.1, 0),
                        end: Offset.zero,
                      ).animate(a),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(step),
                    child: switch (step) {
                      0 => _link(),
                      1 => _results(),
                      _ => _target(),
                    },
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(20, 10, 20, bottom + 16),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: hairline, width: .5)),
                ),
                child: ImportButton(label: label, busy: loading, onTap: onTap),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _link() => ListView(
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    children: [
      Container(
        width: 64,
        height: 64,
        margin: const EdgeInsets.only(bottom: 18),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tone(0.098),
          border: Border.all(color: hairline),
        ),
        child: MIcon(CupertinoIcons.link, size: 26, color: white),
      ),
      importHeading(
        'По ссылке',
        'Плейлист, альбом или трек из Яндекс Музыки, Spotify или ВК. '
            'Подключённые Яндекс и ВК отдадут песни сами, остальное Muse '
            'найдёт в своих источниках',
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        decoration: BoxDecoration(
          color: shade(.05),
          borderRadius: BorderRadius.circular(Skin.i.radius(20)),
          border: Border.all(
            color: error == null ? shade(.1) : const Color(0xffff6b6b),
            width: error == null ? .8 : 1.2,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: link,
                style: type(15),
                cursorColor: accent,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => load(),
                onChanged: (_) {
                  if (error != null) setState(() => error = null);
                },
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  hintText: 'music.yandex.ru, open.spotify.com, vk.com…',
                  hintStyle: type(15, color: faint),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              depth: .08,
              onTap: paste,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: shade(.09),
                  borderRadius: BorderRadius.circular(Skin.i.radius(14)),
                ),
                child: Text('Вставить', style: type(13.5, weight: 650)),
              ),
            ),
          ],
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        child: error == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                child: Text(
                  error!,
                  style: type(13, color: const Color(0xffff8a8a)),
                ),
              ),
      ),
      const SizedBox(height: 26),
      for (final (icon, text) in [
        (
          CupertinoIcons.link,
          'В приложении сервиса: «Поделиться» → «Скопировать ссылку»',
        ),
        (
          CupertinoIcons.search,
          'Песни Spotify и неподключённых сервисов ищутся по названию, '
              'артисту и длительности. Похожие версии и каверы не '
              'подставляются',
        ),
        if (!Source.yandexOn || !Source.vkOn)
          (
            CupertinoIcons.antenna_radiowaves_left_right,
            'Подключите ${[if (!Source.yandexOn) 'Яндекс', if (!Source.vkOn) 'ВК'].join(' и ')} '
                'в Настройках → Источники — песни будут играть прямо оттуда, '
                'и закрытые плейлисты откроются',
          ),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MIcon(icon, size: 17, color: faint),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, style: type(13, color: dim)),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _results() {
    final l = list!;
    final total = rows.length;
    final missing = rows.where((r) => r.state == MatchState.missing).length;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Skin.i.radius(18)),
              child: importCover((
                cover: l.cover,
                style: rows.first.style,
                seed: rows.first.seed,
              ), 84),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(22, weight: 800, spacing: -.6),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$from · $total ${tracksWord(total)}',
                    style: type(13, color: dim),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          searching
              ? 'Ищу в источниках · $settled из $total'
              : 'Нашлось ${found.length} из $total'
                    '${missing > 0 ? ' · нажмите, чтобы убрать лишнее' : ''}',
          style: type(13.5, weight: 600, color: searching ? dim : white),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: total == 0 ? 0 : settled / total),
            duration: const Duration(milliseconds: 300),
            builder: (_, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: 5,
              color: accent,
              backgroundColor: shade(.08),
            ),
          ),
        ),
        const SizedBox(height: 16),
        for (final r in rows)
          _Row(
            r,
            key: ObjectKey(r),
            onTap: r.match == null
                ? null
                : () {
                    Haptics.selectionClick();
                    setState(() => r.keep = !r.keep);
                  },
          ),
      ],
    );
  }

  Widget _target() => ListView(
    physics: const BouncingScrollPhysics(),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
    children: [
      importHeading(
        'Куда добавить?',
        '${kept.length} ${tracksWord(kept.length)} из «${list!.title}»',
      ),
      ImportCoverFan([
        for (final r in kept)
          (cover: r.match?.art ?? r.cover, style: r.style, seed: r.seed),
      ]),
      const SizedBox(height: 22),
      ...importTargets(
        context,
        choice: choice,
        onChoose: (v) => setState(() => choice = v),
        listName: listName,
      ),
    ],
  );
}

/// One Yandex track: what it is, and whether Muse found it.
class _Row extends StatelessWidget {
  const _Row(this.row, {super.key, this.onTap});
  final ExternalTrack row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = row;
    final Track? m = r.match;
    final missing = r.state == MatchState.missing;
    final off = missing || (m != null && !r.keep);
    final source = m == null ? '' : audioInfo(m).provider;
    final status = switch (r.state) {
      MatchState.waiting => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(shape: BoxShape.circle, color: shade(.18)),
      ),
      MatchState.searching => SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: dim),
      ),
      MatchState.missing => Text('нет', style: type(12.5, color: faint)),
      MatchState.found => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: r.keep ? accent : Colors.transparent,
          border: Border.all(color: r.keep ? accent : shade(.3), width: 2),
        ),
        child: r.keep
            ? MIcon(CupertinoIcons.checkmark_alt, size: 14, color: onAccent)
            : null,
      ),
    };
    return Semantics(
      button: onTap != null,
      selected: m != null && r.keep,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 240),
          opacity: off ? .42 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(Skin.i.radius(10)),
                  child: importCover((
                    cover: r.cover,
                    style: r.style,
                    seed: r.seed,
                  ), 48),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(15.5, weight: 600, spacing: -.2),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        missing
                            ? '${r.artist} · не нашлось'
                            : m == null
                            ? r.artist
                            : '${r.artist} · $source',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(13, color: dim),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 34,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: KeyedSubtree(
                        key: ValueKey(r.state),
                        child: status,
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
