import 'package:flutter/material.dart';

import 'skin.dart';

export 'skin.dart' show Skin, Haptics;
export 'skin_icons.dart' show MIcon;

// Named for the original black-and-white look; they follow the skin now.
// `ink` is the background, `white` the main text and icon colour.
Color get ink => Skin.i.background;
Color get white => Skin.i.text;
Color get dim => Skin.i.dim;
Color get faint => Skin.i.faint;
Color get hairline => Skin.i.hairline;
Color get accent => Skin.i.accent;
Color get onAccent => Skin.i.onAccent;

/// Background of sheets and panels.
Color get panel => Skin.i.panel;

/// Text colour at [alpha] of its own opacity.
Color shade(double alpha) => white.withValues(alpha: alpha * white.a);

/// A solid step from the background ([k] = 0) towards the text colour (1),
/// for cards and chips.
Color tone(double k) => Color.lerp(ink, white.withValues(alpha: 1), k)!;

/// Background colour at [alpha].
Color veil(double alpha) => ink.withValues(alpha: alpha);

TextStyle type(
  double size, {
  int weight = 400,
  Color? color,
  double spacing = 0,
  double? height,
  bool tabular = false,
}) {
  final skin = Skin.i;
  final w = (weight + skin.weightShift).clamp(100, 900);
  return TextStyle(
    fontFamily: skin.family,
    fontSize: size * skin.textScale * skin.fontScale,
    color: color ?? white,
    letterSpacing: spacing + skin.letterSpacing,
    height: height,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    fontWeight: FontWeight.values[w ~/ 100 - 1],
    fontVariations: [FontVariation('wght', w.toDouble())],
  );
}

String clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
