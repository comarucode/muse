import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';
import 'player.dart';
import 'skin_icons.dart';
import 'theme.dart';

class LikeButton extends StatelessWidget {
  const LikeButton(this.track, {super.key, this.size = 20});
  final Track track;
  final double size;
  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final on = player.isLiked(track);
    return IconButton(
      tooltip: on ? 'Убрать из любимого' : 'В любимое',
      style: IconButton.styleFrom(overlayColor: Colors.transparent),
      onPressed: () {
        if (on) {
          HapticFeedback.selectionClick();
        } else {
          HapticFeedback.lightImpact();
        }
        player.like(track);
      },
      icon: HeartMark(key: ValueKey(track.id), on: on, size: size),
    );
  }
}

class HeartMark extends StatefulWidget {
  const HeartMark({super.key, required this.on, required this.size});
  final bool on;
  final double size;
  @override
  State<HeartMark> createState() => _HeartState();
}

class _HeartState extends State<HeartMark> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, value: 1);
  @override
  void didUpdateWidget(HeartMark old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) {
      c.duration = Duration(milliseconds: widget.on ? 640 : 520);
      c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.on ? 'heart_fill' : 'heart';
    if (replaced('heart') || replaced('heart_fill')) {
      // A chosen glyph or picture keeps a springy pop instead of the burst.
      return SizedBox.square(
        dimension: widget.size,
        child: OverflowBox(
          maxWidth: widget.size * 3,
          maxHeight: widget.size * 3,
          child: AnimatedBuilder(
            animation: c,
            builder: (_, child) => Transform.scale(
              scale: widget.on
                  ? .7 + .3 * Curves.elasticOut.transform(c.value)
                  : 1 - .2 * math.sin(math.pi * c.value),
              child: child,
            ),
            child: SkinGlyph(
              id: id,
              original: appIcon(id)!.glyph,
              size: widget.size,
              color: iconPaint(id, white),
            ),
          ),
        ),
      );
    }
    final s = widget.size * iconScale(id);
    return SizedBox.square(
      dimension: widget.size,
      child: OverflowBox(
        maxWidth: s,
        maxHeight: s,
        child: SizedBox.square(
          dimension: s,
          child: CustomPaint(painter: HeartPainter(c, widget.on)),
        ),
      ),
    );
  }
}

class HeartPainter extends CustomPainter {
  HeartPainter(this.clock, this.on, {this.burst = false})
    : super(repaint: clock);
  final Animation<double> clock;
  final bool on, burst;
  static final path = Path()
    ..moveTo(0, .429)
    ..cubicTo(-.072, .374, -.457, .102, -.457, -.145)
    ..cubicTo(-.457, -.407, -.163, -.512, 0, -.292)
    ..cubicTo(.163, -.512, .457, -.407, .457, -.145)
    ..cubicTo(.457, .102, .072, .374, 0, .429)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    if (burst && (t == 0 || t == 1)) return;
    double phase(double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
    final alpha = burst ? 1 - Curves.easeIn.transform(phase(.63, 1)) : 1.0;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final base = iconPaint(on ? 'heart_fill' : 'heart', white);
    Color color(double k) =>
        base.withValues(alpha: (k * alpha * base.a).clamp(0, 1));
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide);
    if (on) {
      final f = Curves.easeOutCubic.transform(phase(.12, .96));
      if (f > 0 && f < 1) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = .045 * (1 - f)
          ..color = color(.68 * (1 - f));
        canvas.drawCircle(Offset.zero, .37 + .57 * f, paint);
        for (var i = 0; i < 10; i++) {
          final a = i * math.pi / 5 - .16;
          final dir = Offset(math.cos(a), math.sin(a));
          final r = .44 + f * (i.isEven ? 0.8 : .59);
          paint
            ..color = color(math.sin(math.pi * f))
            ..strokeWidth = .061 * (1 - f * .7);
          canvas.drawLine(dir * r, dir * (r + .19 * (1 - f)), paint);
        }
      }
      final grow = burst
          ? (.12 + .88 * Curves.elasticOut.transform(phase(0, .83)))
          : (t < .14
                ? 1 - .27 * phase(0, .14)
                : .73 + .27 * Curves.elasticOut.transform(phase(.14, .99)));
      canvas.scale(grow * (burst ? 1 - .36 * phase(.72, 1) : 1));
      canvas.rotate(-.14 * math.sin(t * math.pi * 3) * (1 - t));
      if (burst) canvas.drawShadow(path, Colors.black, 4, true);
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = burst ? 0.025 : .074
        ..color = color(.6 + .4 * phase(0, .3));
      canvas.drawPath(path, paint);
      canvas.save();
      canvas.clipPath(path);
      paint
        ..style = PaintingStyle.fill
        ..color = color(1);
      canvas.drawRect(
        Rect.fromLTRB(
          -.6,
          .5 - 1.1 * Curves.easeOut.transform(phase(0, .32)),
          .6,
          .6,
        ),
        paint,
      );
      canvas.restore();
    } else {
      final f = Curves.easeOutCubic.transform(phase(.06, .94));
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = .075
        ..color = color(.55 * phase(0, .5));
      canvas.drawPath(path, paint);
      if (f < 1) {
        for (final sign in [-1.0, 1.0]) {
          canvas.save();
          canvas.translate(
            sign * .27 * f,
            .27 * f * f - .13 * math.sin(f * math.pi),
          );
          canvas.rotate(sign * f * .63);
          canvas.scale(1 - .28 * f);
          canvas.clipRect(
            Rect.fromLTRB(sign < 0 ? -.6 : 0, -.6, sign < 0 ? 0 : .6, .6),
          );
          paint
            ..style = PaintingStyle.fill
            ..color = color(1 - f * f);
          canvas.drawPath(path, paint);
          canvas.restore();
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(HeartPainter old) =>
      old.on != on || old.clock != clock || old.burst != burst;
}
