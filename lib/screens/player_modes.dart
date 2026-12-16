part of 'now_playing.dart';

class _Mode extends StatefulWidget {
  const _Mode(this.icon, this.label, this.on, this.onTap);
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  State<_Mode> createState() => _ModeState();
}

class _ModeState extends State<_Mode> with SingleTickerProviderStateMixin {
  late final ctl = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: arrows ? 540 : 480),
    reverseDuration: Duration(milliseconds: arrows ? 230 : 480),
    value: widget.on ? 1 : 0,
  );
  bool get arrows =>
      widget.icon == CupertinoIcons.shuffle ||
      widget.icon == CupertinoIcons.repeat;
  String get _id => switch (widget.icon) {
    CupertinoIcons.shuffle => 'shuffle',
    CupertinoIcons.repeat => 'repeat',
    CupertinoIcons.moon => 'sleep',
    CupertinoIcons.photo_on_rectangle => 'shp',
    CupertinoIcons.quote_bubble_fill => 'lyrics_fill',
    CupertinoIcons.quote_bubble => 'lyrics',
    _ => 'more',
  };
  bool get pulse =>
      widget.icon == CupertinoIcons.ellipsis ||
      widget.icon == CupertinoIcons.photo_on_rectangle;
  @override
  void didUpdateWidget(_Mode old) {
    super.didUpdateWidget(old);
    if (old.on == widget.on) return;
    if (widget.on) {
      ctl.forward();
    } else {
      ctl.reverse();
    }
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyric =
        widget.icon == CupertinoIcons.quote_bubble ||
        widget.icon == CupertinoIcons.quote_bubble_fill;
    return Semantics(
      label: widget.label,
      button: true,
      toggled: pulse ? null : widget.on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.selectionClick();
          if (pulse) ctl.forward(from: 0);
          widget.onTap();
        },
        child: SizedBox(
          width: 50 * Skin.i.player.modeSize,
          height: 48 * Skin.i.player.modeSize,
          child: Center(
            child: Transform.scale(
              scale: Skin.i.player.modeSize,
              child: RepaintBoundary(
              child: lyric
                  ? AnimatedBuilder(
                      animation: ctl,
                      builder: (_, _) {
                        final v = Curves.easeInOut.transform(ctl.value);
                        return Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            MIcon(
                              CupertinoIcons.quote_bubble,
                              size: 23,
                              color: dim,
                            ),
                            if (v > 0)
                              ClipRect(
                                child: Align(
                                  heightFactor: v,
                                  alignment: Alignment.bottomCenter,
                                  child: MIcon(
                                    CupertinoIcons.quote_bubble_fill,
                                    size: 23,
                                    color: Skin.i.player.modeAccent
                                        ? accent
                                        : white,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    )
                  : replaced(_id)
                  ? AnimatedBuilder(
                      animation: ctl,
                      builder: (_, _) {
                        final v = Curves.easeOutCubic.transform(ctl.value);
                        final on = pulse ? 0.0 : v;
                        final id = _id == 'sleep' && widget.on
                            ? 'sleep_on'
                            : _id;
                        return Transform.scale(
                          scale: pulse ? 1 + .18 * sin(pi * v) : 1,
                          child: SkinGlyph(
                            id: id,
                            original: appIcon(id)!.glyph,
                            size: 24,
                            color: iconPaint(
                              id,
                              Color.lerp(
                                dim,
                                Skin.i.player.modeAccent ? accent : white,
                                pulse ? .0 : on,
                              )!,
                            ),
                          ),
                        );
                      },
                    )
                  : AnimatedBuilder(
                      animation: ctl,
                      builder: (_, _) => SizedBox.square(
                        dimension: (arrows ? 36 : 24) * iconScale(_id),
                        child: FittedBox(
                          child: CustomPaint(
                            size: Size.square(arrows ? 36 : 24),
                            painter: _ModePainter(
                              widget.icon,
                              ctl.value,
                              widget.on,
                              widget.on && Skin.i.player.modeAccent
                                  ? accent
                                  : iconPaint(_id, white),
                            ),
                          ),
                        ),
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModePainter extends CustomPainter {
  _ModePainter(this.icon, this.t, this.on, this.fg);
  final IconData icon;
  final Color fg;
  Color get _dim => fg.withValues(alpha: Skin.i.dimAlpha * fg.a);
  Color _tone(double k) => Color.lerp(ink, fg.withValues(alpha: 1), k)!;
  final double t;
  final bool on;
  @override
  bool shouldRepaint(_ModePainter old) =>
      old.icon != icon || old.t != t || old.on != on || old.fg != fg;
  // The paths and chevrons never move. Reveal the active ink along the
  // shafts, staggering the two strokes instead of turning their tips.
  void _transport(Canvas c, Size size) {
    final shuffle = icon == CupertinoIcons.shuffle;
    final face = Curves.easeOutCubic.transform(t);
    c.save();
    c.translate(size.width / 2 - 12, size.height / 2 - 12);
    final box = Rect.fromCenter(
      center: const Offset(12, 12),
      width: 34,
      height: 34,
    );
    void draw(bool active) {
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.05;
      if (active) {
        c.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(11)),
          Paint()..color = fg,
        );
      }
      void line(
        Path path,
        Offset tip,
        int direction,
        double delay, {
        bool under = false,
      }) {
        final m = path.computeMetrics().first;
        final n = m.length;
        final progress = Curves.easeInOutCubic.transform(
          ((t - delay) / .82).clamp(0.0, 1.0),
        );
        void stroke(double end) {
          if (end <= 0) return;
          if (!under) {
            c.drawPath(m.extractPath(0, end), pen);
            return;
          }
          final mid = n / 2;
          c.drawPath(m.extractPath(0, min(end, mid - 3.05)), pen);
          if (end > mid + 3.05) c.drawPath(m.extractPath(mid + 3.05, end), pen);
        }

        void head() {
          final dx = direction * 3.1;
          c.drawPath(
            Path()
              ..moveTo(tip.dx - dx, tip.dy - 3.1)
              ..lineTo(tip.dx, tip.dy)
              ..lineTo(tip.dx - dx, tip.dy + 3.1),
            pen,
          );
        }

        pen.color = active ? _tone(0.467) : _tone(0.651);
        stroke(n);
        head();
        if (active) {
          pen.color = ink;
          stroke(n * progress);
          pen.color = Color.lerp(
            _tone(0.467),
            ink,
            ((progress - .65) / .35).clamp(0.0, 1.0),
          )!;
          head();
        }
      }

      if (shuffle) {
        line(
          Path()
            ..moveTo(2, 6)
            ..lineTo(4, 6)
            ..cubicTo(10, 6, 14, 18, 20, 18)
            ..lineTo(22, 18),
          const Offset(22, 18),
          1,
          .16,
          under: true,
        );
        line(
          Path()
            ..moveTo(2, 18)
            ..lineTo(4, 18)
            ..cubicTo(10, 18, 14, 6, 20, 6)
            ..lineTo(22, 6),
          const Offset(22, 6),
          1,
          0,
        );
      } else {
        line(
          Path()
            ..moveTo(2.5, 13)
            ..lineTo(2.5, 11)
            ..cubicTo(2.5, 7.5, 4.5, 5.5, 8, 5.5)
            ..lineTo(18.5, 5.5),
          const Offset(18.5, 5.5),
          1,
          0,
        );
        line(
          Path()
            ..moveTo(21.5, 11)
            ..lineTo(21.5, 13)
            ..cubicTo(21.5, 16.5, 19.5, 18.5, 16, 18.5)
            ..lineTo(5.5, 18.5),
          const Offset(5.5, 18.5),
          -1,
          .16,
        );
      }
    }

    if (t < 1) draw(false);
    if (t > 0) {
      c.save();
      c.clipRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: box.center,
            width: 34 * face,
            height: 34 * face,
          ),
          Radius.circular(11 * face),
        ),
      );
      draw(true);
      c.restore();
    }
    c.restore();
  }

  @override
  void paint(Canvas c, Size s) {
    final a = Curves.easeInOutCubic.transform(t);
    final flash = sin(pi * t).clamp(0.0, 1.0);
    final color = Color.lerp(_dim, fg, on ? min(1.0, t * 3) : t)!;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.95
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = color;
    if (icon == CupertinoIcons.shuffle || icon == CupertinoIcons.repeat) {
      _transport(c, s);
    } else if (icon == CupertinoIcons.moon) {
      final moon = Path.combine(
        PathOperation.difference,
        Path()
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9.1)),
        Path()..addOval(
          Rect.fromCircle(center: const Offset(16.6, 7.6), radius: 8.1),
        ),
      );
      c.drawPath(moon, p..strokeWidth = 1.65);
      c.save();
      c.clipRect(Rect.fromLTRB(0, 23 - 23 * a, 24, 24));
      c.drawPath(moon, Paint()..color = fg);
      c.restore();
      if (a > 0) {
        final star = Path()
          ..moveTo(17, 4)
          ..quadraticBezierTo(17.6, 7.4, 21, 8)
          ..quadraticBezierTo(17.6, 8.6, 17, 12)
          ..quadraticBezierTo(16.4, 8.6, 13, 8)
          ..quadraticBezierTo(16.4, 7.4, 17, 4);
        c.drawPath(star, Paint()..color = fg.withValues(alpha: a));
      }
    } else if (icon == CupertinoIcons.photo_on_rectangle) {
      p
        ..color = Color.lerp(_dim, fg, flash)!
        ..strokeWidth = 1.65;
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(2, 4 - 2 * flash, 16, 13),
          const Radius.circular(3),
        ),
        p,
      );
      c.translate(.5 + flash, .5 + flash);
      c.rotate(-.08 * flash);
      final frame = RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 7, 16, 13),
        const Radius.circular(3),
      );
      c.drawRRect(frame, Paint()..color = ink);
      c.drawRRect(frame, p);
      c.drawPath(
        Path()
          ..moveTo(6, 17)
          ..lineTo(10, 13)
          ..lineTo(13, 16)
          ..lineTo(16, 12)
          ..lineTo(20, 16),
        p,
      );
      c.drawCircle(const Offset(10, 10.5), 1, Paint()..color = p.color);
    } else {
      for (int i = 0; i < 3; i++) {
        final v = sin(pi * ((t - .1 * i) / .8).clamp(0.0, 1.0));
        c.drawCircle(
          Offset(4 + 8.0 * i, 12 - 3 * v),
          1.85 + .65 * v,
          Paint()..color = Color.lerp(_dim, fg, v)!,
        );
      }
    }
  }
}

