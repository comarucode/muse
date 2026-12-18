import 'download_ui.dart';

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import '../heart.dart';
import '../imports.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cover.dart';
import '../data.dart';
import '../lyrics.dart';
import '../motion.dart';
import '../output.dart';
import '../player.dart';
import '../playlists.dart';
import '../sound.dart';
import '../streaming.dart';
import '../theme.dart';
import 'library.dart';
import 'output_sheet.dart' show outputIcon, showOutputSheet;

/// What can be done with a track: opened by holding a finger on it.
Future<void> showTrackActions(BuildContext context, Track track) {
  Haptics.mediumImpact();
  final player = PlayerScope.of(context);
  return showMuseSheet(
    context,
    (_) => _TrackSheet(track, player, () => chooseArtist(context, track)),
    scroll: false,
  );
}

/// Sends a link to the song through the system's share sheet.
Future<void> shareTrack(Track t) async {
  final link = await Streaming.linkFor(t);
  final text = '${t.artist} — ${t.title}${link == null ? '' : '\n$link'}';
  try {
    await const MethodChannel('muse/share').invokeMethod('text', text);
  } catch (e) {
    debugPrint('muse: cannot share: $e');
  }
}

Future<void> showMuseSheet(
  BuildContext context,
  WidgetBuilder child, {
  bool scroll = true,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: veil(0.6),
  elevation: 0,
  showDragHandle: false,
  sheetAnimationStyle: const AnimationStyle(
    duration: Duration(milliseconds: 360),
    reverseDuration: Duration(milliseconds: 255),
  ),
  builder: (c) {
    final body = child(c);
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(c).height * .84,
        maxWidth: 560,
      ),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Skin.i.radius(34)),
        ),
        border: Border.fromBorderSide(
          BorderSide(color: shade(0.22), width: .7),
        ),
      ),
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.viewPaddingOf(c).bottom +
            MediaQuery.viewInsetsOf(c).bottom +
            12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 3,
            margin: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: faint,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Flexible(child: scroll ? SingleChildScrollView(child: body) : body),
        ],
      ),
    );
  },
);

Widget panelHeading(BuildContext context, String title, {String? hint}) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(23, 0, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: type(25, weight: 700, spacing: -1)),
                if (hint != null) Text(hint, style: type(13, color: dim)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Закрыть',
            onPressed: () => Navigator.pop(context),
            icon: MIcon(CupertinoIcons.xmark, size: 19, color: dim),
          ),
        ],
      ),
    );

Widget _choice(String label, bool selected, VoidCallback tap) => Semantics(
  selected: selected,
  button: true,
  child: Pressable(
    onTap: () {
      Haptics.selectionClick();
      tap();
    },
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 230),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      decoration: BoxDecoration(
        color: selected ? white : ink,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: selected ? white : shade(0.251)),
      ),
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          style: type(15, weight: 600, color: selected ? ink : dim),
        ),
      ),
    ),
  ),
);

Future<void> showSleepTimer(BuildContext context) => showMuseSheet(
  context,
  (_) => const AnimatedSize(
    duration: Duration(milliseconds: 400),
    curve: Curves.easeInOut,
    alignment: Alignment.topCenter,
    child: _SleepPanel(),
  ),
);

class _SleepPanel extends StatefulWidget {
  const _SleepPanel();
  @override
  State<_SleepPanel> createState() => _SleepState();
}

class _SleepState extends State<_SleepPanel> {
  int minutes = 30;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void choose(int n) {
    if (n == minutes) return;
    Haptics.selectionClick();
    setState(() => minutes = n);
  }

