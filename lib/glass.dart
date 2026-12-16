import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'skin.dart';

/// Liquid glass: frosted backdrop, a lens that bends what is behind the rim
/// (Impeller only) and light running along the edge.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 28,
    this.blur = 12,
    this.tint = 0,
    this.rim = true,
  });

  final Widget child;
  final double radius;
  final double blur;
  final double tint;
  final bool rim;

  static ui.FragmentProgram? _program;

  static Future<void> warmUp() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    _program = await ui.FragmentProgram.fromAsset('shaders/glass.frag');
  }

  @override
  Widget build(BuildContext context) {
    final skin = Skin.i;
    final radius = skin.radius(this.radius);
    final blur = this.blur * skin.glassBlur;
    final tint = (this.tint + skin.glassTint).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: _Backdrop(
        radius: radius,
        blur: blur,
        dpr: MediaQuery.devicePixelRatioOf(context),
        // The lens needs the glass position, so repaint when it moves.
        moves: Listenable.merge([
          Scrollable.maybeOf(context)?.position,
          ModalRoute.of(context)?.animation,
          ModalRoute.of(context)?.secondaryAnimation,
        ]),
        child: CustomPaint(
          foregroundPainter: rim && skin.glassRim
              ? _Rim(radius, skin.glassColor)
              : null,
          child: ColoredBox(
            color: skin.glassColor.withValues(alpha: tint),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Backdrop extends SingleChildRenderObjectWidget {
  const _Backdrop({
    required this.radius,
    required this.blur,
    required this.dpr,
    required this.moves,
    required super.child,
  });

  final double radius, blur, dpr;
  final Listenable moves;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBackdrop(radius, blur, dpr, moves);

  @override
  void updateRenderObject(BuildContext context, _RenderBackdrop o) {
    o
      ..radius = radius
      ..blur = blur
      ..dpr = dpr
      ..moves = moves
      ..markNeedsPaint();
  }
}

class _RenderBackdrop extends RenderProxyBox {
  _RenderBackdrop(this.radius, this.blur, this.dpr, this._moves);

  double radius, blur, dpr;
  Listenable _moves;
  ui.FragmentShader? _shader;
  final _lens = LayerHandle<BackdropFilterLayer>();

  set moves(Listenable value) {
    if (attached) {
      _moves.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _moves = value;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _moves.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _moves.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  ui.ImageFilter? _lensFilter() {
    final program = Glass._program;
    if (program == null) return null;
    final origin = localToGlobal(Offset.zero) * dpr;
    final shader = _shader ??= program.fragmentShader();
    final values = [
      origin.dx,
      origin.dy,
      size.width * dpr,
      size.height * dpr,
      radius.clamp(0, size.shortestSide / 2) * dpr,
      20 * dpr,
      24 * dpr * Skin.i.glassLens,
      blur * 1.7 * dpr,
    ];
    // Floats 0 and 1 are the backdrop size, filled in by the engine.
    for (var i = 0; i < values.length; i++) {
      shader.setFloat(i + 2, values[i].toDouble());
    }
    return ui.ImageFilter.shader(shader);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final lensFilter = _lensFilter();
    if (lensFilter != null) {
      // One layer does everything: the shader blurs and bends the backdrop.
      final lens = _lens.layer ?? BackdropFilterLayer();
      lens.filter = lensFilter;
      _lens.layer = lens;
      context.pushLayer(lens, super.paint, offset);
      return;
    }
    // Without Impeller shader filters: plain frost.
    final frost = (layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
    frost.filter = ui.ImageFilter.blur(
      sigmaX: blur,
      sigmaY: blur,
      tileMode: TileMode.mirror,
    );
    layer = frost;
    context.pushLayer(frost, super.paint, offset);
  }

  @override
  void dispose() {
    _lens.layer = null;
    _shader?.dispose();
    super.dispose();
  }
}

class _Rim extends CustomPainter {
  _Rim(this.radius, this.color);
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.702),
            color.withValues(alpha: 0.102),
            color.withValues(alpha: 0.078),
            color.withValues(alpha: 0.4),
          ],
          stops: [0, 0.35, 0.65, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_Rim old) => old.radius != radius || old.color != color;
}
