import 'download_ui.dart';
import 'library.dart';
import '../heart.dart' show HeartPainter;
import '../skin_icons.dart';
import '../player_morph.dart';

import 'package:clock/clock.dart' as timing;

import 'dart:async';
import 'dart:ui' as ui;

import '../lyrics.dart';
import '../translation.dart';

import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../cover.dart';
import '../data.dart';

import '../motion.dart';
import '../orb.dart';
import '../player.dart';

import '../skin.dart';
import '../theme.dart';
import 'actions.dart';
import 'lyrics_sheet.dart';
import '../widgets.dart';

part 'shp.dart';
part 'ambient.dart';
part 'player_modes.dart';

Route<void> nowPlayingRoute() => _PlayerRoute();

class _PlayerRoute extends PageRouteBuilder<void> {
  _PlayerRoute()
    : super(
        transitionDuration: const Duration(milliseconds: 490),
        reverseTransitionDuration: const Duration(milliseconds: 410),
        allowSnapshotting: false,
        pageBuilder: (_, _, _) => const NowPlaying(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation.drive(
            CurveTween(
              curve: const Interval(.04, .94, curve: Curves.easeInOut),
            ),
          ),
          child: child,
        ),
      );

  bool dragging = false;
  double pull = 0;
  void drag(double dy, double height) {
    final a = controller!;
    if (!dragging) {
      if (dy <= 0 ||
          !isCurrent ||
          !a.isCompleted ||
          navigator!.userGestureInProgress) {
        return;
      }
      pull = 0;
      dragging = true;
      navigator!.didStartUserGesture();
    }
    // Undo the easing during a pull so the cover follows the finger.
    pull = (pull + dy / (height * .56)).clamp(0.0, 1.0);
    var lo = 0.0, hi = 1.0;
    for (var i = 0; i < 12; i++) {
      final mid = (lo + hi) / 2;
      if (artworkCurve.transform(mid) < 1 - pull) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    a.value = ((lo + hi) / 2).clamp(.001, .9999);
  }

  void finish(double velocity, {bool cancel = false}) {
    if (!dragging) return;
    dragging = false;
    final nav = navigator!;
    final a = controller!;
    final dismiss =
        !cancel &&
        isCurrent &&
        (velocity > 850 || (velocity > -500 && pull > .32));
    if (dismiss) {
      Haptics.selectionClick();
      nav.pop();
    } else if (isCurrent) {
      a.animateTo(
        1,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    if (!a.isAnimating) {
      nav.didStopUserGesture();
      return;
    }
    void done(AnimationStatus status) {
      if (!status.isAnimating) {
        a.removeStatusListener(done);
        if (nav.mounted) nav.didStopUserGesture();
      }
    }

    a.addStatusListener(done);
  }
}

class NowPlaying extends StatefulWidget {
  const NowPlaying({
    super.key,
    this.lookup = LyricsSource.find,
    this.translate = LyricTranslation.translate,
  });
  final Future<Lyrics?> Function(Track) lookup;
  final TranslateLines translate;

  @override
  State<NowPlaying> createState() => _NowPlayingState();
}

class _NowPlayingState extends State<NowPlaying> with TickerProviderStateMixin {
  bool _lyrics = false;
  late final _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  final _tilt = ValueNotifier(Offset.zero);
  late final _rel = AnimationController.unbounded(vsync: this, value: 0);
  late final _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 28),
  );

  @override
  void dispose() {
    _burst.dispose();
    _drift.dispose();
    _tilt.dispose();
    _rel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final t = player.current;
    final height = MediaQuery.sizeOf(context).height;
    if (player.playing && !_drift.isAnimating) {
      _drift.repeat();
    } else if (!player.playing && _drift.isAnimating) {
      _drift.stop();
    }

    Widget swap(
      Widget child,
      Object key, {
      double shift = 0.22,
      bool expand = false,
      bool pop = false,
    }) => AnimatedSwitcher(
      layoutBuilder: (current, previous) => Stack(
        fit: expand ? StackFit.expand : StackFit.loose,
        alignment: Alignment.center,
        children: [...previous, ?current],
      ),
      duration: Duration(milliseconds: pop ? 600 : 420),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (c, a) {
        final entering = c.key == ValueKey(key);
        final from = Offset((entering ? 1 : -1) * player.direction * shift, 0);
        Widget moved = SlideTransition(
          position: Tween(begin: from, end: Offset.zero).animate(a),
          child: c,
        );
        if (pop) {
          // The artwork also grows into place, like it is being handed over.
          moved = ScaleTransition(
            scale: Tween(begin: 0.86, end: 1.0).animate(a),
            child: moved,
          );
        }
        if (pop) return FadeTransition(opacity: a, child: moved);
        // Keep outgoing letters from sitting on top of the incoming title.
        return FadeTransition(
          opacity: a.drive(CurveTween(curve: const Interval(.46, 1))),
          child: moved,
        );
      },
      child: KeyedSubtree(key: ValueKey(key), child: child),
    );

    final route = ModalRoute.of(context);
    final motion = route is _PlayerRoute ? route : null;
    final look = Skin.i.player;
    final d = look.density;
    final center = look.align == TitleAlign.center;
    final round =
        look.artShape == ArtShape.circle || look.artShape == ArtShape.vinyl;
    final hidden = Skin.i.hiddenButtons;

    Widget artwork(double card) {
      Widget cover = switch (look.artShape) {
        ArtShape.rounded => Cover.track(t, radius: look.artRadius),
        ArtShape.square => Cover.track(t, radius: 0),
        ArtShape.circle => ClipOval(child: Cover.track(t, radius: 0)),
        ArtShape.vinyl => ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Cover.track(t, radius: 0),
              const IgnorePointer(child: CustomPaint(painter: _Grooves())),
            ],
          ),
        ),
      };
      if (round && look.artSpin) {
        cover = AnimatedBuilder(
          animation: _drift,
          builder: (_, child) => Transform.rotate(
            angle:
                _drift.value *
                2 *
                pi *
                (look.artShape == ArtShape.vinyl ? 4 : 1),
            child: child,
          ),
          child: cover,
        );
      }
      if (look.artGlow > 0) {
        cover = DecoratedBox(
          decoration: ShapeDecoration(
            shape: round
                ? const CircleBorder()
                : RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(
                      look.artShape == ArtShape.square
                          ? 0
                          : look.artRadius * Skin.i.coverRadius,
                    ),
                  ),
            shadows: [
              BoxShadow(
                color: accent.withValues(alpha: .55 * look.artGlow),
                blurRadius: 30 + 50 * look.artGlow,
                spreadRadius: 2 * look.artGlow,
              ),
            ],
          ),
          child: cover,
        );
      }
      return cover;
    }

    Widget title() {
      final align = center ? Alignment.center : Alignment.centerLeft;
      final style = type(
        look.titleSize,
        weight: look.titleWeight,
        spacing: -.8 * look.titleSize / 28,
      );
      return Column(
        crossAxisAlignment: center
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          swap(
            Align(
              alignment: align,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => openTrackAlbum(context, t),
                child: look.marquee
                    ? Marquee(t.title, style: style)
                    : Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: center ? TextAlign.center : TextAlign.start,
                        style: style.copyWith(height: 1.1),
                      ),
              ),
            ),
            'title${t.id}',
            shift: 0.1,
          ),
          SizedBox(height: 3 * d),
          swap(
            Align(
              alignment: align,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => chooseArtist(context, t),
                child: Text(
                  player.failed ? player.failure : t.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type(look.artistSize, color: dim),
                ),
              ),
            ),
            'artist${t.id}${player.failed}',
            shift: 0.1,
          ),
        ],
      );
    }

    Widget playButton() => PlayerMorph(
      PlayerPart.play,
      child: _PlayButton(
        style: look.playStyle,
        size: look.playSize,
        playing: player.playing,
        waiting: player.waiting,
        onTap: () {
          Haptics.mediumImpact();
          player.toggle();
        },
      ),
    );

    Widget? stripButton(String id) {
      if (hidden.contains(id)) return null;
      return switch (id) {
        'lyrics' => _Mode(
          _lyrics
              ? CupertinoIcons.quote_bubble_fill
              : CupertinoIcons.quote_bubble,
          _lyrics ? 'Вернуть обложку' : 'Текст песни',
          _lyrics,
          () => setState(() => _lyrics = !_lyrics),
        ),
        'shp' => _Mode(
          CupertinoIcons.photo_on_rectangle,
          'Режим ЩП',
          false,
          () => Navigator.of(context).push(shpRoute()),
        ),
        'silk' => Semantics(
          button: true,
          label: 'Сияние',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Haptics.selectionClick();
              Navigator.push(context, ambientRoute());
            },
            child: SizedBox.square(
              dimension: 48 * look.modeSize,
              child: Center(
                child: SkinGlyph(
                  id: 'silk',
                  original: null,
                  size: 24 * look.modeSize,
                  color: iconPaint('silk', dim),
                  fallback: CustomPaint(
                    painter: SilkIcon(iconPaint('silk', dim)),
                  ),
                ),
              ),
            ),
          ),
        ),
        'sleep' => _Mode(
          CupertinoIcons.moon,
          'Таймер сна',
          player.sleeping,
          () => showSleepTimer(context),
        ),
        'more' => _Mode(
          CupertinoIcons.ellipsis,
          'Ещё',
          false,
          () => showTrackActions(context, t),
        ),
        _ => null,
      };
    }

    final strip = [for (final id in look.strip) ?stripButton(id)];

    return GestureDetector(
      onVerticalDragUpdate: look.swipeDown
          ? (d) => motion?.drag(d.delta.dy, height)
          : null,
      onVerticalDragCancel: look.swipeDown
          ? () => motion?.finish(0, cancel: true)
          : null,
      onVerticalDragEnd: look.swipeDown
          ? (d) => motion?.finish(d.primaryVelocity ?? 0)
          : null,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (look.background != PlayerBg.plain)
              Positioned.fill(
                child: IgnorePointer(
                  child: _Backdrop(look: look, track: t, drift: _drift),
                ),
              ),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 4, 24, 26 * d),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _Bare(
                          CupertinoIcons.chevron_down,
                          'Свернуть плеер',
                          () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Center(
                            child: look.header
                                ? AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 340),
                                    child: Text(
                                      _lyrics
                                          ? 'ТЕКСТ ПЕСНИ'
                                          : look.headerText.isEmpty
                                          ? 'СЕЙЧАС ИГРАЕТ'
                                          : look.headerText.toUpperCase(),
                                      key: ValueKey(
                                        '$_lyrics${look.headerText}',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type(
                                        11,
                                        weight: 600,
                                        color: dim,
                                        spacing: 2,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        if (look.queueButton)
                          _Bare(
                            CupertinoIcons.list_bullet,
                            'Очередь',
                            () => showQueue(context),
                          )
                        else
                          const SizedBox(width: 52),
                      ],
                    ),
                    Expanded(
                      child: _LyricsStage(
                        open: _lyrics,
                        words: LyricsPane(
                          lookup: widget.lookup,
                          translate: widget.translate,
                        ),
                        cover: LayoutBuilder(
                          builder: (context, box) {
                            final side = min(box.maxWidth, box.maxHeight);
                            final card = side * look.artSize;
                            final screen = box.maxWidth;
                            return Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                // The planet sits right behind the cover, so
                                // its rings and moons orbit the artwork.
                                if (look.background == PlayerBg.planet)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: OverflowBox(
                                        maxWidth: screen,
                                        maxHeight: screen * 1.5,
                                        child: Opacity(
                                          opacity: 1 - look.bgDim * .8,
                                          child: const Orb(lively: true),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (look.ring != RingStyle.none)
                                  IgnorePointer(
                                    child: AnimatedBuilder(
                                      animation: _drift,
                                      builder: (_, _) => CustomPaint(
                                        size: Size.square(side),
                                        painter: _DotRing(
                                          _drift.value,
                                          player.playing,
                                          style: look.ring,
                                          color: look.ringAccent
                                              ? accent
                                              : white,
                                          weight: look.ringSize,
                                          gap: card / side,
                                        ),
                                      ),
                                    ),
                                  ),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragStart: (_) {
                                    _rel.stop();
                                    _rel.value = 1;
                                  },
                                  onHorizontalDragUpdate: (d) {
                                    if (!look.artTilt) return;
                                    _tilt.value = Offset(
                                      (_tilt.value.dx + d.delta.dx / card * 1.6)
                                          .clamp(-1.0, 1.0),
                                      (_tilt.value.dy + d.delta.dy / card * 1.6)
                                          .clamp(-1.0, 1.0),
                                    );
                                  },
                                  onHorizontalDragEnd: (d) {
                                    final v = d.velocity.pixelsPerSecond;
                                    if (look.swipeSkip &&
                                        v.dx.abs() > 700 &&
                                        v.dx.abs() > v.dy.abs() * 1.2) {
                                      Haptics.selectionClick();
                                      player.skip(v.dx < 0 ? 1 : -1);
                                    }
                                    _rel.animateWith(
                                      SpringSimulation(spring, 1, 0, 0),
                                    );
                                  },
                                  onDoubleTap: look.doubleTapLike
                                      ? () {
                                          Haptics.mediumImpact();
                                          if (!player.isLiked(t)) {
                                            player.like(t);
                                          }
                                          _burst.forward(from: 0);
                                        }
                                      : null,
                                  child: AnimatedBuilder(
                                    animation: Listenable.merge([
                                      _tilt,
                                      _rel,
                                      _drift,
                                    ]),
                                    builder: (_, child) {
                                      if (!look.artTilt) return child!;
                                      final k = _rel.value;
                                      final sway = player.playing
                                          ? sin(_drift.value * 2 * pi * 6)
                                          : 0.0;
                                      final ry =
                                          _tilt.value.dx * k * 0.5 +
                                          sway * 0.07;
                                      final rx =
                                          -_tilt.value.dy * k * 0.5 +
                                          cos(_drift.value * 2 * pi * 4) *
                                              (player.playing ? 0.04 : 0);
                                      return Transform(
                                        alignment: Alignment.center,
                                        transform: Matrix4.identity()
                                          ..setEntry(3, 2, 0.0011)
                                          ..rotateX(rx)
                                          ..rotateY(ry),
                                        child: child,
                                      );
                                    },
                                    child: SizedBox.square(
                                      dimension: card,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          AnimatedScale(
                                            scale:
                                                player.playing ||
                                                    !look.artBreath
                                                ? 1
                                                : 0.9,
                                            duration: const Duration(
                                              milliseconds: 650,
                                            ),
                                            curve: Curves.easeOutBack,
                                            child: PlayerMorph(
                                              PlayerPart.artwork,
                                              child: swap(
                                                artwork(card),
                                                'cover${t.id}',
                                                expand: true,
                                                pop: true,
                                                shift: 0.4,
                                              ),
                                            ),
                                          ),
                                          IgnorePointer(
                                            child: Center(
                                              child: SizedBox.square(
                                                dimension: card * .36,
                                                child: CustomPaint(
                                                  painter: HeartPainter(
                                                    _burst,
                                                    true,
                                                    burst: true,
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
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        if (center && look.showDownload)
                          DownloadButton([t])
                        else if (center && look.showLike)
                          const SizedBox(width: 48),
                        Expanded(
                          child: PlayerMorph(PlayerPart.label, child: title()),
                        ),
                        if (!center && look.showDownload) DownloadButton([t]),
                        if (look.showLike)
                          LikeButton(t, size: 28)
                        else if (center && look.showDownload)
                          const SizedBox(width: 48),
                      ],
                    ),
                    SizedBox(height: 22 * d),
                    Tick(
                      builder: (context, p) => Column(
                        children: [
                          _Scrubber(
                            progress: p.progress,
                            busy: p.waiting,
                            onSeek: p.canSeek ? p.seek : null,
                          ),
                          if (look.time != TimeMode.hidden) ...[
                            SizedBox(height: 8 * d),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  clock(p.position),
                                  style: type(12, color: dim, tabular: true),
                                ),
                                Text(
                                  !p.canSeek
                                      ? '–:––'
                                      : look.time == TimeMode.total
                                      ? clock(p.duration)
                                      : '-${clock(p.duration - p.position)}',
                                  style: type(12, color: dim, tabular: true),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: 14 * d),
                    _ControlStrip(
                      children: [
                        if (!hidden.contains('shuffle'))
                          _Mode(
                            CupertinoIcons.shuffle,
                            'Перемешать',
                            player.shuffle,
                            player.toggleShuffle,
                          ),
                        if (look.skipButtons)
                          SkipButton(
                            previous: true,
                            size: look.skipSize,
                            onTap: () {
                              Haptics.selectionClick();
                              player.previous();
                            },
                          ),
                        playButton(),
                        if (look.skipButtons)
                          PlayerMorph(
                            PlayerPart.next,
                            child: SkipButton(
                              size: look.skipSize,
                              onTap: () {
                                Haptics.selectionClick();
                                player.skip(1);
                              },
                            ),
                          ),
                        if (!hidden.contains('repeat'))
                          _Mode(
                            CupertinoIcons.repeat,
                            'Повтор',
                            player.repeat,
                            player.toggleRepeat,
                          ),
                      ],
                    ),
                    if (strip.isNotEmpty) ...[
                      SizedBox(height: 14 * d),
                      _ControlStrip(children: strip),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A bare white icon button, no circle behind it.
class _Bare extends StatelessWidget {
  const _Bare(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  static const double size = 24;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Pressable(
      depth: 0.16,
      onTap: onTap,
      child: SizedBox.square(
        dimension: 52,
        child: Center(
          child: MIcon(icon, size: size, color: white),
        ),
      ),
    ),
  );
}

/// Thin progress line. The knob appears under the finger and the line
/// grows a little, like a string being held.
class _Scrubber extends StatefulWidget {
  const _Scrubber({
    required this.progress,
    required this.onSeek,
    this.busy = false,
  });
  final double progress;
  final bool busy;
  final ValueChanged<double>? onSeek;

  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber>
    with SingleTickerProviderStateMixin {
  late final _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  double? _drag;

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (widget.onSeek == null)
        return SizedBox(
          height: 30,
          child: Center(
            child: Divider(
              height: 2,
              thickness: Skin.i.player.scrubWidth,
              color: hairline,
            ),
          ),
        );
      double at(Offset p) => (p.dx / box.maxWidth).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => widget.onSeek?.call(at(d.localPosition)),
        onHorizontalDragStart: (d) {
          Haptics.selectionClick();
          _hold.forward();
          setState(() => _drag = at(d.localPosition));
        },
        onHorizontalDragUpdate: (d) =>
            setState(() => _drag = at(d.localPosition)),
        onHorizontalDragEnd: (_) {
          widget.onSeek?.call(_drag ?? widget.progress);
          _hold.reverse();
          setState(() => _drag = null);
        },
        child: SizedBox(
          height: 30,
          width: double.infinity,
          child: AnimatedBuilder(
            animation: _hold,
            builder: (_, _) => CustomPaint(
              painter: _ScrubPainter(
                (_drag ?? widget.progress).clamp(0.0, 1.0),
                Curves.easeOutBack.transform(_hold.value),
                widget.busy,
                // The wave crawls with the song; Tick rebuilds twice a second.
                (widget.progress * 40) % 1,
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ScrubPainter extends CustomPainter {
  _ScrubPainter(this.value, this.hold, this.busy, this.phase);
  final double value, hold, phase;
  final bool busy;

  @override
  void paint(Canvas canvas, Size size) {
    final look = Skin.i.player;
    final y = size.height / 2;
    final base = look.scrubWidth;
    final w = base + base * hold;
    final x = size.width * value;
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..style = PaintingStyle.stroke;
    final rest = shade(0.251);
    switch (look.scrub) {
      case ScrubStyle.line:
      case ScrubStyle.thick:
        final width = look.scrub == ScrubStyle.thick ? w * 2.2 : w;
        line.strokeWidth = width;
        canvas.drawLine(
          Offset(0, y),
          Offset(size.width, y),
          line..color = rest,
        );
        canvas.drawLine(Offset(0, y), Offset(x, y), line..color = accent);
      case ScrubStyle.pill:
        final h = max(6.0, w * 2);
        final track = RRect.fromLTRBR(
          0,
          y - h / 2,
          size.width,
          y + h / 2,
          Radius.circular(h / 2),
        );
        canvas.drawRRect(track, Paint()..color = rest);
        canvas.save();
        canvas.clipRRect(track);
        canvas.drawRect(
          Rect.fromLTRB(0, y - h / 2, x, y + h / 2),
          Paint()..color = accent,
        );
        canvas.restore();
      case ScrubStyle.wave:
        // A string that ripples where it has been played.
        final path = Path()..moveTo(0, y);
        final amp = 3.0 + base;
        for (var px = 0.0; px <= x; px += 2) {
          path.lineTo(px, y + sin(px / 9 - phase * 2 * pi) * amp);
        }
        canvas.drawLine(
          Offset(x, y),
          Offset(size.width, y),
          line..color = rest,
        );
        canvas.drawPath(path, line..color = accent);
      case ScrubStyle.dots:
        final step = 4 + base * 2.5;
        final r = base * .9 + .6;
        for (var px = r; px < size.width; px += step) {
          canvas.drawCircle(
            Offset(px, y),
            px <= x ? r * (1 + hold * .6) : r * .8,
            Paint()..color = px <= x ? accent : rest,
          );
        }
    }
    final knob = (busy ? 4.0 : 0.0) + 7.0 * hold + (look.knob ? 6.0 : 0.0);
    canvas.drawCircle(Offset(x, y), knob, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_ScrubPainter old) => true;
}

/// The ring behind the artwork: dots, a line, bars or a small orbit, with a
/// wave running round it while the song plays.
class _DotRing extends CustomPainter {
  _DotRing(
    this.t,
    this.playing, {
    this.style = RingStyle.dots,
    this.color,
    this.weight = 1,
    this.gap = .8,
  });
  final double t, weight, gap;
  final bool playing;
  final RingStyle style;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    final paint = Paint()..color = color ?? white;
    double wave(double a) =>
        playing ? sin(a * 3 - t * 2 * pi * 14) * .5 + .5 : 0;
    switch (style) {
      case RingStyle.none:
        return;
      case RingStyle.dots:
        const n = 120;
        for (var i = 0; i < n; i++) {
          final a = i / n * 2 * pi + t * 2 * pi;
          final radius = (0.9 + 0.8 * wave(a) + (playing ? 0 : -0.2)) * weight;
          canvas.drawCircle(c + Offset(cos(a), sin(a)) * r, radius, paint);
        }
      case RingStyle.line:
        final path = Path();
        const n = 240;
        for (var i = 0; i <= n; i++) {
          final a = i / n * 2 * pi;
          final rr = r - 3 + 3 * wave(a + t * 2 * pi) * weight;
          final o = c + Offset(cos(a), sin(a)) * rr;
          i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(
          path,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * weight,
        );
      case RingStyle.bars:
        // Like a spectrum wrapped round the cover.
        const n = 72;
        final inner = max(r * gap + 6, r * .82);
        for (var i = 0; i < n; i++) {
          final a = i / n * 2 * pi + t * 2 * pi;
          final k = playing
              ? (sin(a * 5 + t * 2 * pi * 22) * .5 + .5) *
                    (sin(a * 2 - t * 2 * pi * 9) * .35 + .65)
              : .08;
          final len = 3 + (r - inner) * k;
          final dir = Offset(cos(a), sin(a));
          canvas.drawLine(
            c + dir * inner,
            c + dir * (inner + len),
            paint
              ..strokeWidth = 2.2 * weight
              ..strokeCap = StrokeCap.round,
          );
        }
      case RingStyle.orbit:
        // A thin orbit with two moons running in opposite directions.
        canvas.drawCircle(
          c,
          r - 2,
          Paint()
            ..color = (color ?? white).withValues(alpha: .35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8 * weight,
        );
        for (final (speed, size) in [(3.0, 4.2), (-5.0, 2.6)]) {
          final a = t * 2 * pi * speed;
          canvas.drawCircle(
            c + Offset(cos(a), sin(a)) * (r - 2),
            size * weight,
            paint,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_DotRing old) => true;
}

/// Grooves and a label hole, drawn over a round cover to make a record.
class _Grooves extends CustomPainter {
  const _Grooves();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = const Color(0x33000000);
    for (var k = .42; k < .98; k += .035) {
      canvas.drawCircle(c, r * k, groove);
    }
    // A sheen across the vinyl.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: const [
            Color(0x00FFFFFF),
            Color(0x22FFFFFF),
            Color(0x00FFFFFF),
            Color(0x00FFFFFF),
            Color(0x22FFFFFF),
            Color(0x00FFFFFF),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r * .36,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .012
        ..color = const Color(0x55000000),
    );
    canvas.drawCircle(c, r * .045, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_Grooves old) => false;
}

/// The main button in any of its four looks.
class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.style,
    required this.size,
    required this.playing,
    required this.waiting,
    required this.onTap,
  });
  final PlayStyle style;
  final double size;
  final bool playing, waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (style == PlayStyle.solid) {
      return GlassButton(
        playPause: playing,
        waiting: waiting,
        label: playing ? 'Пауза' : 'Слушать',
        size: size,
        solid: true,
        onTap: onTap,
      );
    }
    final icon = PlayPauseIcon(
      playing: playing,
      waiting: waiting,
      size: size * (style == PlayStyle.bare ? .6 : .43),
      color: style == PlayStyle.outline ? accent : white,
      solid: style == PlayStyle.outline,
    );
    Widget face = SizedBox.square(
      dimension: size,
      child: Center(child: icon),
    );
    switch (style) {
      case PlayStyle.outline:
        face = DecoratedBox(
          decoration: ShapeDecoration(
            shape: Skin.i.buttonBorder(
              size,
              side: BorderSide(color: accent, width: 2),
            ),
          ),
          child: face,
        );
      case PlayStyle.glass:
        face = ClipPath(
          clipper: ShapeBorderClipper(shape: Skin.i.buttonBorder(size)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: shade(.12),
                shape: Skin.i.buttonBorder(
                  size,
                  side: BorderSide(color: shade(.3)),
                ),
              ),
              child: face,
            ),
          ),
        );
      case PlayStyle.solid:
      case PlayStyle.bare:
        break;
    }
    return Semantics(
      button: true,
      label: playing ? 'Пауза' : 'Слушать',
      child: Pressable(depth: .12, onTap: onTap, child: face),
    );
  }
}

/// What lies behind the player: the cover blurred, a glow of the accent,
/// the planet or slow waves.
class _Backdrop extends StatelessWidget {
  const _Backdrop({
    required this.look,
    required this.track,
    required this.drift,
  });
  final PlayerLook look;
  final Track track;
  final Animation<double> drift;

  @override
  Widget build(BuildContext context) {
    final veilColor = ink.withValues(alpha: look.bgDim);
    Widget layer = switch (look.background) {
      PlayerBg.plain => const SizedBox.shrink(),
      PlayerBg.cover => AnimatedSwitcher(
        duration: const Duration(milliseconds: 700),
        child: ImageFiltered(
          key: ValueKey(track.id),
          imageFilter: ui.ImageFilter.blur(
            sigmaX: look.bgBlur,
            sigmaY: look.bgBlur,
            tileMode: TileMode.decal,
          ),
          child: Transform.scale(
            scale: 1.35,
            child: SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox.square(
                  dimension: 400,
                  child: Cover.track(track, radius: 0),
                ),
              ),
            ),
          ),
        ),
      ),
      PlayerBg.glow => AnimatedBuilder(
        animation: drift,
        builder: (_, _) {
          final a = drift.value * 2 * pi;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(sin(a) * .5, -.45 + cos(a * 2) * .1),
                radius: 1.1,
                colors: [
                  accent.withValues(alpha: .55 * (1 - look.bgDim * .7)),
                  accent.withValues(alpha: .12 * (1 - look.bgDim * .7)),
                  accent.withValues(alpha: 0),
                ],
                stops: const [0, .45, 1],
              ),
            ),
          );
        },
      ),
      // Drawn behind the cover itself, see NowPlaying.
      PlayerBg.planet => const SizedBox.shrink(),
      PlayerBg.stripes => AnimatedBuilder(
        animation: drift,
        builder: (_, _) => CustomPaint(
          painter: _Waves(drift.value, white.withValues(alpha: .16)),
        ),
      ),
    };
    final veiled = look.background == PlayerBg.cover;
    return Stack(
      fit: StackFit.expand,
      children: [
        layer,
        if (veiled) ColoredBox(color: veilColor),
        // Fade the bottom into the page so the controls stay readable.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [ink.withValues(alpha: 0), ink.withValues(alpha: .7)],
              stops: const [.5, 1],
            ),
          ),
        ),
      ],
    );
  }
}

class _Waves extends CustomPainter {
  _Waves(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    for (var k = 0; k < 14; k++) {
      final y0 = size.height * (k + .5) / 14;
      final path = Path()..moveTo(0, y0);
      for (var x = 0.0; x <= size.width; x += 6) {
        path.lineTo(
          x,
          y0 +
              sin(x / size.width * 2 * pi * 1.5 + t * 2 * pi * 3 + k * .5) *
                  18 *
                  sin(k / 14 * pi),
        );
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_Waves old) => old.t != t || old.color != color;
}

/// The queue, in a glass sheet that slides over the player.
void showQueue(BuildContext context) {
  showMuseSheet(context, (_) => const _QueueSheet(), scroll: false);
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final h = MediaQuery.sizeOf(context).height;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: h * .68),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          panelHeading(context, 'Очередь', hint: null),
          _QueueRow(player.current),
          Divider(indent: 22, endIndent: 22, height: 26, color: hairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                player.upcoming.length <= 1
                    ? 'Очередь пуста'
                    : 'ДАЛЕЕ    ${player.upcoming.length - 1}',
                style: type(12, weight: 650, spacing: 1.3, color: dim),
              ),
            ),
          ),
          Flexible(
            // Hold a row to move it; swipe it away to drop it. The list
            // starts at the current song.
            child: ReorderableListView(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 14),
              proxyDecorator: (child, _, _) => Material(
                color: ink,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: shade(0.2)),
                ),
                child: child,
              ),
              onReorderItem: (from, to) =>
                  player.moveUpcoming(from + 1, to + 1),
              children: [
                for (final (i, t) in player.upcoming.skip(1).indexed)
                  ReorderableDelayedDragStartListener(
                    key: ValueKey(t.id),
                    index: i,
                    enabled: true,
                    child: Dismissible(
                      key: ValueKey('swipe${t.id}'),
                      direction: t.id == player.current.id
                          ? DismissDirection.none
                          : DismissDirection.endToStart,
                      onDismissed: (_) => player.removeFromQueue(t),
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        child: Text(
                          'Убрать',
                          style: type(14, weight: 600, color: dim),
                        ),
                      ),
                      child: _QueueRow(t),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow(this.track);
  final Track track;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final active = track.id == player.current.id;
    return Pressable(
      depth: 0.02,
      onTap: () {
        Haptics.selectionClick();
        if (!active) player.play(track);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
        child: Row(
          children: [
            Cover.track(
              track,
              size: active ? 60 : 42,
              radius: active ? 14 : 10,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(15, weight: active ? 700 : 500),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(12.5, color: dim),
                  ),
                ],
              ),
            ),
            if (active)
              EqBars(playing: player.playing)
            else
              MIcon(CupertinoIcons.line_horizontal_3, color: faint, size: 19),
          ],
        ),
      ),
    );
  }
}

/// Distribute each row evenly across the available width.
class _ControlStrip extends StatelessWidget {
  _ControlStrip({required this.children}) : assert(children.isNotEmpty);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final child in children)
        Expanded(
          child: Center(
            child: FittedBox(fit: BoxFit.scaleDown, child: child),
          ),
        ),
    ],
  );
}