  @override
  Widget build(BuildContext context) {
    final p = PlayerScope.of(context);
    if (p.sleeping)
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (_, a, child) => Opacity(
          opacity: a,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - a)),
            child: child,
          ),
        ),
        child: _RunningSleep(p),
      );
    final side = math.min(MediaQuery.sizeOf(context).height * .29, 224.0);
    void point(Offset pos) {
      final delta = pos - Offset(side / 2, side / 2);
      if (delta.distance < side * .24) return;
      final angle = (delta.direction + math.pi / 2) % (2 * math.pi);
      choose(5 * (angle * 12 / math.pi).round().clamp(1, 24));
    }

    void apply({bool end = false}) {
      Haptics.mediumImpact();
      p.sleep(
        after: end ? null : Duration(minutes: minutes),
        endOfTrack: end,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        panelHeading(context, 'Таймер сна'),
        Semantics(
          label: 'Минуты',
          value: '$minutes',
          increasedValue: '${minutes + 5}',
          decreasedValue: '${minutes - 5}',
          onIncrease: minutes < 120 ? () => choose(minutes + 5) : null,
          onDecrease: minutes > 5 ? () => choose(minutes - 5) : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => point(d.localPosition),
            onPanStart: (d) => point(d.localPosition),
            onPanUpdate: (d) => point(d.localPosition),
            child: SizedBox.square(
              dimension: side,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: minutes / 120),
                duration: const Duration(milliseconds: 310),
                curve: Curves.easeOutCubic,
                builder: (_, v, child) =>
                    CustomPaint(painter: _Dial(v), child: child),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MIcon(
                          CupertinoIcons.moon_stars_fill,
                          size: 20,
                          color: white,
                        ),
                        Text(
                          '$minutes',
                          style: type(
                            48,
                            tabular: true,
                            weight: 650,
                            height: 1.18,
                            spacing: -2,
                          ),
                        ),
                        Text(
                          'МИН',
                          style: type(10, weight: 600, color: dim, spacing: 2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final n in [10, 20, 30, 60])
                _choice('$n', minutes == n, () => choose(n)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Pressable(
            onTap: () => apply(),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Text(
                'Запустить на $minutes мин',
                style: type(16, weight: 650, color: onAccent),
              ),
            ),
          ),
        ),
        TextButton(
          onPressed: () => apply(end: true),
          child: Text('После этой песни', style: type(15, weight: 500)),
        ),
      ],
    );
  }
}

class _RunningSleep extends StatelessWidget {
  const _RunningSleep(this.player);
  final Player player;
  @override
  Widget build(BuildContext context) {
    final p = player;
    final end = p.sleepAfterTrack;
    final held = p.heldSleep != null;
    final left = p.remainingSleep;
    final seconds = (left.inMilliseconds / 1000).ceil();
    final span = end ? p.duration : p.sleepTotal;
    final portion = (left.inMilliseconds / math.max(1, span.inMilliseconds))
        .clamp(0.0, 1.0);
    final side = math.min(
      246.0,
      math.min(
        MediaQuery.sizeOf(context).width * .71,
        MediaQuery.sizeOf(context).height * .342,
      ),
    );
    final until = p.sleepAt;
    String pair(int n) => n.toString().padLeft(2, '0');
    final value = end && !p.canSeek
        ? '–:––'
        : '${seconds >= 3600 ? "${seconds ~/ 3600}:" : ""}${pair(seconds ~/ 60 % 60)}:${pair(seconds % 60)}';
    final status = end
        ? 'До конца трека'
        : held
        ? 'Таймер на паузе'
        : seconds <= 10
        ? 'Звук затихает'
        : 'До остановки';
    Widget adjust(String label, int n) => Expanded(
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: tone(0.101),
          foregroundColor: white,
          minimumSize: const Size(0, 51),
        ),
        onPressed: n < 0 && seconds <= 300
            ? null
            : () {
                Haptics.selectionClick();
                p.extendSleep(n);
              },
        child: Text(
          label,
          style: type(
            15,
            weight: 620,
            color: n < 0 && seconds <= 300 ? faint : white,
            tabular: true,
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        panelHeading(context, 'Таймер сна'),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: portion),
          duration: const Duration(milliseconds: 620),
          curve: Curves.easeOutCubic,
          builder: (_, v, child) =>
              CustomPaint(painter: _NightDial(v), child: child),
          child: SizedBox.square(
            dimension: side,
            child: Center(
              child: SizedBox(
                width: side * .72,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MIcon(
                      held
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.moon_stars_fill,
                      color: white,
                      size: side * .104,
                    ),
                    SizedBox(height: side * .035),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        key: const ValueKey('countdown'),
                        style: type(
                          side * .208,
                          weight: 650,
                          spacing: -1.6,
                          tabular: true,
                        ),
                      ),
                    ),
                    SizedBox(height: side * .025),
                    Text(
                      status,
                      style: type(12.5, color: dim, weight: 520),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 15),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 21),
          child: Text(
            end
                ? p.current.title
                : until == null
                ? 'Отсчёт приостановлен'
                : 'Пауза в ${pair(until.hour)}:${pair(until.minute)}  ·  Затухание 10 с',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type(14, color: dim, tabular: true),
          ),
        ),
        const SizedBox(height: 17),
        if (!end)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 23),
            child: Row(
              children: [
                adjust('−5 мин', -5),
                const SizedBox(width: 12),
                IconButton.filled(
                  tooltip: held ? 'Продолжить отсчёт' : 'Приостановить отсчёт',
                  style: IconButton.styleFrom(
                    backgroundColor: white,
                    foregroundColor: ink,
                    fixedSize: const Size.square(58),
                  ),
                  onPressed: p.holdSleep,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 210),
                    child: MIcon(
                      held
                          ? CupertinoIcons.play_fill
                          : CupertinoIcons.pause_fill,
                      key: ValueKey(held),
                      size: 23,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                adjust('+5 мин', 5),
              ],
            ),
          ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () {
            p.sleep();
            Navigator.pop(context);
          },
          child: Text('Выключить таймер', style: type(16, weight: 580)),
        ),
      ],
    );
  }
}

