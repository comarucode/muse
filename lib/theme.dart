import 'package:flutter/material.dart';

const ink = Color(0xFF000000);
const white = Color(0xFFFFFFFF);
const dim = Color(0x99FFFFFF);
const faint = Color(0x61FFFFFF);
const hairline = Color(0x1FFFFFFF);

TextStyle type(
  double size, {
  int weight = 400,
  Color color = white,
  double spacing = 0,
  double? height,
  bool tabular = false,
}) => TextStyle(
  fontFamily: 'Onest',
  fontSize: size,
  color: color,
  letterSpacing: spacing,
  height: height,
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  fontWeight: FontWeight.values[weight ~/ 100 - 1],
  fontVariations: [FontVariation('wght', weight.toDouble())],
);

String clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
