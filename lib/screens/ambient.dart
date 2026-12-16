part of 'now_playing.dart';

Route<void> ambientRoute() => PageRouteBuilder<void>(
  transitionDuration: const Duration(milliseconds: 520),
  reverseTransitionDuration: const Duration(milliseconds: 340),
  pageBuilder: (_, _, _) => const AmbientScreen(),
  transitionsBuilder: (_, a, _, child) =>
      FadeTransition(opacity: a, child: child),
);

class MusicMotion {
  double bass = 0, energy = 0, attack = 0, flow = 0;
  void advance(int sample, double seconds) {
    final dt = seconds.clamp(0.0, .08);
    double ease(double now, int v, double release) {
      final target = (v & 255) / 255;
      return now +
          (target - now) * (1 - exp(-dt / (target > now ? 0.034 : release)));
    }

    bass = ease(bass, sample, .16);
    energy = ease(energy, sample >> 8, .26);
    attack = ease(attack, sample >> 16, .095);
    flow = (flow + dt * (energy * .29 + attack * .68 + bass * .18)) % (2 * pi);
  }
}

class AmbientScreen extends StatefulWidget {
  const AmbientScreen({super.key});
  @override
  State<AmbientScreen> createState() => _AmbientState();
}

class _AmbientState extends State<AmbientScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 120),
    animationBehavior: AnimationBehavior.preserve,
  );
  bool visible = true, playing = false, foreground = true, awake = false;
  double light = .55;
  Timer? hide;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    clock.addListener(frame);
    loadSilver();
    arm();
  }

  ui.FragmentShader? silver;
  ui.FragmentShader? pulse;
  final motion = MusicMotion();
  bool drops = false, busy = false;
  int level = 0, epoch = 0;
  double? last;
  double since = 1;
  void frame() {
    final now = clock.value * 120;
    final dt = last == null ? 0.0 : (now - last! + 120) % 120;
    last = now;
    motion.advance(level, dt);
    since += dt;
    if (since >= .028 && !busy && playing && foreground) {
      since = 0;
      unawaited(sample(epoch));
    }
  }

  Future<void> sample(int token) async {
    busy = true;
    try {
      final value = await const MethodChannel('muse/share')
          .invokeMethod<int>('rhythm');
      if (mounted && epoch == token) level = value ?? 0;
    } catch (_) {
      level = 0;
    } finally {
      busy = false;
    }
  }

  Future<void> loadSilver() async {
    try {
      final effect = await ui.FragmentProgram.fromAsset('shaders/pulse.frag');
      if (mounted) setState(() => pulse = effect.fragmentShader());
    } catch (e) {
      debugPrint('Pulse unavailable: $e');
    }
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/silver.frag');
      if (mounted) setState(() => silver = program.fragmentShader());
    } catch (e) {
      debugPrint('Silver unavailable: $e');
    }
  }

  void arm() {
    hide?.cancel();
    hide = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => visible = false);
    });
  }

  Future<void> screen(bool value) async {
    if (awake == value) return;
    awake = value;
    try {
      await const MethodChannel('muse/share')
          .invokeMethod(value ? 'ambientOn' : 'ambientOff');
    } catch (_) {}
  }

  void update() {
    final running = foreground && playing;
    if (running && !clock.isAnimating) clock.repeat();
    if (!running && clock.isAnimating) {
      clock.stop();
      epoch++;
      level = 0;
      last = null;
      since = 1;
    }
    unawaited(screen(running));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    playing = PlayerScope.of(context).playing;
    update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    update();
  }

  @override
  void dispose() {
    hide?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    clock.dispose();
    silver?.dispose();
    pulse?.dispose();
    unawaited(screen(false));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = PlayerScope.of(context);
    return Scaffold(
      backgroundColor: ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => visible = !visible);
              arm();
            },
            onHorizontalDragEnd: (_) {
              if (silver == null || pulse == null) return;
              setState(() {
                drops = !drops;
                visible = true;
              });
              arm();
            },
            onVerticalDragUpdate: (d) {
              setState(() {
                visible = true;
                light = (light - d.delta.dy / 300).clamp(.15, 1);
              });
              arm();
            },
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                  end: ((p.current.id * 2654435761) & 0xffff) / 65536 * 2 * pi,
                ),
                duration: const Duration(milliseconds: 2200),
                curve: Curves.easeInOut,
                builder: (_, phase, _) => CustomPaint(
                  painter: SilkPainter(
                    clock,
                    light,
                    drops ? silver : pulse ?? silver,
                    phase,
                    motion,
                    !drops && pulse != null,
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            ignoring: !visible,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 380),
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Закрыть сияние',
                            icon: MIcon(
                              CupertinoIcons.chevron_down,
                              color: white,
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                          const Spacer(),
                          Text(
                            (!drops && pulse != null) ? 'РИТМ' : 'СЕРЕБРО',
                            style: type(
                              11,
                              weight: 650,
                              spacing: 2,
                              color: dim,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Сменить визуализацию',
                            onPressed: pulse == null || silver == null
                                ? null
                                : () {
                                    setState(() => drops = !drops);
                                    arm();
                                  },
                            icon: MIcon(
                              CupertinoIcons.square_stack_3d_up,
                              color: white,
                              size: 21,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, veil(0.902)],
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            p.current.title,
                            style: type(18, weight: 650),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                          Text(
                            p.current.artist,
                            style: type(14, color: dim),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SkipButton(
                                previous: true,
                                onTap: () {
                                  arm();
                                  p.previous();
                                },
                              ),
                              const SizedBox(width: 20),
                              GlassButton(
                                playPause: p.playing,
                                waiting: p.waiting,
                                label: p.playing ? 'Пауза' : 'Слушать',
                                solid: true,
                                onTap: () {
                                  arm();
                                  p.toggle();
                                },
                              ),
                              const SizedBox(width: 20),
                              SkipButton(
                                onTap: () {
                                  arm();
                                  p.skip(1);
                                },
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              MIcon(
                                CupertinoIcons.sun_min,
                                color: dim,
                                size: 16,
                              ),
                              Expanded(
                                child: Slider(
                                  value: light,
                                  min: .15,
                                  activeColor: white,
                                  inactiveColor: hairline,
                                  onChanged: (v) {
                                    arm();
                                    setState(() => light = v);
                                  },
                                  semanticFormatterCallback: (v) =>
                                      'Яркость эффекта ${(v * 100).round()}%',
                                ),
                              ),
                              MIcon(
                                CupertinoIcons.sun_max,
                                color: dim,
                                size: 19,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Three independently drifting silk folds. Repaint only the canvas, no frame
// rebuilds, offscreen blur layers or fixed bright marks.
class SilkPainter extends CustomPainter {
  final ui.FragmentShader? shader;
  final double phase;
  final MusicMotion? motion;
  final bool reactive;
  SilkPainter(
    this.clock,
    this.light, [
    this.shader,
    this.phase = 0,
    this.motion,
    this.reactive = false,
  ]) : super(repaint: clock);
  final Animation<double> clock;
  final double light;
  @override
  bool shouldRepaint(SilkPainter old) =>
      old.clock != clock ||
      old.light != light ||
      old.shader != shader ||
      old.phase != phase;
  @override
  void paint(Canvas canvas, Size s) {
    final metal = shader;
    if (metal != null && !s.isEmpty) {
      metal
        ..setFloat(0, s.width)
        ..setFloat(1, s.height)
        ..setFloat(
          2,
          clock.value * 2 * pi + (reactive ? 0 : (motion?.bass ?? 0) * .023),
        )
        ..setFloat(3, light * (reactive ? 1 : 1 + .24 * (motion?.attack ?? 0)))
        ..setFloat(4, phase);
      if (reactive) {
        metal
          ..setFloat(5, motion!.bass)
          ..setFloat(6, motion!.energy)
          ..setFloat(7, motion!.attack)
          ..setFloat(8, motion!.flow);
      }
      canvas.drawRect(Offset.zero & s, Paint()..shader = metal);
      return;
    }
    final tau = 2 * pi, t = clock.value * tau, w = s.width, h = s.height;
    final scale = min(w, h) / 390;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..blendMode = BlendMode.plus;
    canvas.save();
    canvas.clipRect(Offset.zero & s);
    for (int band = 0; band < 3; band++) {
      final a = t * (band + 3) + 2.1 * band, b = t * (7 - band) + band;
      final hues = [
        [
          const Color(0xff5353dc),
          const Color(0xff58dacc),
          const Color(0xff8a66ff),
        ],
        [
          const Color(0xff42a4be),
          const Color(0xff8664eb),
          const Color(0xffd173ab),
        ],
        [
          const Color(0xff9859d4),
          const Color(0xff5682dc),
          const Color(0xff46bcbd),
        ],
      ][band];
      final shader = ui.Gradient.linear(
        Offset(0, h * .25),
        Offset(w, h * .71),
        hues,
        const [0, .5, 1],
      );
      for (int i = 0; i < 38; i++) {
        final u = i / 37, v = u - .5;
        final center = .5 + .092 * sin(a) + .045 * cos(b) + .083 * (band - 1);
        final slope = .24 * cos(a) + .12 * sin(b);
        final path = Path()
          ..moveTo(-.23 * w, h * (center - slope + .32 * v + .115 * sin(b)))
          ..cubicTo(
            w * (.23 + .14 * sin(a)),
            h * (center + slope + .32 * cos(b + v * 1.6) + v * .24),
            w * (.67 + .15 * cos(b)),
            h * (center - slope - .30 * sin(a + v * 1.45) - .32 * v),
            w * 1.23,
            h * (center + slope + .29 * v + .13 * cos(a)),
          );
        final alpha = light * (.092 + .49 * pow(1 - u, 5) + .125 * pow(u, 7));
        paint
          ..shader = shader
          ..color = white.withValues(alpha: alpha)
          ..strokeWidth = (i % 7 == 0 ? 1.12 : .7) * scale;
        canvas.drawPath(path, paint);
        if (i % 4 == 0) {
          paint
            ..strokeWidth = scale * 15
            ..color = white.withValues(alpha: .014 * light);
          canvas.drawPath(path, paint);
        }
      }
    }
    final dust = Paint();
    for (int i = 0; i < 52; i++) {
      final x = (i * .618 + .07 * cos(t * 2 + i)) % 1;
      final y = (i * .371 - t / tau * (i % 2 + 1)) % 1;
      final gain = pow(sin(pi * y), 4) * (.5 + .5 * sin(t * 9 + i));
      canvas.drawCircle(
        Offset(x * w, y * h),
        scale * (.48 + i % 4 * .19),
        dust
          ..color = const Color(0xffabc8ff)
              .withValues(alpha: light * .64 * gain),
      );
    }
    canvas.restore();
  }
}

class SilkIcon extends CustomPainter {
  const SilkIcon([this.color]);
  final Color? color;
  @override
  bool shouldRepaint(SilkIcon old) => old.color != color;
  @override
  void paint(Canvas canvas, Size s) {
    final pen = Paint()
      ..color = color ?? dim
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 5; i++) {
      final h = [2.0, 5.0, 9.0, 4.0, 2.0][i];
      canvas.drawLine(
        Offset(3 + i * 4.5, 12 - h),
        Offset(3 + i * 4.5, 12 + h),
        pen,
      );
    }
  }
}