class _NightDial extends CustomPainter {
  const _NightDial(this.progress);
  final double progress;
  @override
  bool shouldRepaint(_NightDial old) => progress != old.progress;
  @override
  void paint(Canvas c, Size s) {
    final center = s.center(Offset.zero), r = s.width / 2 - 9;
    final paint = Paint()..strokeCap = StrokeCap.round;
    const start = -math.pi / 2;
    final sweep = 2 * math.pi * progress;
    final bounds = Rect.fromCircle(center: center, radius: r);
    c.drawCircle(
      center,
      r,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = hairline,
    );
    c.drawArc(bounds, start, sweep, false, paint..color = white);
    for (int i = 0; i < 60; i++) {
      final a = start + math.pi * i / 30;
      final v = Offset.fromDirection(a);
      c.drawLine(
        center + v * (r - 10),
        center + v * (r - (i % 5 == 0 ? 19 : 14)),
        paint
          ..strokeWidth = i % 5 == 0 ? 1.8 : 1.2
          ..color = i / 60 < progress ? dim : hairline,
      );
    }
    final tip = center + Offset.fromDirection(start + sweep, r);
    c.drawCircle(
      tip,
      8,
      paint
        ..style = PaintingStyle.fill
        ..color = white,
    );
    c.drawCircle(tip, 3, paint..color = ink);
  }
}

class _Dial extends CustomPainter {
  const _Dial(this.value);
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 9;
    final center = size.center(Offset.zero);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(
      center,
      r,
      pen
        ..strokeWidth = 2
        ..color = hairline,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      pen
        ..strokeWidth = 3
        ..color = white,
    );
    for (int i = 0; i < 96; i++) {
      final a = math.pi * 2 * i / 96 - math.pi / 2;
      final u = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        center + u * (r - 9),
        center + u * (r - (i % 4 == 0 ? 18 : 12)),
        pen
          ..strokeWidth = i % 4 == 0 ? 1.5 : 1
          ..color = i / 96 <= value ? white : faint,
      );
    }
    final end =
        center + Offset.fromDirection(value * 2 * math.pi - math.pi / 2, r);
    canvas.drawCircle(
      end,
      8,
      pen
        ..style = PaintingStyle.fill
        ..color = white,
    );
    canvas.drawCircle(end, 3, pen..color = ink);
  }

  @override
  bool shouldRepaint(_Dial old) => old.value != value;
}

Future<void> showTone(BuildContext context) {
  final player = PlayerScope.of(context);
  return showMuseSheet(context, (_) => _TonePanel(player));
}

