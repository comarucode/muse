import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'player.dart';
import 'skin_icons.dart';
import 'theme.dart';

const spring = SpringDescription(mass: 1, stiffness: 320, damping: 20);

/// Rebuilds [builder] on every frame while music plays, and on any change.
class Tick extends StatefulWidget {
  const Tick({
    super.key,
    required this.builder,
    this.every = const Duration(milliseconds: 66),
  });
  final Widget Function(BuildContext context, Player player) builder;

  /// How often to rebuild while playing. A progress line crawls a few pixels
  /// a second: redrawing it (and the glass behind it) every frame only drains
  /// the battery.
  final Duration every;

  @override
  State<Tick> createState() => _TickState();
}

class _TickState extends State<Tick> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    // A hidden tab or a covered page does not need to follow along.
    final run = player.playing && TickerMode.valuesOf(context).enabled;
    if (run && _timer == null) {
      _timer = Timer.periodic(widget.every, (_) {
        if (mounted) setState(() {});
      });
    } else if (!run) {
      _timer?.cancel();
      _timer = null;
    }
    return widget.builder(context, player);
  }
}

/// Shrinks on touch and springs back with a little overshoot.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.depth = 0.06,
  });
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double depth;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this);

  void _release() => _c.animateWith(
    SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 520, damping: 13),
      _c.value,
      0,
      0,
    ),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _c.animateTo(
      1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
    ),
    onTapCancel: _release,
    onLongPress: widget.onLongPress,
    onTap: () {
      _release();
      widget.onTap();
    },
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, child) =>
          Transform.scale(scale: 1 - widget.depth * _c.value, child: child),
      child: widget.child,
    ),
  );
}

/// Fades and rises into place, one item after another.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _delay = Timer(Duration(milliseconds: 45 * min(widget.index, 9)), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.07),
          end: Offset.zero,
        ).animate(curve),
        child: widget.child,
      ),
    );
  }
}

/// Play and pause morph into each other.
class PlayPauseIcon extends StatefulWidget {
  final bool waiting;
  const PlayPauseIcon({
    this.waiting = false,
    super.key,
    required this.playing,
    this.size = 24,
    this.color,
    this.solid = false,
  });
  final bool playing;

  /// Drawn on the accent-filled button: the global icon colour skips it.
  final bool solid;
  final double size;
  final Color? color;

  @override
  State<PlayPauseIcon> createState() => _PlayPauseIconState();
}

class _PlayPauseIconState extends State<PlayPauseIcon>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(PlayPauseIcon old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing)
      widget.playing ? _c.forward() : _c.reverse();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.playing ? 'pause' : 'play';
    final asked = widget.color ?? white;
    final color = widget.solid
        ? (Skin.i.look(id).color ?? asked)
        : iconPaint(id, asked);
    final glyph = replaced('play') || replaced('pause');
    final size = widget.size * iconScale(glyph ? id : 'play');
    return SizedBox.square(
      dimension: widget.size * 1.66,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedScale(
            scale: widget.waiting ? 0.74 : 1,
            duration: const Duration(milliseconds: 210),
            curve: Curves.easeOutCubic,
            child: glyph
                ? AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (c, a) => ScaleTransition(
                      scale: a,
                      child: FadeTransition(opacity: a, child: c),
                    ),
                    child: SkinGlyph(
                      key: ValueKey(id),
                      id: id,
                      original: appIcon(id)!.glyph,
                      size: widget.size * 1.12,
                      color: color,
                    ),
                  )
                : SizedBox.square(
                    dimension: size,
                    child: CustomPaint(painter: _TransportPainter(_c, color)),
                  ),
          ),
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 170),
              child: widget.waiting
                  ? SizedBox.expand(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Буферизация',
                        strokeCap: StrokeCap.round,
                        strokeWidth: widget.size * .078,
                        backgroundColor: color.withValues(alpha: .11),
                        color: color,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

/// The play triangle separates into two soft-edged pause bars.
class _TransportPainter extends CustomPainter {
  _TransportPainter(this.progress, this.color) : super(repaint: progress);
  final Animation<double> progress;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(progress.value);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final c = size.center(Offset.zero);
    final w = size.width;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(w / 100);
    // Two adjacent sections of the same triangle unfold into the pause bars.
    final bend = sin(pi * t);
    canvas.rotate(-.16 * bend);
    void piece(
      double left,
      double right,
      double lh,
      double rh,
      double rl,
      double rr,
    ) {
      final path = Path()
        ..moveTo(left, -lh + rl)
        ..quadraticBezierTo(
          left,
          -lh,
          left + rl,
          -lh + (lh - rh) * rl / (right - left),
        )
        ..lineTo(right - rr, -rh - (lh - rh) * rr / (right - left))
        ..quadraticBezierTo(right, -rh, right, -rh + rr)
        ..lineTo(right, rh - rr)
        ..quadraticBezierTo(
          right,
          rh,
          right - rr,
          rh + (lh - rh) * rr / (right - left),
        )
        ..lineTo(left + rl, lh - (lh - rh) * rl / (right - left))
        ..quadraticBezierTo(left, lh, left, lh - rl)
        ..close();
      canvas.drawPath(path, p);
    }

    piece(-26 + t, -1 - 5 * t, 42 - 4 * t, 26 + 12 * t, 7, 6 * t);
    piece(-4 + 10 * t, 36 - 11 * t, 27 + 11 * t, 3 + 35 * t, 6 * t, 3 + 3 * t);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TransportPainter old) =>
      old.progress != progress || old.color != color;
}

