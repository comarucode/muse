import 'dart:ui' show PlatformDispatcher;

import 'art.dart';

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'data.dart';
import 'skin.dart';

enum CoverStyle { vinyl, tiles, sphere, light, corona, dunes, orbit }

/// Covers are painted once into a bitmap and then only drawn as textures.
/// Painting them live (thousands of dots, gradients, a grain shader) for every
/// tile on every scrolled frame was far too slow.
class CoverCache {
  static const px = 512;

  /// About a megabyte each, so only the recently used ones are kept.
  static const keep = 48;
  static final _images = <(CoverStyle, int), ui.Image>{};
  static final _pending = <(CoverStyle, int), Future<ui.Image>>{};

  static int get length => _images.length;

  static ui.Image? peek(CoverStyle style, int seed) {
    final key = (style, seed);
    final image = _images.remove(key);
    // Put back at the end: the first entry is the least recently used.
    if (image != null) _images[key] = image;
    return image;
  }

  static Future<ui.Image> load(CoverStyle style, int seed) {
    final key = (style, seed);
    final ready = peek(style, seed);
    if (ready != null) return Future.value(ready);
    return _pending[key] ??= () async {
      final recorder = ui.PictureRecorder();
      final size = Size.square(px.toDouble());
      paintCover(Canvas(recorder, Offset.zero & size), size, style, seed);
      final image = await recorder.endRecording().toImage(px, px);
      // Not disposed when evicted: something on screen may still show it.
      _images[key] = image;
      if (_images.length > keep) _images.remove(_images.keys.first);
      _pending.remove(key);
      return image;
    }();
  }
}

/// Monochrome generated artwork, used until the server provides real covers.
class Cover extends StatelessWidget {
  const Cover(
    this.style, {
    super.key,
    this.seed = 1,
    this.size,
    this.radius = 10,
    this.art,
  });

  /// A track's cover: its real artwork when it has one (turned black and
  /// white to stay in the palette), the generated artwork otherwise.
  Cover.track(Track t, {Key? key, double? size, double radius = 10})
    : this(
        t.cover,
        key: key,
        seed: t.id,
        size: size,
        radius: radius,
        art: t.art,
      );

  final CoverStyle style;
  final int seed;
  final double? size;
  final double radius;
  final String? art;

  static Future<void> warmUp() async {}

  Widget _image(ui.Image? image) => image == null
      ? const ColoredBox(color: _black)
      : RawImage(
          image: image,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        );

  Widget _face(ui.Image? generated) {
    final url = art;
    final tone = Skin.i.coverTone;
    final filter = Skin.i.coverFilter;
    // The generated art is drawn in black and white already; tint it only
    // when the theme asks for a colour cast.
    final made =
        filter != null && (tone == CoverTone.accent || tone == CoverTone.sepia)
        ? ColorFiltered(colorFilter: filter, child: _image(generated))
        : _image(generated);
    if (url == null) return made;
    final photo = Image(
      image: CachedArt.of(
        url,
        size == null
            ? null
            : size! * PlatformDispatcher.instance.views.first.devicePixelRatio,
      ),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
        opacity: frame == null ? 0 : 1,
        duration: sync ? Duration.zero : const Duration(milliseconds: 500),
        child: child,
      ),
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // The generated cover shows while the artwork loads or if it fails.
        made,
        filter == null
            ? photo
            : ColorFiltered(colorFilter: filter, child: photo),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    var radius = this.radius * Skin.i.coverRadius;
    if (size != null) radius = min(radius, size! / 2);
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: Skin.i.hairline),
    );
    final cached = CoverCache.peek(style, seed);
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(shape: shape),
          child: cached != null
              ? _face(cached)
              : FutureBuilder<ui.Image>(
                  future: CoverCache.load(style, seed),
                  builder: (_, snap) => _face(snap.data),
                ),
        ),
      ),
    );
  }
}

const _paper = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);