Widget _bands() => ListenableBuilder(
  listenable: Sound.instance,
  builder: (context, _) {
    final sound = Sound.instance;
    final tone = sound.tone;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: LayoutBuilder(
            builder: (context, box) {
              final step = box.maxWidth / 5;
              return SizedBox(
                height: 190,
                child: Stack(
                  children: [
                    Positioned.fill(
                      top: 26,
                      bottom: 28,
                      child: TweenAnimationBuilder<List<double>>(
                        duration: Duration(
                          milliseconds: tone == Tone.custom ? 80 : 350,
                        ),
                        curve: Curves.easeOutCubic,
                        tween: _Gains(List.filled(5, 0.0), [
                          for (final f in Sound.hz) sound.gain(f),
                        ]),
                        builder: (_, v, _) => CustomPaint(painter: _Curve(v)),
                      ),
                    ),
                    for (final (i, hz) in Sound.hz.indexed)
                      Positioned(
                        left: i * step,
                        width: step,
                        top: 0,
                        bottom: 0,
                        child: Semantics(
                          label: '${hz.toInt()} Гц',
                          value: '${sound.gain(hz)} дБ',
                          increasedValue:
                              '${(sound.gain(hz) + .5).clamp(-6, 6)} дБ',
                          decreasedValue:
                              '${(sound.gain(hz) - .5).clamp(-6, 6)} дБ',
                          onIncrease: () =>
                              sound.adjust(i, sound.gain(hz) + .5),
                          onDecrease: () =>
                              sound.adjust(i, sound.gain(hz) - .5),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragStart: (d) =>
                                sound.adjust(i, (94 - d.localPosition.dy) / 10),
                            onVerticalDragUpdate: (d) =>
                                sound.adjust(i, (94 - d.localPosition.dy) / 10),
                            onTapUp: (d) =>
                                sound.adjust(i, (94 - d.localPosition.dy) / 10),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _db(sound.gain(hz)),
                                  style: type(13, weight: 600, tabular: true),
                                ),
                                Text(
                                  hz < 1000
                                      ? '${hz.toInt()}'
                                      : '${hz ~/ 1000}k',
                                  style: type(13, color: dim),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              for (final t in Tone.values)
                if (t != Tone.custom || sound.hasCustom)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _choice(t.label, tone == t, () => sound.choose(t)),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Перетаскивай точки для настройки звука',
          textAlign: TextAlign.center,
          style: type(12, color: dim),
        ),
        const SizedBox(height: 10),
      ],
    );
  },
);

String _db(double v) =>
    '${v > 0 ? '+' : ''}${v.toStringAsFixed(v % 1 == 0 ? 0 : 1)}';

class _Gains extends Tween<List<double>> {
  _Gains(List<double> a, List<double> b) : super(begin: a, end: b);
  @override
  List<double> lerp(double t) =>
      List.generate(5, (i) => begin![i] + (end![i] - begin![i]) * t);
}

class _Curve extends CustomPainter {
  _Curve(this.v);
  final List<double> v;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 5, mid = size.height / 2;
    final paint = Paint()
      ..color = hairline
      ..strokeWidth = 1;
    for (final y in [mid - 60, mid, mid + 60]) {
      canvas.drawLine(Offset(w / 2, y), Offset(size.width - w / 2, y), paint);
    }
    final path = Path();
    for (int i = 0; i < 5; i++) {
      final x = w * (i + .5), y = mid - v[i] * 10;
      canvas.drawLine(Offset(x, mid - 60), Offset(x, mid + 60), paint);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.cubicTo(x - w / 2, mid - v[i - 1] * 10, x - w / 2, y, x, y);
      }
    }
    canvas.drawPath(
      path,
      paint
        ..color = white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (int i = 0; i < 5; i++) {
      final p = Offset(w * (i + .5), mid - v[i] * 10);
      canvas.drawCircle(
        p,
        8,
        paint
          ..style = PaintingStyle.fill
          ..color = ink,
      );
      canvas.drawCircle(p, 6, paint..color = white);
    }
  }

  @override
  bool shouldRepaint(_Curve old) => !listEquals(v, old.v);
}

/// A yes-or-no question before something that cannot be undone.
Future<bool> confirm(BuildContext context, String question, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ink,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: shade(0.2)),
        ),
        content: Text(question, style: type(17, weight: 600, height: 1.35)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Отмена', style: type(15, color: dim)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes, style: type(15, weight: 700)),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for a playlist name. Null if cancelled.
Future<String?> askName(BuildContext context, [String? current]) {
  var name = current ?? '';
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: ink,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: shade(0.2)),
      ),
      title: Text(
        current == null ? 'Новый плейлист' : 'Название',
        style: type(20, weight: 700),
      ),
      content: TextFormField(
        initialValue: current,
        autofocus: true,
        maxLength: 40,
        style: type(17),
        cursorColor: white,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (v) => name = v,
        onFieldSubmitted: (v) => Navigator.pop(context, v),
        decoration: InputDecoration(
          hintText: 'Название',
          hintStyle: type(17, color: faint),
          counterText: '',
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: hairline),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: white),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Отмена', style: type(15, color: dim)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, name),
          child: Text(
            current == null ? 'Создать' : 'Сохранить',
            style: type(15, weight: 700),
          ),
        ),
      ],
    ),
  );
}