/// A single rounded triangle and a stop line identify the next track.
class SkipButton extends StatefulWidget {
  const SkipButton({
    super.key,
    required this.onTap,
    this.previous = false,
    this.size = 28,
    this.hit = 52,
  });
  final VoidCallback onTap;
  final bool previous;
  final double size, hit;
  @override
  State<SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<SkipButton>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 365),
  );
  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.previous ? 'Предыдущий' : 'Следующий',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        motion.forward(from: 0);
        widget.onTap();
      },
      child: SizedBox.square(
        dimension: widget.hit,
        child: Center(
          child: AnimatedBuilder(
            animation: motion,
            builder: (_, _) => SkipIcon(
              previous: widget.previous,
              size: widget.size,
              phase: Curves.easeInOutCubic.transform(motion.value),
            ),
          ),
        ),
      ),
    ),
  );
}

class SkipIcon extends StatelessWidget {
  const SkipIcon({
    super.key,
    this.previous = false,
    this.size = 28,
    this.color,
    this.phase = 0,
  });
  final bool previous;
  final double size, phase;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final id = previous ? 'previous' : 'next';
    final paint = iconPaint(id, color ?? white);
    if (replaced(id)) {
      // A nudge in the direction of travel stands in for the painted motion.
      return Transform.translate(
        offset: Offset((previous ? -1 : 1) * size * .18 * sin(pi * phase), 0),
        child: SizedBox.square(
          dimension: size,
          child: OverflowBox(
            maxWidth: size * 3,
            maxHeight: size * 3,
            child: SkinGlyph(
              id: id,
              original: appIcon(id)!.glyph,
              size: size,
              color: paint,
            ),
          ),
        ),
      );
    }
    final s = size * iconScale(id);
    return SizedBox.square(
      dimension: s,
      child: CustomPaint(painter: _SkipPainter(previous, paint, phase)),
    );
  }
}

class _SkipPainter extends CustomPainter {
  _SkipPainter(this.previous, this.color, this.phase);
  final double phase;
  final bool previous;
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.save();
    canvas.translate(s.width / 2, s.height / 2);
    if (previous) canvas.scale(-1, 1);
    final w = s.width;
    final p = Paint()..color = color;
    final shape = Path()
      ..moveTo(-w * .32, -w * .33)
      ..quadraticBezierTo(-w * .32, -w * .40, -w * .25, -w * .36)
      ..lineTo(w * .18, -w * .055)
      ..quadraticBezierTo(w * .25, 0, w * .18, w * .055)
      ..lineTo(-w * .25, w * .36)
      ..quadraticBezierTo(-w * .32, w * .40, -w * .32, w * .33)
      ..close();
    final shift = w * .055 * sin(pi * phase);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-w * .39, -w * .45, w * .64 + shift, w * .9));
    for (final x in [phase, phase - 1]) {
      canvas.drawPath(shape.shift(Offset(w * .73 * x, 0)), p);
    }
    canvas.restore();
    canvas.translate(shift, 0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * .27, -w * .36, w * .09, w * .72),
        Radius.circular(w * .045),
      ),
      p,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SkipPainter old) =>
      old.previous != previous || old.color != color || old.phase != phase;
}

/// Three bars that dance while their track plays.
class EqBars extends StatefulWidget {
  const EqBars({super.key, required this.playing});
  final bool playing;

  @override
  State<EqBars> createState() => _EqBarsState();
}

class _EqBarsState extends State<EqBars> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  double _calm = 1;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(EqBars old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.playing) {
      _c.repeat();
      _calm = 0;
    } else {
      _c.stop();
      _calm = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 18,
    height: 18,
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) => CustomPaint(
        painter: _Eq(_c.value * 2 * pi, widget.playing ? 1 : 0.0, _calm),
      ),
    ),
  );
}

class _Eq extends CustomPainter {
  _Eq(this.t, this.alive, this.calm);
  final double t, alive, calm;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = white;
    for (var i = 0; i < 3; i++) {
      final wave = 0.5 + 0.5 * sin(t * (i + 1) + i * 1.9);
      // Paused: a fixed, quiet silhouette. Playing: bars follow the waves.
      const rest = [0.5, 0.9, 0.4];
      final h =
          size.height * (rest[i] * (1 - alive) + (0.28 + 0.72 * wave) * alive);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * 6.0, size.height - h, 3.4, h),
          const Radius.circular(1.7),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Eq old) => true;
}

/// One line of text; when it does not fit, it drifts across and back around,
/// resting at the start between rounds.
class Marquee extends StatefulWidget {
  const Marquee(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this);
  static const _gap = 56.0;

  /// Pixels per second, and the rest at the start of each round.
  static const _speed = 34.0, _rest = 2.4;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: widget.style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width, height = painter.height;
      painter.dispose();
      final line = Text(widget.text, maxLines: 1, style: widget.style);
      if (width <= box.maxWidth) {
        _c.stop();
        return Align(
          widthFactor: 1,
          alignment: Alignment.centerLeft,
          child: line,
        );
      }
      final travel = width + _gap;
      final seconds = _rest + travel / _speed;
      final duration = Duration(milliseconds: (seconds * 1000).round());
      if (_c.duration != duration || !_c.isAnimating) {
        _c.duration = duration;
        _c.repeat();
      }
      return Semantics(
        label: widget.text,
        excludeSemantics: true,
        child: SizedBox(
          width: box.maxWidth,
          height: height,
          // The edges fade, so letters do not appear out of a hard cut.
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => const LinearGradient(
              colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
              stops: [0, 0.9, 1],
            ).createShader(r),
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) {
                  final t = _c.value * seconds - _rest;
                  final x = t <= 0 ? 0.0 : t * _speed;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final at in [-x, travel - x])
                        Positioned(left: at, width: width + 1, child: line),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );
}
