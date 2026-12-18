import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../motion.dart';
import '../output.dart';
import '../player.dart';
import '../skin.dart';
import '../skin_icons.dart';
import '../theme.dart';
import 'actions.dart' show showMuseSheet, panelHeading;

/// The picture for a device. Bluetooth names usually say what the thing is,
/// so a speaker gets a speaker and a car gets a car.
IconData outputIcon(OutputDevice? d) {
  if (d == null) return CupertinoIcons.speaker_2;
  final n = d.name.toLowerCase();
  bool any(List<String> words) => words.any(n.contains);
  return switch (d.kind) {
    OutputKind.speaker => CupertinoIcons.device_phone_portrait,
    OutputKind.wired || OutputKind.usb => CupertinoIcons.headphones,
    OutputKind.hdmi => CupertinoIcons.tv,
    OutputKind.airplay => CupertinoIcons.dot_radiowaves_left_right,
    OutputKind.bluetooth
        when any(const [
          'car',
          'auto',
          'sync',
          'машин',
          'авто',
          'mazda',
          'toyota',
          'kia',
          'hyundai',
          'skoda',
          'lada',
          'bmw',
          'audi',
          'volkswagen',
          'vw ',
          'haval',
          'chery',
          'geely',
        ]) =>
      CupertinoIcons.car_detailed,
    OutputKind.bluetooth
        when any(const [
              'speaker',
              'колонк',
              'станци',
              'капсул',
              'алиса',
              'jbl',
              'boom',
              'charge',
              'flip',
              'marshall',
              'soundlink',
              'soundcore',
              'sonos',
              'harman',
              'bose home',
              'homepod',
              'tv',
              'soundbar',
              'саундбар',
            ]) &&
            !any(const ['buds', 'pods', 'tune', 'live', 'wh-', 'wf-']) =>
      CupertinoIcons.hifispeaker,
    OutputKind.bluetooth => CupertinoIcons.headphones,
  };
}

/// Opens «Где играет»: the places the phone can play to, one tap each.
Future<void> showOutputSheet(BuildContext context) {
  Haptics.selectionClick();
  unawaited(AudioOutput.instance.refresh());
  return showMuseSheet(context, (_) => const OutputPanel(), scroll: false);
}