/// Title and artist for one of the user's own files.
Future<(String, String)?> askTrackNames(BuildContext context, Track t) {
  var title = t.title, artist = t.artist;
  InputDecoration field(String hint) => InputDecoration(
    labelText: hint,
    labelStyle: type(13, color: faint),
    counterText: '',
    enabledBorder: UnderlineInputBorder(
      borderSide: BorderSide(color: hairline),
    ),
    focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: white)),
  );
  return showDialog<(String, String)>(
    context: context,
    useRootNavigator: true,
    builder: (context) => AlertDialog(
      backgroundColor: ink,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: shade(0.2)),
      ),
      title: Text('Свой трек', style: type(20, weight: 700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            initialValue: t.title,
            autofocus: true,
            maxLength: 120,
            style: type(17),
            cursorColor: white,
            onChanged: (v) => title = v,
            decoration: field('Название'),
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: t.artist,
            maxLength: 120,
            style: type(17),
            cursorColor: white,
            onChanged: (v) => artist = v,
            onFieldSubmitted: (_) => Navigator.pop(context, (title, artist)),
            decoration: field('Исполнитель'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Отмена', style: type(15, color: dim)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, (title, artist)),
          child: Text('Сохранить', style: type(15, weight: 700)),
        ),
      ],
    ),
  );
}

class _TrackSheet extends StatefulWidget {
  const _TrackSheet(this.track, this.player, this.openAuthor);
  final VoidCallback openAuthor;
  final Track track;
  final Player player;

  @override
  State<_TrackSheet> createState() => _TrackSheetState();
}

