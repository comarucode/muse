import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../orb.dart';
import '../theme.dart';
import '../store.dart';

enum Weather { off, snow, stars }

class WaveStyle {
  const WaveStyle({
    this.photo,
    this.weather = Weather.off,
    this.shade = .48,
    this.density = .56,
    this.crop = Alignment.center,
  });
  final String? photo;
  final Weather weather;
  final double shade, density;
  final Alignment crop;
  static final current = ValueNotifier(const WaveStyle());
  WaveStyle change({
    Weather? weather,
    double? shade,
    double? density,
    Alignment? crop,
  }) => WaveStyle(
    photo: photo,
    weather: weather ?? this.weather,
    shade: shade ?? this.shade,
    density: density ?? this.density,
    crop: crop ?? this.crop,
  );
  WaveStyle withPhoto(String? path) =>
      WaveStyle(photo: path, weather: weather, shade: shade, density: density);
  static Future<String> directory() async =>
      (await Store.channel.invokeMethod<String>('filesDir'))!;
  static Future<void> load() async {
    try {
      final data = await Store.read('wave_style');
      if (data is! Map) return;
      final file = data['file'];
      String? path;
      if (file is String && RegExp(r'^wave-[0-9]+\.png$').hasMatch(file)) {
        final candidate = '${await directory()}/$file';
        if (await File(candidate).exists()) path = candidate;
      }
      double number(String key, double fallback, [double low = 0]) =>
          ((data[key] as num?)?.toDouble() ?? fallback).clamp(low, 1.0);
      current.value = WaveStyle(
        photo: path,
        weather: Weather.values.asNameMap()[data['weather']] ?? Weather.off,
        shade: number('shade', .48),
        density: number('density', .56),
        crop: Alignment(number('x', 0, -1), number('y', 0, -1)),
      );
    } catch (_) {}
  }

  Future<void> save() async {
    final root = await directory();
    final old = current.value.photo;
    final tmp = File('$root/wave_style.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'file': photo?.split('/').last,
        'weather': weather.name,
        'shade': shade,
        'density': density,
        'x': crop.x,
        'y': crop.y,
      }),
      flush: true,
    );
    await tmp.rename('$root/wave_style.json');
    current.value = this;
    if (old != null && old != photo) await discard(old);
  }

  static Future<void> discard(String path) async {
    try {
      await File(path).delete();
      await FileImage(File(path)).evict();
    } catch (_) {}
  }

  static Future<String?> pick() async {
    final src = await const MethodChannel('muse/share')
        .invokeMethod<String>('wavePhoto');
    if (src == null) return null;
    if (src == 'error') throw const FormatException();
    final temp = File(src);
    ui.ImmutableBuffer? bytes;
    ui.ImageDescriptor? desc;
    ui.Codec? codec;
    ui.Image? image;
    try {
      bytes = await ui.ImmutableBuffer.fromFilePath(src);
      desc = await ui.ImageDescriptor.encoded(bytes);
      final ratio = min(1.0, 2160 / max(desc.width, desc.height));
      codec = await desc.instantiateCodec(
        targetWidth: max(1, (desc.width * ratio).round()),
        targetHeight: max(1, (desc.height * ratio).round()),
      );
      image = (await codec.getNextFrame()).image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw const FormatException();
      final dest = File(
        '${await directory()}/wave-${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await dest.writeAsBytes(png.buffer.asUint8List(), flush: true);
      return dest.path;
    } finally {
      image?.dispose();
      codec?.dispose();
      desc?.dispose();
      bytes?.dispose();
      try {
        await temp.delete();
      } catch (_) {}
    }
  }
}

class WaveBackdrop extends StatelessWidget {
  const WaveBackdrop(this.style, {super.key});
  final WaveStyle style;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ColoredBox(
      color: ink,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (style.photo != null) ...[
            RepaintBoundary(
              child: Image.file(
                File(style.photo!),
                alignment: style.crop,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(),
              ),
            ),
            ColoredBox(color: ink.withValues(alpha: .14 + .75 * style.shade)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x66000000),
                    Colors.transparent,
                    Color(0x90000000),
                    Color(0xe5000000),
                  ],
                  stops: [0, .32, .72, 1],
                ),
              ),
            ),
          ],
          if (style.weather != Weather.off &&
              !MediaQuery.disableAnimationsOf(context))
            RepaintBoundary(child: _Sky(style)),
        ],
      ),
    ),
  );
}