class OutputPanel extends StatelessWidget {
  const OutputPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final out = AudioOutput.instance;
    return ListenableBuilder(
      listenable: out,
      builder: (context, _) {
        final now = out.current;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            panelHeading(
              context,
              'Где играет',
              hint: now == null
                  ? 'Выберите, куда пойдёт музыка'
                  : 'Сейчас — ${now.title}',
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (out.devices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 18),
                        child: Text(
                          out.unavailable
                              ? 'Телефон не рассказал, куда сейчас идёт звук. '
                                    'Попробуйте системный выбор ниже'
                              : 'Ищем, куда можно играть…',
                          style: type(14, color: dim),
                        ),
                      ),
                    for (final (i, d) in out.devices.indexed)
                      _Appear(
                        key: ValueKey(d.id),
                        index: i,
                        child: _DeviceRow(
                          device: d,
                          active: d.id == out.active,
                          waiting: d.id == out.pending,
                          onTap: () {
                            if (d.id == out.active && out.pending == null) {
                              return;
                            }
                            Haptics.mediumImpact();
                            unawaited(out.choose(d));
                          },
                        ),
                      ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: out.chosen == null
                          ? const SizedBox(width: double.infinity)
                          : Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Pressable(
                                onTap: () {
                                  Haptics.selectionClick();
                                  unawaited(out.choose(null));
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      MIcon(
                                        CupertinoIcons.arrow_2_circlepath,
                                        size: 16,
                                        color: dim,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'Пусть решает телефон: новые '
                                          'наушники подхватятся сами',
                                          style: type(13, color: dim),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: 6),
                    if (Platform.isIOS)
                      _Pill(
                        CupertinoIcons.dot_radiowaves_left_right,
                        'AirPlay и Bluetooth',
                        () => unawaited(out.system()),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: _Pill(
                              CupertinoIcons.bluetooth,
                              'Подключить',
                              () => unawaited(out.pair()),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _Pill(
                              CupertinoIcons.dot_radiowaves_left_right,
                              'Другие',
                              () async {
                                if (await out.system()) return;
                                if (!context.mounted) return;
                                ScaffoldMessenger.maybeOf(context)
                                    ?.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Системный выбор есть с Android 11',
                                        ),
                                      ),
                                    );
                              },
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Rows come in one after another, as the rest of Muse's lists do.
class _Appear extends StatelessWidget {
  const _Appear({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: 320 + 60 * math.min(index, 5)),
    curve: Curves.easeOutCubic,
    builder: (_, v, child) => Opacity(
      opacity: v.clamp(0, 1),
      child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child),
    ),
    child: child,
  );
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.active,
    required this.waiting,
    required this.onTap,
  });
  final OutputDevice device;
  final bool active, waiting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    button: true,
    label: '${device.title}, ${device.detail}',
    excludeSemantics: true,
    child: Pressable(
      depth: .025,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: .12) : shade(.04),
          borderRadius: BorderRadius.circular(Skin.i.radius(20)),
          border: Border.all(
            color: active ? accent.withValues(alpha: .75) : shade(.08),
            width: active ? 1.3 : .8,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: active ? accent : Colors.transparent,
                borderRadius: BorderRadius.circular(Skin.i.radius(16)),
                border: Border.all(color: active ? accent : shade(.16)),
              ),
              child: MIcon(
                outputIcon(device),
                size: 23,
                color: active ? onAccent : white,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    device.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type(16, weight: 650),
                  ),
                  const SizedBox(height: 2),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Text(
                      key: ValueKey(active),
                      active ? 'Играет здесь' : device.detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(12.5, color: active ? accent : dim),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 26,
              height: 24,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (c, a) => ScaleTransition(
                  scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                  child: FadeTransition(opacity: a, child: c),
                ),
                child: waiting
                    ? const CupertinoActivityIndicator(
                        key: ValueKey('wait'),
                        radius: 8,
                      )
                    : active
                    ? const LiveBars(key: ValueKey('on'))
                    : Container(
                        key: const ValueKey('off'),
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: shade(.3), width: 2),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Four bars that move with the music while it plays and lie still when
/// it does not: they read the same levels the ambient screen does.
class LiveBars extends StatefulWidget {
  const LiveBars({super.key, this.color});
  final Color? color;

  @override
  State<LiveBars> createState() => _LiveBarsState();
}

class _LiveBarsState extends State<LiveBars>
    with SingleTickerProviderStateMixin {
  late final Ticker ticker = createTicker(tick);
  final bars = List.filled(4, .18);
  double bass = 0, energy = 0;
  Duration last = Duration.zero, asked = Duration.zero;
  bool busy = false, playing = false;
  Player? player;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context
        .dependOnInheritedWidgetOfExactType<PlayerScope>()
        ?.notifier;
    if (p != player) {
      player?.removeListener(sync);
      player = p?..addListener(sync);
      sync();
    }
  }

  void sync() {
    final on = player?.playing ?? false;
    if (on == playing && ticker.isActive == on) return;
    playing = on;
    if (on && !ticker.isActive) ticker.start();
    if (!on) {
      // Let the bars fall rather than freeze mid-air.
      bass = energy = 0;
      if (!ticker.isActive) ticker.start();
    }
  }

  void tick(Duration t) {
    final dt = ((t - last).inMicroseconds / 1e6).clamp(0.0, .1);
    last = t;
    if (playing && !busy && t - asked > const Duration(milliseconds: 40)) {
      asked = t;
      unawaited(sample());
    }
    final s = t.inMicroseconds / 1e6;
    var moving = false;
    for (var i = 0; i < 4; i++) {
      final wobble = .5 + .5 * math.sin(s * (5.3 + i * 1.7) + i * 1.9);
      final drive = i.isEven ? bass : energy;
      final want = playing
          ? (.22 + .78 * (drive * (.55 + .45 * wobble))).clamp(.18, 1.0)
          : .18;
      final k = 1 - math.exp(-dt * (want > bars[i] ? 22 : 9));
      bars[i] += (want - bars[i]) * k;
      if ((bars[i] - .18).abs() > .005) moving = true;
    }
    if (!playing && !moving) ticker.stop();
    setState(() {});
  }

  Future<void> sample() async {
    busy = true;
    try {
      final v =
          await const MethodChannel('muse/share').invokeMethod<int>('rhythm') ??
          0;
      bass = (v & 255) / 255;
      energy = ((v >> 8) & 255) / 255;
      // No tap on this phone: breathe on our own instead of lying flat.
      if (v == 0) bass = energy = .35;
    } catch (_) {
      bass = energy = .35;
    } finally {
      busy = false;
    }
  }

  @override
  void dispose() {
    player?.removeListener(sync);
    ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(22, 20),
    painter: _BarsPainter([...bars], widget.color ?? accent),
  );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.bars, this.color);
  final List<double> bars;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 4;
    final w = size.width / (n * 2 - 1);
    final paint = Paint()..color = color;
    for (var i = 0; i < n; i++) {
      final h = math.max(w, size.height * bars[i]);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * w * 2, (size.height - h) / 2, w, h),
          Radius.circular(w / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.color != color || !_same(old.bars, bars);

  static bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > .002) return false;
    }
    return true;
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Pressable(
      onTap: () {
        Haptics.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(color: shade(.251)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            MIcon(icon, size: 16, color: dim),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type(15, weight: 600, color: dim),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The player's button for «Где играет»: its picture follows the device,
/// and it lights up while the music goes anywhere but the phone itself.
class OutputButton extends StatelessWidget {
  const OutputButton({super.key, required this.size, this.accentOn = false});
  final double size;
  final bool accentOn;

  @override
  Widget build(BuildContext context) {
    final out = AudioOutput.instance;
    return ListenableBuilder(
      listenable: out,
      builder: (context, _) {
        final now = out.current;
        final away = now != null && now.kind != OutputKind.speaker;
        final color = away ? (accentOn ? accent : white) : dim;
        return Semantics(
          button: true,
          label: now == null ? 'Где играет' : 'Где играет: ${now.title}',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showOutputSheet(context),
            child: SizedBox(
              width: 50 * size,
              height: 48 * size,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (c, a) => ScaleTransition(
                    scale: Tween(begin: .6, end: 1.0).animate(
                      CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                    ),
                    child: FadeTransition(opacity: a, child: c),
                  ),
                  child: SkinGlyph(
                    key: ValueKey('${outputIcon(now).codePoint}$away'),
                    id: 'output',
                    original: now == null
                        ? appIcon('output')!.glyph
                        : outputIcon(now),
                    size: 23 * size,
                    color: iconPaint('output', color),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