class _LyricsStage extends StatefulWidget {
  const _LyricsStage({
    required this.open,
    required this.cover,
    required this.words,
  });
  final bool open;
  final Widget cover, words;
  @override
  State<_LyricsStage> createState() => _LyricsStageState();
}

class _LyricsStageState extends State<_LyricsStage>
    with SingleTickerProviderStateMixin {
  late final ctl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    reverseDuration: const Duration(milliseconds: 460),
    value: widget.open ? 1 : 0,
  );
  @override
  void didUpdateWidget(_LyricsStage old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) widget.open ? ctl.forward() : ctl.reverse();
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedBuilder(
      animation: ctl,
      builder: (_, _) {
        final raw = ctl.value;
        final v = Curves.easeInOut.transform(raw);
        final words = const Interval(
          .18,
          1,
          curve: Curves.easeOutCubic,
        ).transform(raw);
        final fade =
            1 - const Interval(0, .66, curve: Curves.easeInOut).transform(raw);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (raw < 1)
              IgnorePointer(
                ignoring: widget.open,
                child: HeroMode(
                  enabled: !widget.open,
                  child: Opacity(
                    opacity: fade,
                    child: Transform.translate(
                      offset: Offset(0, -48 * v),
                      child: Transform.scale(
                        scale: 1 - .14 * v,
                        child: ImageFiltered(
                          enabled: raw > 0 && fade > 0,
                          imageFilter: ui.ImageFilter.blur(
                            sigmaX: 9 * v,
                            sigmaY: 9 * v,
                          ),
                          child: RepaintBoundary(child: widget.cover),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (raw > 0 || widget.open)
              IgnorePointer(
                key: const ValueKey("words"),
                ignoring: !widget.open,
                child: Opacity(
                  opacity: words,
                  child: Transform.translate(
                    offset: Offset(0, 42 * (1 - words)),
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (r) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [shade(1), shade(0)],
                        stops: [
                          (v * 1.35 - .35).clamp(0.0, 1.0),
                          (v * 1.35).clamp(0.0, 1.0),
                        ],
                      ).createShader(r),
                      child: widget.words,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
