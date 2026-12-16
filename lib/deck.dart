import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'deck_specs.dart';
import 'theme.dart';
import 'skin_icons.dart';

class DeckArt {
  final String title, artist;
  final List<String> next;
  final double progress;
  final bool playing, liked, shuffle, repeat;
  final ui.Image? image;
  final int seconds;
  DeckArt(
    this.title,
    this.artist,
    this.next,
    this.progress,
    this.seconds,
    this.playing,
    this.liked,
    this.shuffle,
    this.repeat,
    this.image,
  );
  Future<ui.Image> draw(int index) async {
    final (w, h, keys, cx, cy, span, _) = designs[index];
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(2);
    // Home screen widgets wear the theme: its background and its text colour
    // (swapped on the light designs). The stock theme keeps the old tones.
    final stock =
        Skin.i.background.toARGB32() == 0xFF000000 &&
        Skin.i.text.toARGB32() == 0xFFFFFFFF;
    final black = stock
            ? const Color(0xff0a0a0c)
            : Skin.i.background.withValues(alpha: 1),
        paper = stock
            ? const Color(0xfff1f0eb)
            : Skin.i.text.withValues(alpha: 1),
        white = stock ? const Color(0xFFFFFFFF) : paper,
        dim = white.withValues(alpha: Skin.i.dimAlpha),
        faint = white.withValues(alpha: Skin.i.faintAlpha);
    const grey = Color(0xff99999f), steel = Color(0xff222226);
    final fg = [4, 8, 12].contains(index) ? black : white;
    final bg = fg == white ? black : paper;
    Paint paint(Color color) => Paint()
      ..color = color
      ..isAntiAlias = true;
    RRect rr(double x, double y, double a, double b, double r) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, a, b), Radius.circular(r));
    void box(double x, double y, double a, double b, double r, Color color) =>
        c.drawRRect(rr(x, y, a, b, r), paint(color));
    void dot(double x, double y, double r, Color color) =>
        c.drawCircle(Offset(x, y), r, paint(color));
    void line(
      double x,
      double y,
      double a,
      double b,
      double width,
      Color color,
    ) => c.drawLine(
      Offset(x, y),
      Offset(a, b),
      paint(color)
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
    void text(
      String s,
      double x,
      double y,
      double size,
      double max, {
      Color? color,
      int weight = 600,
      bool center = false,
      int lines = 1,
      double spacing = 0,
      String? family,
      String? package,
    }) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style:
              type(
                size,
                weight: weight,
                color: color ?? fg,
                height: 1.13,
                spacing: spacing,
              ).copyWith(
                fontFamily: family,
                fontFamilyFallback: const ['sans-serif'],
                package: package,
              ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: max);
      p.paint(c, Offset(center ? x - p.width / 2 : x, y));
    }

    void art(double x, double y, double a, double b, double r) {
      c.save();
      c.clipRRect(rr(x, y, a, b, r));
      final pic = image;
      if (pic != null) {
        final src = Size(pic.width.toDouble(), pic.height.toDouble());
        final dest = Size(a, b);
        final fit = applyBoxFit(BoxFit.cover, src, dest);
        c.drawImageRect(
          pic,
          Alignment.center.inscribe(fit.source, Offset.zero & src),
          Rect.fromLTWH(x, y, a, b),
          Paint()..filterQuality = FilterQuality.medium,
        );
      } else {
        c.translate(x, y);
        c.scale(a / 160, b / 160);
        c.drawRect(
          const Rect.fromLTWH(0, 0, 160, 160),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xff13141c), Color(0xff717785), Color(0xffe6e3db)],
            ).createShader(const Rect.fromLTWH(0, 0, 160, 160)),
        );
        final rng = math.Random(7);
        for (int j = 0; j < 90; j++) {
          dot(
            rng.nextDouble() * 160,
            rng.nextDouble() * 95,
            rng.nextDouble() * .8,
            white,
          );
        }
        dot(104, 51, 24, paper);
        for (int j = 0; j < 5; j++) {
          final path = Path()..moveTo(0, 160);
          for (int i = 0; i <= 160; i++) {
            path.lineTo(
              i.toDouble(),
              86 +
                  12.0 * j +
                  14 * math.sin(i * .038 + j * 2) +
                  7 * math.sin(i * .095 + j) +
                  2 * math.cos(i * .36) +
                  rng.nextDouble() * 2,
            );
          }
          path.lineTo(160, 160);
          path.close();
          c.drawPath(
            path,
            paint(Color.lerp(const Color(0xff636773), black, j / 4)!),
          );
        }
      }
      c.restore();
    }

    void shade(double x, double y, double a, double b, Color top, Color low) {
      final area = Rect.fromLTWH(x, y, a, b);
      c.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, low],
          ).createShader(area),
      );
    }

    void ring(
      double x,
      double y,
      double r,
      Color color,
      double width, [
      double fraction = 1,
    ]) {
      c.drawArc(
        Rect.fromCircle(center: Offset(x, y), radius: r),
        -math.pi / 2,
        2 * math.pi * fraction,
        false,
        paint(color)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    void bar(double x, double y, double length, Color color) {
      line(x, y, x + length, y, 2, color.withAlpha(55));
      line(x, y, x + length * progress, y, 2, color);
      dot(x + length * progress, y, 2.4, color);
    }

    void waves(double x, double y, double length, double amp, int count) {
      final random = math.Random(18);
      for (int j = 0; j < count; j++) {
        final hh = (.18 + .82 * random.nextDouble()) * amp;
        final xx = x + j * length / count;
        line(
          xx,
          y - hh,
          xx,
          y + hh,
          2.3,
          j / count <= progress ? white : const Color(0xff55555b),
        );
      }
    }

    void song(
      double x,
      double y,
      double length,
      double size, {
      bool center = false,
    }) {
      text(
        title,
        x,
        y,
        size,
        length,
        center: center,
        weight: 730,
        spacing: -.35,
      );
      text(
        artist,
        x,
        y + size * 1.22 + 2,
        size * .76,
        length,
        center: center,
        color: fg.withAlpha(170),
        weight: 450,
      );
    }

    final time = clock(Duration(seconds: (seconds * progress).floor()));
    final length = clock(Duration(seconds: seconds));
    final radius = [0, 1, 5, 9].contains(index) ? h / 2 : 24.0;
    c.clipRRect(rr(0, 0, w, h, radius));
    box(0, 0, w, h, radius, bg);
    double playSize = 42, iconSize = 18;
    switch (index) {
      case 0:
        art(0, 0, w, h, 40);
        box(0, 0, w, h, 40, const Color(0x87000000));
        ring(40, 40, 35, hairline, 2.4);
        ring(40, 40, 35, white, 2.4, progress);
        playSize = 45;
      case 1:
        box(4, 4, 72, 72, 36, steel);
        box(84, 4, 72, 72, 36, steel);
        playSize = 66;
        iconSize = 27;
      case 2:
        art(0, 0, w, h, 0);
        shade(0, 0, w, h, const Color(0x10000000), const Color(0xda000000));
        song(13, 104, 82, 15);
        bar(14, 147, 73, white);
        playSize = 44;
      case 3:
        for (int j = 0; j < 18; j++) {
          ring(
            80,
            68,
            31 + j * 1.8,
            j % 3 == 0 ? const Color(0xff39393e) : steel,
            .8,
          );
        }
        art(50, 38, 60, 60, 30);
        ring(80, 68, 62, white, 1.8, progress);
        text(title, 80, 136, 13, 135, center: true);
        playSize = 32;
      case 4:
        for (int j = 0; j < 4; j++) {
          box(
            17 + 6.0 * j,
            14 + 4.0 * j,
            66 - 12.0 * j,
            59,
            12,
            Color.lerp(black, paper, .78 - j * .14)!,
          );
        }
        art(14, 21, 61, 61, 14);
        text('LOVE', 91, 28, 16, 68, weight: 850, spacing: -.6);
        text('MUSE', 92, 49, 10, 60, spacing: 2);
        text(title, 15, 88, 132 / 9, 133, weight: 750);
        playSize = 44;
        iconSize = 25;
      case 5:
        art(9, 13, 54, 54, 27);
        song(71, 23, 71, 13);
        playSize = 40;
      case 6:
        text('MUSE  /  FM', 17, 12, 11, 120, spacing: 2);
        text(time, 185, 12, 11, 45, color: dim);
        for (int i = 0; i < 43; i++) {
          double x = 17 + i * 4.9;
          line(x, 39, x, 39 + (i % 7 == 0 ? 19 : 8), 1.2, grey);
        }
        final dial = 17 + progress * 206;
        line(dial, 33, dial, 60, 3, white);
        text(title, 120, 66, 19, 214, center: true, weight: 700);
        text(artist, 120, 89, 12, 200, center: true, color: dim);
        playSize = 42;
      case 7:
        box(0, 0, w, h, 24, const Color(0xff363639));
        box(10, 10, 220, 95, 16, paper);
        text('A', 20, 17, 15, 22, color: black, weight: 850);
        text(title, 123, 17, 14, 164, color: black, center: true, weight: 720);
        for (int i = 0; i < 4; i++) {
          box(10, 42 + i * 10.0, 220, 8, 0, Color.lerp(grey, black, i / 3)!);
        }
        box(52, 42, 136, 44, 22, black);
        for (final x in [75.0, 165.0]) {
          dot(x, 64, 16, paper);
          dot(x, 64, 10, steel);
          for (int i = 0; i < 6; i++) {
            dot(
              x + 9 * math.sin(i * math.pi / 3),
              64 + 9 * math.cos(i * math.pi / 3),
              2,
              paper,
            );
          }
        }
        bar(101, 64, 38, paper);
        text(artist, 120, 88, 11, 188, color: black, center: true);
        playSize = 38;
      case 8:
        art(10, 10, 60, 60, 15);
        song(80, 19, 93, 15);
        bar(80, 61, 88, black);
        playSize = 44;
      case 9:
        text(title, 22, 14, 15, 186, weight: 720);
        waves(24, 50, 184, 13, 47);
        playSize = 44;
      case 10:
        art(9, 9, 131, 142, 18);
        song(151, 21, 157, 19);
        bar(153, 81, 148, white);
        playSize = 40;
        iconSize = 16;
      case 11:
        art(14, 12, 56, 56, 14);
        song(81, 19, 128, 16);
        line(16, 79, 304, 79, 1, hairline);
        text('ДАЛЬШЕ', 17, 91, 10, 90, spacing: 1.7, color: dim);
        for (int i = 0; i < 2; i++) {
          text('0${i + 1}', 17, 108 + i * 21, 12, 25, color: dim);
          text(i < next.length ? next[i] : '—', 46, 107 + i * 21, 13, 250);
        }
        playSize = 40;
      case 12:
        text('MUSE    /    AUDIO', 17, 15, 11, 198, spacing: 2);
        text(title, 16, 39, 26, 198, weight: 810, spacing: -1, lines: 2);
        text(artist, 17, 102, 13, 195, weight: 450);
        final rand = math.Random(12);
        for (double j = 18; j < 162; j += 3 + rand.nextInt(3)) {
          line(j, 127, j, 145, 1 + rand.nextDouble() * 2, black);
        }
        text(length, 174, 128, 13, 48);
        for (int j = 0; j < 14; j++) {
          line(228, 6 + j * 11, 228, 10 + j * 11, 1, grey);
        }
        text('02', 275, 14, 16, 46, center: true, weight: 700);
        text(
          playing ? 'PAUSE' : 'PLAY',
          275,
          131,
          10,
          60,
          center: true,
          spacing: 2,
        );
        playSize = 60;
      case 13:
        art(0, 0, w, h, 0);
        shade(0, 0, w, h, const Color(0x24000000), const Color(0xff000000));
        box(16, 15, 85, 24, 12, const Color(0x96000000));
        text('M U S E', 59, 21, 10, 79, center: true);
        song(18, 91, 285, 25);
        bar(20, 157, 280, white);
        text(time, 18, 164, 11, 52, color: dim);
        text(length, 270, 164, 11, 45, color: dim);
        playSize = 54;
        iconSize = 21;
      case 14:
        for (int i = 0; i < 96; i++) {
          final a = i * math.pi / 48;
          dot(
            160 + 91 * math.sin(a),
            106 - 91 * math.cos(a),
            i / 96 <= progress ? 1.9 : 1.2,
            i / 96 <= progress ? white : faint,
          );
        }
        art(84, 30, 152, 152, 76);
        text(time, 14, 102, 11, 47, color: dim);
        text(length, 275, 102, 11, 42, color: dim);
        song(160, 207, 285, 20, center: true);
        playSize = 54;
        iconSize = 21;
    }
    for (int j = 0; j < keys.length; j++) {
      final x = w * (cx - span / 2 + span * (j + .5) / keys.length), y = h * cy;
      final k = keys[j];
      if (k == 'p') dot(x, y, playSize / 2, fg);
      final original = switch (k) {
        'p' => playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
        'n' => CupertinoIcons.forward_end_fill,
        'b' => CupertinoIcons.backward_end_fill,
        'l' => liked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
        'r' => CupertinoIcons.repeat,
        _ => CupertinoIcons.shuffle,
      };
      // Home screen widgets follow the theme's glyphs (pictures stay in-app).
      final icon = skinGlyph(original) ?? original;
      final size = k == 'p' ? playSize * .46 : iconSize;
      final active = k == 'r'
          ? repeat
          : k == 's'
          ? shuffle
          : true;
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: size,
            color: k == 'p'
                ? bg
                : active
                ? fg
                : grey,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        c,
        Offset(
          x - tp.width / 2 + (k == 'p' && !playing ? size * .06 : 0),
          y - tp.height / 2,
        ),
      );
      if ((k == 's' || k == 'r') && active) dot(x, y + 17, 2, fg);
    }
    final pic = rec.endRecording();
    try {
      return await pic.toImage(w.toInt() * 2, h.toInt() * 2);
    } finally {
      pic.dispose();
    }
  }
}
