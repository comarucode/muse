import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'skin.dart';

/// The opening: the rings of the icon spread out from a point, the name
/// arrives letter by letter, and the point opens into a window onto the app,
/// right where the planet is. A tap hurries it along.
class Intro extends StatefulWidget {
  const Intro({super.key, required this.child});

  /// The app. It is built underneath from the start, so it is ready (and
  /// moving) by the time the window opens.
  final Widget child;

  @override
  State<Intro> createState() => _IntroState();
}

/// Where in the animation the window starts to open.
const _open = 0.68;

class _IntroState extends State<Intro>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _done = false;
  bool _ticked = false;

  bool _waiting = true;
  bool _background = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _t.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });
    _t.addListener(() {
      if (!_ticked && _t.value >= _open) {
        _ticked = true;
        HapticFeedback.lightImpact();
      }
    });
    _startWhenVisible();
  }

  // The audio service can keep this same widget alive between launches.
  // Count time only from a frame presented in the foreground.
  void _startWhenVisible() {
    if (!_waiting || _background) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _generation) return;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted || generation != _generation || !_waiting) return;
      _waiting = false;
      _t.forward(from: 0);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // Turned off in the theme editor: no replay after the background.
      if (_background || !Skin.i.intro) return;
      _background = true;
      _generation++;
      _waiting = true;
      _t.stop();
    } else if (state == AppLifecycleState.resumed) {
      if (_background) {
        _background = false;
        _ticked = false;
        _t.reset();
        setState(() => _done = false);
      }
      _startWhenVisible();
    } else if (_waiting) {
      _generation++;
    }
  }

  void _hurry() {
    if (_background || _t.value >= _open) return;
    _waiting = false;
    _generation++;
    _t.forward(from: _open);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.expand,
    children: [
      widget.child,
      if (!_done)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _hurry,
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _t,
                builder: (context, _) => _frame(context, _t.value),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _frame(BuildContext context, double t) {
    final size = MediaQuery.sizeOf(context);
    final leaving = _span(t, _open, 1);
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _Rings(t)),
        Positioned(
          left: 0,
          right: 0,
          top: size.height * 0.71,
          child: Opacity(
            opacity: 1 - _span(t, _open, _open + 0.14),
            child: Transform.scale(
              scale: 1 + 0.18 * Curves.easeIn.transform(leaving),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final (i, letter) in 'Muse'.split('').indexed)
                    _Letter(
                      letter,
                      Curves.easeOutCubic.transform(
                        _span(t, 0.2 + i * 0.055, 0.46 + i * 0.055),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How far [t] has gone between [from] and [to], from 0 to 1.
double _span(double t, double from, double to) =>
    ((t - from) / (to - from)).clamp(0.0, 1.0);

/// Rises into place, coming into focus.
class _Letter extends StatelessWidget {
  const _Letter(this.letter, this.v);
  final String letter;
  final double v;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: v,
    child: Transform.translate(
      offset: Offset(0, 26 * (1 - v)),
      child: ImageFiltered(
        enabled: v < 1,
        imageFilter: ui.ImageFilter.blur(
          sigmaX: 8 * (1 - v),
          sigmaY: 8 * (1 - v),
          tileMode: TileMode.decal,
        ),
        child: Text(
          letter,
          textScaler: TextScaler.noScaling,
          // Said outright: there is no Material above the opening, and without
          // it Flutter underlines text in yellow.
          style: type(
            52,
            weight: 800,
            spacing: -1.5,
          ).copyWith(decoration: TextDecoration.none),
        ),
      ),
    ),
  );
}

class _Rings extends CustomPainter {
  _Rings(this.t);
  final double t;

  /// Radius and line width of each ring, as on the app icon (108 units wide).
  static const _icon = [
    (10.5, 0.9),
    (16.5, 0.9),
    (23.0, 1.1),
    (29.5, 2.4),
    (36.5, 2.4),
    (43.5, 1.0),
    (51.0, 0.9),
    (58.0, 0.8),
    (66.0, 0.8),
    (74.0, 0.8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // The centre of the planet on the home screen.
    final c = Offset(size.width / 2, size.height * 0.36);
    final unit = size.width / 108;
    final k = Curves.easeInOutCubic.transform(_span(t, _open, 1));
    final dot =
        5.6 * unit * Curves.easeOutBack.transform(_span(t, 0, 0.2)) +
        // A small breath in before it opens.
        -1.6 * unit * sin(pi * _span(t, _open - 0.1, _open));
    final far = Offset(size.width / 2, size.height - c.dy).distance;
    final hole = k == 0 ? 0.0 : dot + (far * 1.04 - dot) * k;

    // The black cover, with the window cut out of it.
    final cover = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: c, radius: hole));
    canvas.drawPath(cover, Paint()..color = ink);

    final line = Paint()..style = PaintingStyle.stroke;
    for (final (i, (radius, width)) in _icon.indexed) {
      final start = 0.07 + i * 0.03;
      final v = Curves.easeOutCubic.transform(_span(t, start, start + 0.42));
      if (v == 0) continue;
      // Each ring keeps drifting out a little, then rushes past the viewer.
      final r =
          (5.6 + (radius - 5.6) * v) *
          unit *
          (1 + 0.05 * _span(t, start, _open)) *
          (1 + k * (1.6 + i * 0.12));
      final alpha = v * (1 - k) * (1 - i * 0.075);
      canvas.drawCircle(
        c,
        r,
        line
          ..strokeWidth = width * unit * (1 + (1 - v) * 1.5)
          ..color = white.withValues(alpha: alpha.clamp(0.0, 1.0)),
      );
    }

    if (k == 0) {
      canvas.drawCircle(c, max(0, dot), Paint()..color = white);
    } else {
      // The dot turns into the bright rim of the window.
      canvas.drawCircle(
        c,
        max(0, dot) * (1 - _span(k, 0, 0.25)),
        Paint()..color = white,
      );
      canvas.drawCircle(
        c,
        hole,
        line
          ..strokeWidth = unit * (3.2 * (1 - k) + 0.3)
          ..color = white.withValues(alpha: 1 - k),
      );
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.t != t;
}