class _TrackSheetState extends State<_TrackSheet> {
  bool choosing = false;
  bool tuning = false;
  bool shifting = false;
  Track get track => widget.track;
  Widget row(IconData icon, String label, VoidCallback tap, {bool? checked}) =>
      Pressable(
        depth: .025,
        onTap: () {
          Haptics.selectionClick();
          tap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          child: Row(
            children: [
              MIcon(icon, color: dim, size: 21),
              const SizedBox(width: 17),
              Expanded(
                child: Text(
                  label,
                  style: type(16, weight: 500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (checked != null)
                MIcon(
                  checked
                      ? CupertinoIcons.check_mark_circled_solid
                      : CupertinoIcons.add_circled,
                  color: checked ? white : dim,
                  size: 22,
                ),
            ],
          ),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final lists = Playlists.instance;
    void close() => Navigator.pop(context);
    return ListenableBuilder(
      listenable: Listenable.merge([lists, player, LyricsPrefs.instance]),
      builder: (context, _) => AnimatedSize(
        alignment: Alignment.bottomCenter,
        duration: const Duration(milliseconds: 285),
        curve: Curves.easeOutQuart,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            if (tuning)
              _TonePanel(player, back: () => setState(() => tuning = false))
            else if (shifting)
              LyricsShiftPanel(
                track,
                back: () => setState(() => shifting = false),
              )
            else if (choosing) ...[
              Row(
                children: [
                  IconButton(
                    tooltip: 'Назад',
                    onPressed: () => setState(() => choosing = false),
                    icon: MIcon(
                      CupertinoIcons.chevron_left,
                      color: white,
                      size: 20,
                    ),
                  ),
                  Expanded(
                    child: Text('В плейлист', style: type(22, weight: 700)),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: close,
                    icon: MIcon(CupertinoIcons.xmark, color: dim, size: 18),
                  ),
                ],
              ),
              row(CupertinoIcons.plus, 'Новый плейлист', () async {
                final name = await askName(context);
                if (name != null && name.trim().isNotEmpty)
                  lists.create(name.trim(), track);
              }),
              for (final p in lists.all)
                row(
                  CupertinoIcons.music_note_list,
                  p.name,
                  () => lists.flip(p.id, track),
                  checked: lists.contains(p.id, track),
                ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 5, 12, 19),
                child: Row(
                  children: [
                    Cover.track(track, size: 64, radius: 15),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type(
                              19,
                              weight: 700,
                              height: 1.13,
                              spacing: -.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type(14, color: dim),
                          ),
                        ],
                      ),
                    ),
                    DownloadButton([track]),
                    LikeButton(track, size: 26),
                  ],
                ),
              ),
              if (player.current.id == track.id) _MusicLevel(player),
              for (final entry in [
                if (player.infoFor(track).provider case final provider?)
                  ('Источник', provider),
                if (player.infoFor(track).format case final format?)
                  ('Кодек', format),
              ])
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    22,
                    0,
                    22,
                    entry.$1 == 'Кодек' ? 16 : 10,
                  ),
                  child: Row(
                    children: [
                      MIcon(
                        entry.$1 == 'Кодек'
                            ? CupertinoIcons.waveform
                            : CupertinoIcons.globe,
                        size: 15,
                        color: dim,
                      ),
                      const SizedBox(width: 7),
                      Text(entry.$1, style: type(13, color: dim)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          entry.$2,
                          textAlign: TextAlign.end,
                          style: type(13, weight: 550),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  for (final (icon, label, tap)
                      in <(IconData, String, VoidCallback)>[
                        (
                          CupertinoIcons.music_note_list,
                          'Плейлист',
                          () => setState(() => choosing = true),
                        ),
                        (
                          CupertinoIcons.dot_radiowaves_left_right,
                          'Волна',
                          () {
                            close();
                            player.radio(track);
                          },
                        ),
                        (
                          CupertinoIcons.share,
                          'Поделиться',
                          () {
                            close();
                            shareTrack(track);
                          },
                        ),
                      ])
                    Expanded(
                      child: Pressable(
                        onTap: tap,
                        child: Column(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: shade(0.302)),
                              ),
                              child: MIcon(icon, size: 22, color: white),
                            ),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(label, style: type(13, weight: 550)),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              Divider(height: 32, color: hairline, indent: 22, endIndent: 22),
              if (player.current.id == track.id)
                Pressable(
                  onTap: () {
                    Haptics.selectionClick();
                    setState(() => tuning = true);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        MIcon(
                          CupertinoIcons.slider_horizontal_3,
                          color: dim,
                          size: 21,
                        ),
                        const SizedBox(width: 17),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Эквалайзер', style: type(16, weight: 550)),
                              Text(
                                'Скорость воспроизведения',
                                style: type(12, color: dim),
                              ),
                            ],
                          ),
                        ),
                        Text('${player.rate}×', style: type(14, weight: 650)),
                        const SizedBox(width: 8),
                        MIcon(
                          CupertinoIcons.chevron_right,
                          color: dim,
                          size: 15,
                        ),
                      ],
                    ),
                  ),
                ),
              if (player.current.id == track.id)
                Pressable(
                  onTap: () {
                    Haptics.selectionClick();
                    setState(() => shifting = true);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        MIcon(CupertinoIcons.text_quote, color: dim, size: 21),
                        const SizedBox(width: 17),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Сдвиг текста',
                                style: type(16, weight: 550),
                              ),
                              Text(
                                'Если слова спешат или опаздывают',
                                style: type(12, color: dim),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          shiftLabel(LyricsPrefs.instance.shiftOf(track)),
                          style: type(14, weight: 650),
                        ),
                        const SizedBox(width: 8),
                        MIcon(
                          CupertinoIcons.chevron_right,
                          color: dim,
                          size: 15,
                        ),
                      ],
                    ),
                  ),
                ),
              if (player.current.id == track.id)
                Pressable(
                  onTap: () {
                    final root = Navigator.of(
                      context,
                      rootNavigator: true,
                    ).context;
                    Navigator.pop(context);
                    unawaited(showOutputSheet(root));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 13,
                    ),
                    child: ListenableBuilder(
                      listenable: AudioOutput.instance,
                      builder: (_, _) {
                        final now = AudioOutput.instance.current;
                        return Row(
                          children: [
                            MIcon(outputIcon(now), color: dim, size: 21),
                            const SizedBox(width: 17),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Где играет',
                                    style: type(16, weight: 550),
                                  ),
                                  Text(
                                    'Телефон, наушники, Bluetooth',
                                    style: type(12, color: dim),
                                  ),
                                ],
                              ),
                            ),
                            if (now != null)
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 120,
                                ),
                                child: Text(
                                  now.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(14, weight: 650),
                                ),
                              ),
                            const SizedBox(width: 8),
                            MIcon(
                              CupertinoIcons.chevron_right,
                              color: dim,
                              size: 15,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              if (player.current.id != track.id) ...[
                row(CupertinoIcons.text_insert, 'Играть следующим', () {
                  player.playNext(track);
                  close();
                }),
                row(CupertinoIcons.text_append, 'Добавить в очередь', () {
                  player.addToQueue(track);
                  close();
                }),
              ],
              if (Imports.isLocal(track))
                row(CupertinoIcons.pencil, 'Изменить название', () async {
                  final names = await askTrackNames(context, track);
                  if (names == null) return;
                  await Imports.instance.rename(track, names.$1, names.$2);
                  close();
                }),
              row(CupertinoIcons.person, 'Об артисте', () {
                close();
                widget.openAuthor();
              }),
            ],
          ],
        ),
      ),
    );
  }
}