/// Paints a cover into any canvas, for example to bake it into an image.
void paintCover(
  Canvas canvas,
  Size size,
  CoverStyle style,
  int seed, {
  double scale = 1,
}) => _CoverPainter(style, seed, scale).paint(canvas, size);

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.style, this.seed, this.scale);
  final CoverStyle style;
  final int seed;

  /// Device pixels per canvas unit, so the grain keeps a fixed pixel size.
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final rect = Offset.zero & size;
    final rnd = Random(seed * 7919);
    canvas.drawRect(rect, Paint()..color = _black);
    switch (style) {
      case CoverStyle.vinyl:
        _vinyl(canvas, w, rnd);
      case CoverStyle.tiles:
        _tiles(canvas, w, rnd);
      case CoverStyle.sphere:
        _sphere(canvas, w);
      case CoverStyle.light:
        _light(canvas, w, rnd);
      case CoverStyle.corona:
        _corona(canvas, w, rnd);
      case CoverStyle.dunes:
        _dunes(canvas, w, rnd);
      case CoverStyle.orbit:
        _orbit(canvas, w, rnd);
    }
  }

  void _vinyl(Canvas c, double w, Random r) {
    final o = Offset(w * (0.5 + (r.nextDouble() - 0.5) * 0.3), w * 0.56);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.0035;
    for (var i = 0; i < 34; i++) {
      final rad = w * (0.21 + i * 0.022);
      line.strokeWidth = w * (0.0015 + 0.004 * r.nextDouble());
      c.drawCircle(o, rad, line..color = _paper);
    }
    c.drawCircle(o, w * 0.185, Paint()..color = _paper);
    c.drawCircle(
      o,
      w * 0.185,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.006
        ..color = _black,
    );
    c.drawCircle(o, w * 0.02, Paint()..color = _black);
  }

  void _tiles(Canvas c, double w, Random r) {
    final cell = w / 4;
    final fill = Paint()..color = _paper;
    for (var i = 0; i < 16; i++) {
      final box = Rect.fromLTWH(i % 4 * cell, i ~/ 4 * cell, cell, cell);
      final corners = [
        box.topLeft,
        box.topRight,
        box.bottomRight,
        box.bottomLeft,
      ];
      c
        ..save()
        ..clipRect(box, doAntiAlias: false)
        ..drawCircle(corners[r.nextInt(4)], cell, fill)
        ..restore();
    }
  }

  void _sphere(Canvas c, double w) {
    const n = 42;
    final cell = w / n;
    final centre = Offset(w * 0.5, w * 0.5);
    final radius = w * 0.4;
    final light = const Offset(-0.5, -0.62);
    final lz = sqrt(1 - light.dx * light.dx - light.dy * light.dy);
    final paint = Paint()..color = _paper;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final p = Offset((x + 0.5) * cell, (y + 0.5) * cell);
        final d = (p - centre) / radius;
        final q = d.dx * d.dx + d.dy * d.dy;
        if (q >= 1) continue;
        final nz = sqrt(1 - q);
        final lit = max(0.0, d.dx * light.dx + d.dy * light.dy + nz * lz);
        c.drawCircle(p, cell * 0.56 * pow(lit, 0.75), paint);
      }
    }
  }

  void _light(Canvas c, double w, Random r) {
    var x = 0.0;
    while (x < w) {
      final bar = w * (0.012 + r.nextDouble() * 0.05);
      final top = w * (0.1 + r.nextDouble() * 0.75);
      c.drawRect(
        Rect.fromLTWH(x, top, bar * 0.62, w - top),
        Paint()..color = _paper,
      );
      x += bar;
    }
  }

  void _corona(Canvas c, double w, Random r) {
    for (var i = 0; i < 40; i++) {
      c.drawCircle(
        Offset(r.nextDouble() * w, r.nextDouble() * w),
        w * (0.002 + r.nextDouble() * 0.003),
        Paint()..color = _paper,
      );
    }
    final o = Offset(w * 0.5, w * 0.47);
    c.drawCircle(o, w * 0.34, Paint()..color = _paper);
    c.drawCircle(o, w * 0.305, Paint()..color = _black);
  }

  void _dunes(Canvas c, double w, Random r) {
    c.drawCircle(
      Offset(w * (0.3 + r.nextDouble() * 0.4), w * 0.3),
      w * 0.09,
      Paint()..color = _paper,
    );
    for (var i = 0; i < 6; i++) {
      final base = w * (0.42 + i * 0.1);
      final amp = w * (0.06 + 0.02 * i);
      final ph = r.nextDouble() * 6;
      final path = Path()..moveTo(0, w);
      final crest = Path();
      for (var s = 0; s <= 60; s++) {
        final x = w * s / 60;
        final y =
            base +
            amp * sin(s / 60 * 5 + ph) +
            amp * 0.4 * sin(s / 60 * 11 + ph * 2);
        path.lineTo(x, y);
        s == 0 ? crest.moveTo(x, y) : crest.lineTo(x, y);
      }
      path.lineTo(w, w);
      c.drawPath(path, Paint()..color = _black);
      c.drawPath(
        crest,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.004
          ..color = _paper,
      );
    }
  }

  void _orbit(Canvas c, double w, Random r) {
    final o = Offset(w * 0.5, w * 0.5);
    final tilt = r.nextDouble() * pi;
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(tilt);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.005;
    for (var i = 0; i < 14; i++) {
      final k = cos(i / 14 * pi);
      line.color = _paper;
      c.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: w * 0.78,
          height: w * 0.78 * k.abs().clamp(0.02, 1.0),
        ),
        line,
      );
    }
    c.drawCircle(
      Offset.zero,
      w * 0.39,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.008
        ..color = _paper,
    );
    c.restore();
    c.drawCircle(o, w * 0.03, Paint()..color = _paper);
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.style != style || old.seed != seed;
}
