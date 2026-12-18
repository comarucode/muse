import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../downloads.dart';
import '../theme.dart';
import '../motion.dart';

import 'dart:io' show Platform;
import 'dart:math' as math;

class DownloadButton extends StatelessWidget {
  const DownloadButton(
    this.tracks, {
    super.key,
    this.batch = false,
    this.round = false,
  });
  final List<Track> tracks;
  final bool batch, round;
  @override
  Widget build(BuildContext context) {
    final d = Downloads.instance;
    final items = tracks.where((t) => t.live && !t.locked).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final done = items.where((t) => d.saved.containsKey(t.id)).length;
        final busy = items.any((t) => d.queue.containsKey(t.id));
        final active = items.any((t) => d.active == t.id);
        final error = items
            .map((t) => d.errors[t.id])
            .whereType<String>()
            .firstOrNull;
        final complete = done == items.length;
        final text = complete
            ? 'Скачано'
            : busy
            ? (d.paused || d.offline || d.missing
                  ? 'Пауза'
                  : active || batch
                  ? 'Скачивание'
                  : 'В очереди')
            : error != null
            ? 'Повторить'
            : 'Скачать';
        final progress = (done + (active ? d.progress : 0)) / items.length;
        final symbol = _DownloadMark(
          key: ValueKey(batch ? 'batch' : items.first.id),
          tray: round,
          busy: busy,
          complete: complete,
          failed: error != null,
          progress: progress.clamp(0, 1),
          waiting: d.paused || d.offline || d.missing || !active,
        );
        return Tooltip(
          message: busy
              ? '${d.status(d.active != null && active ? d.active! : items.first.id)} · Отменить'
              : complete
              ? 'Удалить с устройства'
              : error ?? text,
          child: Pressable(
            depth: round ? .095 : .025,
            onTap: () async {
              if (busy) {
                d.cancel(items);
                return;
              }
              if (complete) {
                if (await _removeMenu(
                  context,
                  batch ? 'Удалить скачанное?' : 'Удалить с устройства?',
                  batch
                      ? 'Локальные копии · ${items.length}'
                      : items.first.title,
                ))
                  try {
                    await d.remove(items);
                  } on Exception {
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Не удалось удалить часть файлов'),
                        ),
                      );
                  }
              } else {
                d.add(items);
                if (d.offline || d.paused || d.missing)
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        d.missing
                            ? 'Очередь ждёт SD-карту'
                            : 'В очереди. Загрузки приостановлены в настройках',
                      ),
                    ),
                  );
              }
            },
            child: Container(
              height: round ? 54 : 48,
              width: round
                  ? 54
                  : batch
                  ? 256
                  : null,
              padding: EdgeInsets.symmetric(
                horizontal: round
                    ? 0
                    : batch
                    ? 20
                    : 9,
              ),
              decoration: round
                  ? BoxDecoration(
                      color: tone(0.098),
                      shape: BoxShape.circle,
                      border: Border.all(color: hairline),
                    )
                  : batch
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: hairline),
                    )
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox.square(dimension: 25, child: symbol),
                  if (batch && !round) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: Text(
                          text,
                          key: ValueKey(text),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type(14, weight: 600),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$done/${items.length}',
                      style: type(13, color: dim, tabular: true),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

String _volume(int bytes) {
  if (bytes >= 1073741824)
    return '${(bytes / 1073741824).toStringAsFixed(1)} ГБ';
  if (bytes > 0 && bytes < 1048576) return '${(bytes / 1024).ceil()} КБ';
  return '${(bytes / 1048576).toStringAsFixed(bytes == 0 ? 0 : 1)} МБ';
}

class _Selector extends StatelessWidget {
  const _Selector(this.labels, this.value, this.choose);
  final List<String> labels;
  final int value;
  final ValueChanged<int> choose;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: ink,
      borderRadius: BorderRadius.circular(26),
      border: Border.all(color: hairline),
    ),
    child: LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 330),
            curve: Curves.easeOutCubic,
            left: box.maxWidth * value / labels.length,
            width: box.maxWidth / labels.length,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: ShapeDecoration(shape: StadiumBorder(), color: white),
            ),
          ),
          Row(
            children: [
              for (int i = 0; i < labels.length; i++)
                Expanded(
                  child: Semantics(
                    selected: value == i,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => choose(i),
                      child: Container(
                        height: 39,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: type(
                              13,
                              weight: 620,
                              color: value == i ? ink : dim,
                            ),
                            child: Text(labels[i]),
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
  );
}

class DownloadSettings extends StatelessWidget {
  const DownloadSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final d = Downloads.instance;
    Widget card(List<Widget> children) => Container(
      padding: const EdgeInsets.all(17),
      margin: const EdgeInsets.only(bottom: 15),
      decoration: BoxDecoration(
        color: tone(0.069),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: shade(0.086)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(5, 9, 0, 10),
      child: Text(text, style: type(19, weight: 690, spacing: -.4)),
    );
    Widget quality(bool wifi) {
      final value = wifi ? d.wifiQuality : d.mobileQuality;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MIcon(
                wifi ? CupertinoIcons.wifi : Icons.signal_cellular_alt_rounded,
                size: 21,
                color: white,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  wifi ? 'Wi-Fi' : 'Мобильная сеть',
                  style: type(16, weight: 610),
                ),
              ),
              if (d.connected && wifi == d.wifi)
                Text('Сейчас', style: type(12, color: dim)),
            ],
          ),
          const SizedBox(height: 13),
          _Selector(const ['Экономия', 'Баланс', 'Максимум'], value, (v) {
            if (wifi) {
              d.wifiQuality = v;
            } else {
              d.mobileQuality = v;
            }
            d.update();
          }),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 230),
            child: Text(
              const [
                'Минимальный размер файла',
                'Ближайшее к 128 кбит/с',
                'Самый высокий доступный битрейт',
              ][value],
              key: ValueKey(value),
              style: type(12.5, color: dim),
            ),
          ),
        ],
      );
    }

    Widget storage(bool card) {
      final disabled = card && d.card == null;
      final selected = card == d.useCard;
      final free = card ? d.cardFree : d.phoneFree;
      final used = card ? d.cardBytes : d.bytes - d.cardBytes;
      return Semantics(
        selected: selected,
        button: true,
        enabled: !disabled,
        child: Opacity(
          opacity: disabled ? .48 : 1,
          child: InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: disabled
                ? null
                : () {
                    d.useCard = card;
                    d.update();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  MIcon(
                    card
                        ? Icons.sd_card_outlined
                        : CupertinoIcons.device_phone_portrait,
                    size: 24,
                    color: white,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card ? 'SD-карта' : 'Память телефона',
                          style: type(16, weight: 610),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          disabled
                              ? 'Карта недоступна'
                              : [
                                  _volume(used),
                                  if (free > 0) 'свободно ${_volume(free)}',
                                ].join('  ·  '),
                          style: type(12, color: dim),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 23,
                    height: 23,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? accent : Colors.transparent,
                      border: Border.all(
                        color: selected ? accent : faint,
                        width: 1.5,
                      ),
                    ),
                    child: selected
                        ? MIcon(
                            CupertinoIcons.check_mark,
                            size: 15,
                            color: onAccent,
                            keepColor: true,
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        foregroundColor: white,
        surfaceTintColor: Colors.transparent,
        title: Text('Загрузки', style: type(18, weight: 650)),
      ),
      body: ListenableBuilder(
        listenable: d,
        builder: (context, _) {
          final total = d.bytes;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              18,
              8,
              18,
              MediaQuery.paddingOf(context).bottom + 32,
            ),
            children: [
              card([
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Скачано треков · ${d.saved.values.where((t) => t.endpoint?.startsWith('local:') != true).length}',
                            style: type(14, color: dim),
                          ),
                          const SizedBox(height: 5),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _volume(total),
                              style: type(
                                37,
                                weight: 730,
                                spacing: -1.6,
                                tabular: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: white,
                      ),
                      child: MIcon(
                        CupertinoIcons.arrow_down_to_line,
                        size: 26,
                        color: ink,
                      ),
                    ),
                  ],
                ),
                if (d.limit > 0) ...[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: (total / 1048576 / d.limit).clamp(0, 1),
                      minHeight: 5,
                      color: white,
                      backgroundColor: hairline,
                    ),
                  ),
                ],
              ]),
              heading('Качество звука'),
              card([
                quality(true),
                Divider(height: 34, color: hairline),
                quality(false),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 0, 6, 14),
                child: Text(
                  'Для каждого нового трека Muse выбирает подходящий вариант из доступных у источника.',
                  style: type(13, color: dim, height: 1.35),
                ),
              ),
              heading('Куда сохранять'),
              card([
                storage(false),
                // An iPhone has no memory card to offer.
                if (!Platform.isIOS) ...[
                  Divider(color: hairline, height: 14),
                  storage(true),
                ],
              ]),
              if (!Platform.isIOS)
                Padding(
                  padding: const EdgeInsets.fromLTRB(5, 0, 6, 14),
                  child: Text(
                    d.missing
                        ? 'Очередь ждёт SD-карту. Можно выбрать память телефона.'
                        : 'Уже скачанные треки останутся на своём месте.',
                    style: type(13, color: dim),
                  ),
                ),
              heading('Управление'),
              card([
                Text('Лимит загрузок', style: type(16, weight: 610)),
                const SizedBox(height: 12),
                _Selector(
                  const ['512 МБ', '1 ГБ', '4 ГБ', 'Нет'],
                  [512, 1024, 4096, 0].indexOf(d.limit).clamp(0, 3),
                  (i) {
                    d.limit = [512, 1024, 4096, 0][i];
                    d.update();
                  },
                ),
                const SizedBox(height: 10),
                for (final mode in [true, false])
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: white,
                    activeThumbColor: ink,
                    inactiveTrackColor: tone(0.192),
                    inactiveThumbColor: white,
                    trackOutlineColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    title: Text(
                      mode ? 'Только скачанное' : 'Пауза загрузок',
                      style: type(15, weight: 540),
                    ),
                    subtitle: Text(
                      mode
                          ? 'Пропускать треки без локальной копии'
                          : 'В очереди · ${d.queue.length}',
                      style: type(12, color: dim),
                    ),
                    value: mode ? d.offline : d.paused,
                    onChanged: (v) {
                      if (mode) {
                        d.offline = v;
                      } else {
                        d.paused = v;
                      }
                      if (v) d.stop();
                      d.update();
                    },
                  ),
                if (d.queue.isNotEmpty)
                  TextButton(
                    onPressed: () => d.cancel(d.queue.values.toList()),
                    child: Text('Отменить очередь', style: type(14)),
                  ),
              ]),
              Builder(
                builder: (anchor) => TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0x1aff5555),
                    padding: const EdgeInsets.symmetric(
                      vertical: 17,
                      horizontal: 12,
                    ),
                    foregroundColor: const Color(0xffff7777),
                    disabledForegroundColor: const Color(0x66ff7777),
                  ),
                  onPressed: d.saved.isEmpty
                      ? null
                      : () async {
                          if (await _removeMenu(
                            anchor,
                            'Удалить все треки?',
                            d.queue.isEmpty
                                ? 'На устройстве · ${_volume(total)}'
                                : 'Очередь тоже будет отменена',
                          )) {
                            try {
                              await d.clearAll();
                            } on Exception {
                              if (context.mounted)
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Не удалось удалить часть файлов',
                                    ),
                                  ),
                                );
                            }
                          }
                        },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const MIcon(CupertinoIcons.trash, size: 19),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Удалить все скачанные треки',
                          style: type(15, weight: 610).copyWith(
                            color: d.saved.isEmpty
                                ? const Color(0x66ff7777)
                                : const Color(0xffff7777),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DownloadMark extends StatelessWidget {
  final bool tray;
  const _DownloadMark({
    required this.tray,
    super.key,
    required this.busy,
    required this.complete,
    required this.failed,
    required this.progress,
    required this.waiting,
  });
  final bool busy, complete, failed, waiting;
  final double progress;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: progress),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (context, amount, _) {
        final ring = busy || (complete && amount < .999);
        final target = ring
            ? 1.0
            : complete
            ? 2.0
            : 0.0;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: target),
          duration: const Duration(milliseconds: 370),
          curve: Curves.easeInOutCubic,
          builder: (_, phase, _) => Stack(
            alignment: Alignment.center,
            children: [
              if (ring || phase > 0 && phase < 2)
                SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                    value: amount,
                    strokeWidth: 1.9,
                    strokeCap: StrokeCap.round,
                    color: white,
                    backgroundColor: faint,
                  ),
                ),
              if (busy && !waiting && progress == 0 && phase >= .999)
                const _Connecting()
              else if (failed && !busy && phase == 0)
                MIcon(CupertinoIcons.arrow_clockwise, size: 23, color: dim)
              else
                CustomPaint(
                  size: const Size.square(25),
                  painter: _ArrowMorph(phase, waiting && busy, tray),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _ArrowMorph extends CustomPainter {
  const _ArrowMorph(this.phase, this.waiting, this.tray);
  final bool tray;
  final double phase;
  final bool waiting;
  @override
  bool shouldRepaint(_ArrowMorph old) =>
      old.phase != phase || old.waiting != waiting || old.tray != tray;
  @override
  void paint(Canvas c, Size size) {
    c.translate(12.5, 12.5);
    final t = phase.clamp(0.0, 1.0);
    final done = (phase - 1).clamp(0.0, 1.0);
    final stroke = Paint()
      ..color = Color.lerp(tray ? white : dim, white, t)!
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.9;
    if (tray && t < 1) {
      c.drawPath(
        Path()
          ..moveTo(-9, 4)
          ..lineTo(-9, 6)
          ..quadraticBezierTo(-9, 9, -6, 9)
          ..lineTo(6, 9)
          ..quadraticBezierTo(9, 9, 9, 6)
          ..lineTo(9, 4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.9
          ..color = white.withValues(alpha: 1 - t),
      );
      c.translate(0, -2 * (1 - t));
    } else if (t < 1)
      c.drawCircle(
        Offset.zero,
        10.4 + .6 * t,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.85
          ..color = dim.withValues(alpha: .62 * (1 - t)),
      );
    if (done > 0) {
      c.drawCircle(Offset.zero, 3.8 + 7.9 * done, Paint()..color = white);
      final tick = Path()
        ..moveTo(-4.7, .1)
        ..lineTo(-1.3, 3.6)
        ..lineTo(5, -3.6);
      final metric = tick.computeMetrics().first;
      c.drawPath(
        metric.extractPath(0, metric.length * done),
        stroke
          ..color = ink
          ..strokeWidth = 2.1,
      );
      return;
    }
    final drop = math.sin(math.pi * t) * 1.6;
    final y = 4.8 * (1 - t) + drop;
    final spread = 4.2 * (1 - t);
    c.drawPath(
      Path()
        ..moveTo(-spread, y - spread)
        ..lineTo(0, y)
        ..lineTo(spread, y - spread),
      stroke,
    );
    final width = 1.9 + 5.9 * t;
    final height = 10 - 2.2 * t;
    if (waiting && t > .65) {
      final gap = (t - .65) / .35 * 2.7;
      for (final sign in [-1, 1]) {
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(sign * (width + gap) / 4, drop),
              width: (width - gap) / 2,
              height: height,
            ),
            const Radius.circular(1),
          ),
          Paint()..color = stroke.color,
        );
      }
    } else {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(0, drop),
            width: width,
            height: height,
          ),
          Radius.circular(1 + t),
        ),
        Paint()..color = stroke.color,
      );
    }
  }
}

