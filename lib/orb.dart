import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'skin.dart';

/// A ray-traced white wire planet with rings, drawn by a fragment shader.
/// It has no frame: it floats on the page itself. It turns on its own, faster
/// while [lively], and follows the scroll.
class Orb extends StatefulWidget {
  const Orb({super.key, this.lively = false, this.model});

  /// Set while the wave is playing.
  final bool lively;

  /// Which body to draw; the skin's choice when null.
  final int? model;

  static ui.FragmentProgram? _program;

  static Future<void> warmUp() async {
    _program = await ui.FragmentProgram.fromAsset('shaders/orb.frag');
  }

  @override
  State<Orb> createState() => _OrbState();
}

class _OrbState extends State<Orb> with SingleTickerProviderStateMixin {
  // Only used to ask for a new frame; the time itself comes from the clock.
  late final _tick = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();
  final _time = _Time();
  ScrollPosition? _scroll;
  Offset _last = Offset.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll?.removeListener(_sleepWhenGone);
    _scroll = Scrollable.maybeOf(context)?.position
      ?..addListener(_sleepWhenGone);
  }

  /// Scrolled out of sight there is nothing to draw: stop asking for frames.
  void _sleepWhenGone() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final gone = _scroll!.pixels > box.size.height + 120;
    if (gone == _tick.isAnimating) gone ? _tick.stop() : _tick.repeat();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_sleepWhenGone);
    _tick.dispose();
    super.dispose();
  }

  /// A point of the widget in the shader's coordinates.
  Offset _point(Offset local) {
    final size = context.size!;
    return (local - size.center(Offset.zero)) / (size.width / 2) * _zoom;
  }

  void _hold(Offset local) {
    _time
      ..touch = _point(local)
      ..pressing = true;
  }

  void _let() => _time.pressing = false;

  /// Whether a touch lands on the planet itself (with a little margin).
  bool _onPlanet(Offset local) =>
      _point(local).distance < _planet && context.size != null;

  Offset _from = Offset.zero;
  Duration _since = Duration.zero;
  bool _moved = false;

  void _down(PointerDownEvent e) {
    _from = _last = e.localPosition;
    _since = e.timeStamp;
    _moved = false;
    _time.velocity = 0;
    _hold(e.localPosition);
  }

  void _move(PointerMoveEvent e) {
    final delta = e.localPosition - _last;
    _last = e.localPosition;
    if ((e.localPosition - _from).distance > kTouchSlop) _moved = true;
    _hold(e.localPosition);
    _time
      ..turn(-delta.dx / 110)
      ..tilt(delta.dy / 160);
  }

  void _up(PointerUpEvent e, double flick) {
    _let();
    if (!_moved && e.timeStamp - _since < const Duration(milliseconds: 350)) {
      HapticFeedback.lightImpact();
      _time.tap(_point(e.localPosition));
    } else {
      _time.velocity = -flick / 110;
    }
  }

  @override
  Widget build(BuildContext context) {
    _time.target = widget.lively ? 2.4 : 1;
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        // A finger that starts on the planet belongs to it, whichever way it
        // goes; elsewhere the page scrolls as usual.
        _PlanetRecognizer:
            GestureRecognizerFactoryWithHandlers<_PlanetRecognizer>(
              _PlanetRecognizer.new,
              (r) => r
                ..accepts = _onPlanet
                ..onDown = _down
                ..onMove = _move
                ..onUp = _up
                ..onCancel = _let,
            ),
        // A tap on the sky around it still sends a ring out.
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (r) => r.onTapUp = (d) {
                HapticFeedback.lightImpact();
                _time.tap(_point(d.localPosition));
              },
            ),
      },
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _OrbPainter(
            Orb._program,
            _time,
            _scroll,
            widget.model,
            Listenable.merge([_tick, _scroll]),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Claims a touch the moment it lands on the planet, before the scrolling page
/// can take it.
class _PlanetRecognizer extends OneSequenceGestureRecognizer {
  late bool Function(Offset) accepts;
  late void Function(PointerDownEvent) onDown;
  late void Function(PointerMoveEvent) onMove;

  /// The second argument is the sideways speed on release, px per second.
  late void Function(PointerUpEvent, double) onUp;
  late VoidCallback onCancel;

  VelocityTracker? _speed;
  int? _pointer;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      _pointer == null &&
      accepts(event.localPosition) &&
      super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _speed = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    resolve(GestureDisposition.accepted);
    onDown(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      _speed!.addPosition(event.timeStamp, event.position);
      onMove(event);
    } else if (event is PointerUpEvent) {
      onUp(event, _speed!.getVelocity().pixelsPerSecond.dx);
      _end(event.pointer);
    } else if (event is PointerCancelEvent) {
      onCancel();
      _end(event.pointer);
    }
  }

  void _end(int pointer) {
    _pointer = null;
    stopTrackingPointer(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _pointer) {
      onCancel();
      _end(pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'planet';
}

/// The moving state: animation time whose pace changes smoothly instead of
/// jumping, and what the finger has done to the planet.
class _Time {
  final _clock = Stopwatch()..start();
  double value = 0, speed = 1, target = 1;
  int _last = 0;

  double yaw = 0, pitch = 0, velocity = 0, press = 0, _tick = 0;
  bool pressing = false;
  Offset touch = Offset.zero;
  int? _tappedAt;

  void tap(Offset at) {
    touch = at;
    _tappedAt = _clock.elapsedMicroseconds;
  }

  /// Seconds since the last tap, negative when there was none.
  double get pulse =>
      _tappedAt == null ? -1 : (_clock.elapsedMicroseconds - _tappedAt!) / 1e6;

  void turn(double by) {
    yaw += by;
    // A faint tick for every notch it is turned.
    _tick += by.abs();
    if (_tick > 0.45) {
      _tick = 0;
      HapticFeedback.selectionClick();
    }
  }

  void tilt(double by) => pitch = (pitch + by).clamp(-1.1, 1.1);

  double advance() {
    final now = _clock.elapsedMicroseconds;
    // A long gap (the page was off screen) must not fling the planet round.
    final dt = min((now - _last) / 1e6, 0.1);
    _last = now;
    speed += (target - speed) * min(1, dt * 2);
    // A flick keeps turning and slows down by itself.
    yaw += velocity * dt;
    velocity *= exp(-dt * 1.5);
    press += ((pressing ? 1 : 0) - press) * min(1, dt * 9);
    // The tilt eases home once let go.
    if (!pressing) pitch *= exp(-dt * 2.2);
    return value += dt * speed * Skin.i.orbSpeed;
  }
}

const _res = 0.52;

/// Matches the scale of p in the shader.
const _zoom = 0.94;

/// Touch radius of the planet in those units; the sphere itself is about 0.55.
const _planet = 0.68;

class _OrbPainter extends CustomPainter {
  _OrbPainter(
    this.program,
    this.time,
    this.scroll,
    this.model,
    Listenable repaint,
  ) : super(repaint: repaint);
  final ui.FragmentProgram? program;
  final _Time time;
  final ScrollPosition? scroll;
  final int? model;

  @override
  void paint(Canvas canvas, Size size) {
    final program = this.program;
    if (program == null) return;
    final rect = Offset.zero & size;
    // Rendered at reduced resolution and stretched: a full-resolution ray
    // trace on every frame was too heavy for a phone GPU.
    final dpr = ui.PlatformDispatcher.instance.views.first.devicePixelRatio;
    final pw = (size.width * dpr * _res).roundToDouble();
    final ph = (size.height * dpr * _res).roundToDouble();
    final shader = program.fragmentShader()
      ..setFloat(0, pw)
      ..setFloat(1, ph)
      ..setFloat(2, time.advance())
      ..setFloat(3, scroll?.pixels ?? 0)
      ..setFloat(4, time.yaw)
      ..setFloat(5, time.pitch)
      ..setFloat(6, time.touch.dx)
      ..setFloat(7, time.touch.dy)
      ..setFloat(8, time.pulse)
      ..setFloat(9, time.press)
      ..setFloat(10, (model ?? Skin.i.planetModel).toDouble());
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
        .drawRect(Rect.fromLTWH(0, 0, pw, ph), Paint()..shader = shader);
    final image = recorder.endRecording().toImageSync(pw.toInt(), ph.toInt());
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, pw, ph),
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = Skin.i.orbFilter,
    );
    image.dispose();
    shader.dispose();
  }

  @override
  bool shouldRepaint(_OrbPainter old) => old.model != model;
}