/// `+0,3 с`, `−1,5 с` or `0 с`.
String shiftLabel(Duration d) {
  final s = d.inMilliseconds / 1000;
  if (s == 0) return '0 с';
  final v = s.abs().toStringAsFixed(1).replaceAll('.', ',');
  return '${s > 0 ? '+' : '−'}$v с';
}

/// Moves a song's text earlier or later, for this song only.
class LyricsShiftPanel extends StatelessWidget {
  const LyricsShiftPanel(this.track, {super.key, this.back});
  final Track track;
  final VoidCallback? back;

  @override
  Widget build(BuildContext context) {
    final prefs = LyricsPrefs.instance;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final now = prefs.shiftOf(track);
        void by(int ms) {
          Haptics.selectionClick();
          prefs.setShift(
            track,
            prefs.shiftOf(track) + Duration(milliseconds: ms),
          );
        }

        Widget step(String label, int ms) => Expanded(
          child: Semantics(
            button: true,
            label:
                '${ms > 0 ? 'Раньше' : 'Позже'} на ${shiftLabel(Duration(milliseconds: ms.abs())).substring(1)}',
            excludeSemantics: true,
            child: Pressable(
              onTap: () => by(ms),
              child: Column(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: shade(0.302)),
                    ),
                    child: Text(label, style: type(15, weight: 650)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    ms > 0 ? 'раньше' : 'позже',
                    style: type(12, color: dim),
                  ),
                ],
              ),
            ),
          ),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (back != null)
                  IconButton(
                    tooltip: 'Назад',
                    onPressed: back,
                    icon: MIcon(
                      CupertinoIcons.chevron_left,
                      color: white,
                      size: 20,
                    ),
                  )
                else
                  const SizedBox(width: 22),
                Expanded(
                  child: Text('Сдвиг текста', style: type(22, weight: 700)),
                ),
                IconButton(
                  tooltip: 'Закрыть',
                  onPressed: () => Navigator.pop(context),
                  icon: MIcon(CupertinoIcons.xmark, color: dim, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(shiftLabel(now), style: type(44, weight: 750, spacing: -1.5)),
            const SizedBox(height: 4),
            Text(
              now == Duration.zero
                  ? 'Текст идёт как есть'
                  : now > Duration.zero
                  ? 'Текст идёт раньше музыки'
                  : 'Текст идёт позже музыки',
              style: type(13, color: dim),
            ),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  step('−0,5', -500),
                  step('−0,1', -100),
                  step('+0,1', 100),
                  step('+0,5', 500),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AnimatedOpacity(
              opacity: now == Duration.zero ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: TextButton(
                onPressed: now == Duration.zero
                    ? null
                    : () {
                        Haptics.selectionClick();
                        prefs.setShift(track, Duration.zero);
                      },
                child: Text('Сбросить', style: type(15, weight: 600)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
              child: Text(
                'Запоминается для этой песни',
                textAlign: TextAlign.center,
                style: type(12, color: faint),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TonePanel extends StatefulWidget {
  const _TonePanel(this.player, {this.back});
  final Player player;
  final VoidCallback? back;
  @override
  State<_TonePanel> createState() => _TonePanelState();
}

class _TonePanelState extends State<_TonePanel> {
  bool tempo = false;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.player, Sound.instance]),
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(7, 0, 8, 14),
          child: Row(
            children: [
              if (widget.back != null)
                IconButton(
                  tooltip: 'Назад',
                  onPressed: widget.back,
                  icon: MIcon(
                    CupertinoIcons.chevron_left,
                    color: white,
                    size: 19,
                  ),
                )
              else
                const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Эквалайзер',
                  style: type(24, weight: 700, spacing: -.8),
                ),
              ),
              IconButton(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.pop(context),
                icon: MIcon(CupertinoIcons.xmark, size: 18, color: dim),
              ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: tone(0.09),
            borderRadius: BorderRadius.circular(26),
          ),
          child: Stack(
            children: [
              AnimatedAlign(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                alignment: tempo ? Alignment.centerRight : Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: .5,
                  child: Container(
                    height: 40,
                    decoration: BoxDecoration(
                      color: white,
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final v in [false, true])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: v == tempo,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            Haptics.selectionClick();
                            setState(() => tempo = v);
                          },
                          child: SizedBox(
                            height: 40,
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 180),
                                style: type(
                                  14,
                                  weight: 650,
                                  color: v == tempo ? ink : dim,
                                ),
                                child: Text(v ? 'Скорость' : 'Частоты'),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 230),
            child: tempo
                ? _TempoPanel(widget.player)
                : Sound.instance.available
                ? _bands()
                : Padding(
                    key: const ValueKey('no-bands'),
                    padding: const EdgeInsets.fromLTRB(26, 18, 26, 26),
                    child: Text(
                      'На iPhone система не даёт приложениям менять частоты '
                      'потоковой музыки, поэтому здесь работает только скорость',
                      textAlign: TextAlign.center,
                      style: type(14, color: dim, height: 1.4),
                    ),
                  ),
          ),
        ),
      ],
    ),
  );
}

class _TempoPanel extends StatelessWidget {
  const _TempoPanel(this.player);
  final Player player;
  static const names = [
    'Замедленная',
    'Обычная',
    'Слегка ускоренная',
    'Быстрая',
    'Максимальная',
  ];
  @override
  Widget build(BuildContext context) {
    final index = Player.rates.indexOf(player.rate);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 180,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: index.toDouble()),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeInOutCubic,
            builder: (_, value, child) =>
                CustomPaint(painter: _RateDial(value), child: child),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 48),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Column(
                    key: ValueKey(index),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${player.rate}×',
                        style: type(
                          44,
                          weight: 700,
                          spacing: -2,
                          tabular: true,
                        ),
                      ),
                      Text(
                        names[index],
                        style: type(14, color: dim, weight: 550),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final (i, rate) in Player.rates.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    label: '${names[i]}, $rate×',
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (rate != player.rate) {
                          Haptics.selectionClick();
                          player.changeRate(rate);
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 210),
                        curve: Curves.easeOutCubic,
                        height: 48,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: i == index ? white : tone(0.078),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: i == index ? white : hairline,
                          ),
                        ),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$rate×',
                              style: type(
                                14,
                                weight: 650,
                                tabular: true,
                                color: i == index ? ink : white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('Скорость воспроизведения', style: type(13, color: dim)),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _RateDial extends CustomPainter {
  const _RateDial(this.value);
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(128.0, size.width / 2 - 9);
    final origin = Offset(size.width / 2, 24 + radius);
    final pen = Paint()..strokeCap = StrokeCap.round;
    Offset direction(double v) =>
        Offset.fromDirection(math.pi * (1.04 + .92 * v));
    for (int i = 0; i <= 48; i++) {
      final v = i / 48;
      final major = i % 12 == 0;
      final u = direction(v);
      final w = (1 - (v * 4 - value).abs() * 3).clamp(0.0, 1.0);
      pen
        ..color = Color.lerp(
          v * 4 <= value ? tone(0.729) : tone(0.271),
          white,
          w,
        )!
        ..strokeWidth = major ? 2.5 : 1.55;
      canvas.drawLine(
        origin + u * radius,
        origin + u * (radius - (major ? 15 : 7) - 4 * w),
        pen,
      );
    }
    final pointer = direction(value / 4);
    canvas.drawCircle(
      origin + pointer * (radius + 10),
      3.3,
      pen..color = white,
    );
  }

  @override
  bool shouldRepaint(_RateDial old) => old.value != value;
}