class _Sky extends StatefulWidget {
  const _Sky(this.style);
  final WaveStyle style;
  @override
  State<_Sky> createState() => _SkyState();
}

class _SkyState extends State<_Sky> with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 60),
  )..repeat();
  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _WeatherPainter(clock, widget.style));
}

class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.clock, this.style) : super(repaint: clock);
  final Animation<double> clock;
  final WaveStyle style;
  static final random = Random(87);
  static final seeds = List.generate(
    145,
    (_) => (
      random.nextDouble(),
      random.nextDouble(),
      random.nextDouble(),
      random.nextDouble(),
    ),
  );
  @override
  bool shouldRepaint(_WeatherPainter old) =>
      style != old.style || clock != old.clock;
  @override
  void paint(Canvas canvas, Size s) {
    final snow = style.weather == Weather.snow;
    final t = clock.value;
    final count = (snow ? 24 + 120 * style.density : 20 + 64 * style.density)
        .round();
    final paint = Paint();
    final scale = (s.width / 360).clamp(.45, 1.5);
    canvas.save();
    canvas.clipRect(Offset.zero & s);
    for (int i = 0; i < count; i++) {
      final (a, b, z, k) = seeds[i];
      final y = snow ? (b + t * (2 + (z * 6).floor())) % 1 : b;
      final x = snow
          ? a * s.width + sin(2 * pi * (k + t * (3 + i % 4))) * 16 * scale
          : a * s.width;
      final flicker = .5 + .5 * sin(2 * pi * (b + t * (7 + i % 9)));
      final alpha =
          (snow ? .15 + .52 * z : .12 + .5 * z * flicker) *
          sin(pi * y).clamp(0, 1);
      final point = Offset(x, y * s.height);
      if (snow && z > .82)
        canvas.drawCircle(
          point,
          4 * scale,
          paint..color = white.withValues(alpha: alpha * .1),
        );
      canvas.drawCircle(
        point,
        scale * (snow ? .52 + 1.35 * z * z : .34 + .74 * z),
        paint..color = white.withValues(alpha: alpha),
      );
    }
    if (!snow) {
      final total = 6 + (style.density * 18).round();
      for (int i = 0; i < total; i++) {
        final (a, b, z, k) = seeds[i + 54];
        final u = ((t * total - i + total) % total) / (.31 + .16 * k);
        if (u >= 1) continue;
        final head = Offset(
          (.14 + .95 * a - .48 * u) * s.width,
          (.04 + .56 * b + .29 * u) * s.height,
        );
        final tail =
            head + Offset(.23 * s.width, -.14 * s.height) * (.55 + z * .55);
        final bright = white.withValues(alpha: .86 * sin(pi * u));
        canvas.drawLine(
          head,
          tail,
          Paint()
            ..strokeWidth = 1.35 * scale
            ..shader = ui.Gradient.linear(head, tail, [
              bright,
              Colors.transparent,
            ]),
        );
        canvas.drawCircle(head, 1.6 * scale, paint..color = bright);
      }
    }
    canvas.restore();
  }
}

class WaveEditor extends StatefulWidget {
  const WaveEditor({super.key});
  @override
  State<WaveEditor> createState() => _WaveEditorState();
}

class _WaveEditorState extends State<WaveEditor> {
  WaveStyle style = WaveStyle.current.value;
  bool busy = false;
  String? draft;
  @override
  void dispose() {
    if (draft != null) WaveStyle.discard(draft!);
    super.dispose();
  }