Future<bool> _removeMenu(
  BuildContext context,
  String title,
  String subtitle,
) async {
  final box = context.findRenderObject()! as RenderBox;
  final anchor = box.localToGlobal(box.size.center(Offset.zero));
  return await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Закрыть',
        barrierColor: veil(0.267),
        transitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (ctx, animation, secondary) {
          final screen = MediaQuery.sizeOf(ctx);
          final inset = MediaQuery.paddingOf(ctx);
          final width = math.min(284.0, screen.width - 32);
          final left = (anchor.dx - width / 2).clamp(
            16.0,
            screen.width - width - 16,
          );
          final above = anchor.dy > screen.height * .5;
          final pivot = Alignment(
            2 * (anchor.dx - left) / width - 1,
            above ? 1 : -1,
          );
          final reveal = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          final gap = box.size.height / 2 + 6;
          return Stack(
            children: [
              Positioned(
                left: left,
                width: width,
                top: above ? null : anchor.dy + gap,
                bottom: above ? screen.height - anchor.dy + gap : null,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(0, above ? .21 : -.21),
                    end: Offset.zero,
                  ).animate(reveal),
                  child: ScaleTransition(
                    alignment: pivot,
                    scale: Tween(begin: .08, end: 1.0).animate(reveal),
                    child: FadeTransition(
                      opacity: reveal,
                      child: Material(
                        color: tone(0.078),
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(26),
                          side: BorderSide(color: hairline),
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight:
                                (above
                                    ? anchor.dy - inset.top
                                    : screen.height -
                                          anchor.dy -
                                          inset.bottom) -
                                gap -
                                8,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  style: type(17, weight: 650),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: type(13, color: dim),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    for (final remove in [false, true]) ...[
                                      if (remove) const SizedBox(width: 8),
                                      Expanded(
                                        child: Material(
                                          color: remove ? white : tone(0.161),
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: InkWell(
                                            onTap: () =>
                                                Navigator.pop(ctx, remove),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 13,
                                                    horizontal: 6,
                                                  ),
                                              child: Text(
                                                remove ? 'Удалить' : 'Отмена',
                                                textAlign: TextAlign.center,
                                                style: type(
                                                  14,
                                                  weight: 600,
                                                  color: remove ? ink : white,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ) ??
      false;
}

class _Connecting extends StatefulWidget {
  const _Connecting();
  @override
  State<_Connecting> createState() => _ConnectingState();
}

class _ConnectingState extends State<_Connecting>
    with SingleTickerProviderStateMixin {
  late final beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1120),
  )..repeat();
  @override
  void dispose() {
    beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: beat,
    builder: (_, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < 3; i++)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 1),
            width: 2.1,
            height:
                3 +
                7 *
                    math
                        .pow(math.sin(math.pi * (beat.value - i * .17)), 2)
                        .toDouble(),
            decoration: BoxDecoration(
              color: white,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    ),
  );
}