class _MusicLevel extends StatelessWidget {
  const _MusicLevel(this.player);
  final Player player;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: player.volume,
    builder: (_, level, child) {
      final percent = '${(level * 100).round()}%';
      return Container(
        margin: const EdgeInsets.fromLTRB(17, 0, 17, 15),
        padding: const EdgeInsets.fromLTRB(4, 10, 14, 2),
        decoration: BoxDecoration(
          color: tone(0.078),
          border: Border.all(color: hairline),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Громкость Muse', style: type(14, weight: 620)),
                  ),
                  Text(percent, style: type(14, weight: 650, tabular: true)),
                ],
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: level == 0
                      ? 'Включить звук Muse'
                      : 'Выключить звук Muse',
                  onPressed: player.muteMusic,
                  icon: MIcon(
                    level == 0
                        ? CupertinoIcons.speaker_slash_fill
                        : level < .5
                        ? CupertinoIcons.speaker_1_fill
                        : CupertinoIcons.speaker_3_fill,
                    color: white,
                    size: 19,
                  ),
                ),
                Expanded(
                  child: Semantics(
                    label: 'Громкость Muse',
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 5,
                        activeTrackColor: white,
                        inactiveTrackColor: tone(0.255),
                        thumbColor: white,
                        overlayColor: hairline,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 12,
                        ),
                      ),
                      child: Slider(
                        value: level,
                        onChanged: player.setVolume,
                        semanticFormatterCallback: (v) =>
                            '${(v * 100).round()}%',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
