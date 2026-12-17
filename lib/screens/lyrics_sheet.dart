import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data.dart';
import '../lyrics.dart';
import '../translation.dart';
import '../motion.dart';
import '../player.dart';
import '../theme.dart';

class LyricsPane extends StatefulWidget {
  const LyricsPane({
    super.key,
    this.lookup = LyricsSource.find,
    this.translate = LyricTranslation.translate,
  });
  final Future<Lyrics?> Function(Track) lookup;
  final TranslateLines translate;
  @override
  State<LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends State<LyricsPane> {
  int? id;
  Future<Lyrics?>? pending;
  @override
  Widget build(BuildContext context) {
    final track = PlayerScope.of(context).current;
    if (track.id != id) {
      id = track.id;
      pending = widget.lookup(track);
    }
    return FutureBuilder<Lyrics?>(
      key: ValueKey(track.id),
      future: pending,
      builder: (context, snap) {
        final lyrics = snap.data;
        if (lyrics != null && lyrics.lines.isNotEmpty)
          return _Words(lyrics, widget.translate);
        final busy = snap.connectionState != ConnectionState.done;
        return Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  CupertinoActivityIndicator(color: white)
                else
                  MIcon(CupertinoIcons.quote_bubble, color: faint, size: 36),
                const SizedBox(height: 14),
                Text(
                  busy
                      ? 'Ищу текст…'
                      : snap.hasError
                      ? 'Не удалось загрузить текст'
                      : 'Для этого трека нет текста',
                  textAlign: TextAlign.center,
                  style: type(17, weight: 600, color: dim),
                ),
                if (!busy)
                  TextButton(
                    onPressed: () => setState(() {
                      LyricsSource.invalidate(track);
                      pending = widget.lookup(track);
                    }),
                    child: Text(
                      'Повторить поиск',
                      style: type(15, weight: 600),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The line being sung, its words filling with light letter by letter as
/// they are sung.
class SungLine extends StatelessWidget {
  const SungLine(this.pieces, this.style, {super.key});
  final List<Word> pieces;
  final TextStyle style;

  /// The pieces grouped into whole words, so a line never breaks inside one.
  static List<List<Word>> words(List<Word> pieces) {
    final out = <List<Word>>[[]];
    for (final p in pieces) {
      out.last.add(p);
      if (p.text.endsWith(' ') || p.text.endsWith('\u00a0')) out.add([]);
    }
    return [
      for (final w in out)
        if (w.isNotEmpty) w,
    ];
  }

  /// How much of [word] has been sung at [at], from 0 to 1, weighed by
  /// letters so a long syllable fills for longer.
  static double sung(List<Word> word, Duration at) {
    var total = 0, done = 0.0;
    for (final p in word) {
      final n = p.text.trim().length.clamp(1, 99);
      total += n;
      final span = (p.end - p.at).inMicroseconds;
      final t = span <= 0
          ? (at >= p.at ? 1.0 : 0.0)
          : ((at - p.at).inMicroseconds / span).clamp(0.0, 1.0);
      done += n * t;
    }
    return total == 0 ? 0 : done / total;
  }

  @override
  Widget build(BuildContext context) {
    final grouped = words(pieces);
    final dimmed = style.color?.withValues(alpha: .34) ?? tone(0.34);
    return Tick(
      every: const Duration(milliseconds: 16),
      builder: (_, player) {
        final at =
            player.position + LyricsPrefs.instance.shiftOf(player.current);
        return Text.rich(
          TextSpan(
            children: [
              for (final w in grouped)
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: _Fill(
                    text: w.map((p) => p.text).join(),
                    style: style,
                    dimmed: dimmed,
                    done: sung(w, at),
                  ),
                ),
            ],
          ),
          style: style,
        );
      },
    );
  }
}

class _Fill extends StatelessWidget {
  const _Fill({
    required this.text,
    required this.style,
    required this.dimmed,
    required this.done,
  });
  final String text;
  final TextStyle style;
  final Color dimmed;
  final double done;

  @override
  Widget build(BuildContext context) {
    final lit = style.color ?? white;
    final child = Text(text, style: style.copyWith(color: lit));
    if (done >= 1) {
      return Transform.translate(offset: const Offset(0, -1.5), child: child);
    }
    // A soft edge, a few letters wide, runs through the word.
    const edge = .14;
    final at = -edge + done * (1 + 2 * edge);
    return Transform.translate(
      offset: Offset(0, -1.5 * done),
      child: ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (r) => LinearGradient(
          colors: [lit, lit, dimmed, dimmed],
          stops: [
            0,
            (at - edge / 2).clamp(0.0, 1.0),
            (at + edge / 2).clamp(0.0, 1.0),
            1,
          ],
        ).createShader(r),
        child: child,
      ),
    );
  }
}

class _Words extends StatefulWidget {
  const _Words(this.lyrics, this.translate);
  final TranslateLines translate;
  final Lyrics lyrics;
  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  String language = 'ru';
  List<String>? translated;
  bool busy = false, failed = false;
  int generation = 0;

  void showOriginal() {
    generation++;
    setState(() {
      busy = false;
      failed = false;
      translated = null;
    });
    recenter();
  }

  void recenter() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) follow(active.value);
    });
  }

  Future<void> request(String target) async {
    final token = ++generation;
    setState(() {
      language = target;
      busy = true;
      failed = false;
      translated = null;
    });
    recenter();
    try {
      final lines = await widget.translate(widget.lyrics, target);
      if (!mounted || token != generation) return;
      if (lines.length != keys.length) throw const FormatException();
      setState(() {
        translated = lines;
        busy = false;
      });
      recenter();
    } catch (_) {
      if (mounted && token == generation)
        setState(() {
          busy = false;
          failed = true;
        });
    }
  }

  Widget controls() {
    final selected = translated != null || busy;
    final same = translated?.every((s) => s.isEmpty) ?? false;
    return SizedBox(
      height: 46,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: true,
                toggled: selected,
                label: 'Перевод',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.selectionClick();
                    if (selected) {
                      showOriginal();
                    } else {
                      request(language);
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: selected ? white : tone(0.09),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: hairline),
                    ),
                    child: Row(
                      children: [
                        if (busy)
                          CupertinoActivityIndicator(color: ink, radius: 7)
                        else
                          MIcon(
                            failed
                                ? CupertinoIcons.refresh
                                : CupertinoIcons.globe,
                            color: selected ? ink : white,
                            size: 16,
                          ),
                        const SizedBox(width: 7),
                        Text(
                          failed
                              ? 'Повторить перевод'
                              : same
                              ? 'Уже на этом языке'
                              : 'Перевод',
                          style: type(
                            13,
                            weight: 650,
                            color: selected ? ink : white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: 'Язык перевода',
                color: tone(0.098),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                onSelected: (code) {
                  if (selected || failed) {
                    request(code);
                  } else {
                    setState(() => language = code);
                  }
                },
                itemBuilder: (_) => [
                  for (final e in LyricTranslation.languages.entries)
                    PopupMenuItem(
                      value: e.key,
                      child: Row(
                        children: [
                          Expanded(child: Text(e.value, style: type(15))),
                          if (language == e.key)
                            MIcon(
                              CupertinoIcons.checkmark,
                              size: 17,
                              color: white,
                            ),
                        ],
                      ),
                    ),
                ],
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: shade(0.251)),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Text(
                        language.toUpperCase(),
                        style: type(12, weight: 650),
                      ),
                      const SizedBox(width: 6),
                      MIcon(CupertinoIcons.chevron_down, color: dim, size: 12),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  late final keys = [for (final _ in widget.lyrics.lines) GlobalKey()];
  final active = ValueNotifier<int>(-1);
  Timer? resume;
  bool holding = false;
  int planned = -1;
  @override
  void dispose() {
    resume?.cancel();
    active.dispose();
    super.dispose();
  }

  void follow(int i, {bool immediate = false}) {
    if (i < 0 || holding) return;
    final target = keys[i].currentContext;
    if (target != null)
      Scrollable.ensureVisible(
        target,
        alignment: .41,
        duration: immediate ? Duration.zero : const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
  }

  void sync(Duration position) {
    final i = widget.lyrics.indexAt(position);
    if (i == planned) return;
    planned = i;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || planned != i) return;
      final first = active.value < 0;
      active.value = i;
      follow(i, immediate: first);
    });
  }

  void release() {
    if (!holding) return;
    resume?.cancel();
    resume = Timer(const Duration(seconds: 4), () {
      holding = false;
      follow(active.value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lyrics.lines;
    final timed = widget.lyrics.hasTimedText;
    final p = PlayerScope.of(context);
    return Column(
      children: [
        controls(),
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) {
              final font = (box.maxWidth * .077).clamp(21.0, 30.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (timed)
                    Tick(
                      builder: (_, player) {
                        sync(
                          player.position +
                              LyricsPrefs.instance.shiftOf(player.current),
                        );
                        return const SizedBox.shrink();
                      },
                    ),
                  ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        shade(1),
                        shade(1),
                        Colors.transparent,
                      ],
                      stops: [0, .12, .85, 1],
                    ).createShader(r),
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) {
                        if (n is ScrollStartNotification &&
                            n.dragDetails != null) {
                          holding = true;
                          resume?.cancel();
                        }
                        if (n is ScrollEndNotification) release();
                        return false;
                      },
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          2,
                          box.maxHeight * (timed ? 0.41 : .12),
                          2,
                          box.maxHeight * (timed ? 0.59 : .14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, line) in lines.indexed)
                              GestureDetector(
                                key: keys[i],
                                behavior: HitTestBehavior.opaque,
                                onTap: timed && p.canSeek
                                    ? () {
                                        Haptics.selectionClick();
                                        resume?.cancel();
                                        holding = false;
                                        p.seek(
                                          (line.at.inMilliseconds /
                                                  p.duration.inMilliseconds)
                                              .clamp(0.0, 1.0),
                                        );
                                        follow(i);
                                      }
                                    : null,
                                child: ValueListenableBuilder<int>(
                                  valueListenable: active,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ValueListenableBuilder<int>(
                                        valueListenable: active,
                                        builder: (_, current, _) {
                                          final style = type(
                                            timed ? font : font * .85,
                                            weight: timed ? 750 : 550,
                                            spacing: -.6,
                                            height: 1.2,
                                          );
                                          final pieces = widget.lyrics.wordsOf(
                                            i,
                                          );
                                          if (i == current &&
                                              pieces.isNotEmpty &&
                                              LyricsPrefs.instance.words) {
                                            return SungLine(pieces, style);
                                          }
                                          return Text(
                                            line.text.isEmpty
                                                ? '· · ·'
                                                : line.text,
                                            style: style,
                                          );
                                        },
                                      ),
                                      if (translated != null &&
                                          translated![i].isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 5,
                                          ),
                                          child: Text(
                                            translated![i],
                                            style: type(
                                              font * .68,
                                              color: tone(0.776),
                                              height: 1.28,
                                              weight: 500,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  builder: (_, current, child) {
                                    final lit = i == current || !timed;
                                    return AnimatedOpacity(
                                      opacity: lit
                                          ? 1
                                          : current < 0
                                          ? 0.52
                                          : i < current
                                          ? 0.30
                                          : .48,
                                      duration: const Duration(
                                        milliseconds: 270,
                                      ),
                                      child: AnimatedScale(
                                        scale: lit ? 1 : .94,
                                        alignment: Alignment.centerLeft,
                                        curve: Curves.easeOutCubic,
                                        duration: const Duration(
                                          milliseconds: 350,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 9,
                                          ),
                                          child: child,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