  Future<void> pick() async {
    setState(() => busy = true);
    try {
      final path = await WaveStyle.pick();
      if (path == null) return;
      if (!mounted) {
        await WaveStyle.discard(path);
        return;
      }
      if (draft != null) WaveStyle.discard(draft!);
      draft = path;
      setState(() => style = style.withPhoto(path));
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось открыть фото. Попробуйте JPG или PNG до 32 МБ',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await style.save();
      if (style.photo == draft) draft = null;
      if (mounted) {
        setState(() => busy = false);
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить фон')),
        );
      }
    }
  }

  Widget slider(String name, double v, ValueChanged<double> change) => Column(
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(name, style: type(15, weight: 550)),
          Text(
            '${(100 * v).round()}%',
            style: type(14, color: dim, tabular: true),
          ),
        ],
      ),
      Slider(
        value: v,
        activeColor: white,
        inactiveColor: hairline,
        onChanged: change,
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final ratio = (screen.height / screen.width).clamp(1.7, 2.5);
    final width = min(212.0, screen.height * .46 / ratio);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: ink,
        appBar: AppBar(
          backgroundColor: ink,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            icon: const Icon(CupertinoIcons.chevron_left, color: white),
          ),
          title: Text('Фон Muse Wave', style: type(17, weight: 650)),
          centerTitle: true,
          actions: [
            TextButton(
              onPressed: busy ? null : save,
              child: Text(
                'Готово',
                style: type(15, weight: 650, color: busy ? dim : white),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 25),
              children: [
                Center(
                  child: Container(
                    width: width,
                    height: width * ratio,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.circular(26),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(color: hairline),
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanUpdate: style.photo == null
                          ? null
                          : (d) => setState(
                              () => style = style.change(
                                crop: Alignment(
                                  (style.crop.x - d.delta.dx * 3 / width).clamp(
                                    -1,
                                    1,
                                  ),
                                  (style.crop.y - d.delta.dy * 2 / width).clamp(
                                    -1,
                                    1,
                                  ),
                                ),
                              ),
                            ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          WaveBackdrop(style),
                          IgnorePointer(
                            child: FittedBox(
                              fit: BoxFit.contain,
                              child: SizedBox(
                                width: 360,
                                height: 360 * ratio,
                                child: Column(
                                  children: [
                                    const SizedBox(height: 64),
                                    const SizedBox.square(
                                      dimension: 360,
                                      child: Orb(),
                                    ),
                                    Text(
                                      'Muse Wave',
                                      style: type(
                                        34,
                                        weight: 800,
                                        spacing: -1.4,
                                      ),
                                    ),
                                    Text(
                                      'Поток без конца под ваш вкус',
                                      style: type(14, color: dim),
                                    ),
                                    const SizedBox(height: 20),
                                    const CircleAvatar(
                                      radius: 32,
                                      backgroundColor: white,
                                      child: Icon(
                                        CupertinoIcons.play_fill,
                                        color: ink,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: white,
                          foregroundColor: ink,
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: pick,
                        icon: busy
                            ? const CupertinoActivityIndicator(color: ink)
                            : const Icon(CupertinoIcons.photo, size: 20),
                        label: Text(
                          style.photo == null
                              ? 'Выбрать фото'
                              : 'Заменить фото',
                          style: type(15, weight: 650, color: ink),
                        ),
                      ),
                    ),
                    if (style.photo != null)
                      IconButton(
                        tooltip: 'Убрать фото',
                        onPressed: () =>
                            setState(() => style = style.withPhoto(null)),
                        icon: const Icon(CupertinoIcons.trash, color: white),
                      ),
                  ],
                ),
                if (style.photo != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Сдвигайте фото в окне предпросмотра',
                    textAlign: TextAlign.center,
                    style: type(12, color: dim),
                  ),
                ],
                const SizedBox(height: 21),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    color: const Color(0xff171717),
                  ),
                  child: Row(
                    children: [
                      for (final e in Weather.values)
                        Expanded(
                          child: Semantics(
                            selected: style.weather == e,
                            button: true,
                            child: GestureDetector(
                              onTap: () => setState(
                                () => style = style.change(weather: e),
                              ),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: style.weather == e
                                      ? white
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(23),
                                ),
                                child: Text(
                                  ['Без эффекта', 'Снег', 'Звёзды'][e.index],
                                  style: type(
                                    13,
                                    weight: 600,
                                    color: style.weather == e ? ink : dim,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (style.weather != Weather.off)
                  slider(
                    'Интенсивность',
                    style.density,
                    (v) => setState(() => style = style.change(density: v)),
                  ),
                if (style.photo != null)
                  slider(
                    'Затемнение',
                    style.shade,
                    (v) => setState(() => style = style.change(shade: v)),
                  ),
                TextButton(
                  onPressed: () => setState(() => style = const WaveStyle()),
                  child: Text(
                    'Вернуть чёрный фон',
                    style: type(14, color: dim),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
