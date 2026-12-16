import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// Colours offered as one-tap swatches.
const swatches = [
  Color(0xFFFFFFFF),
  Color(0xFFC9C9CF),
  Color(0xFF7A7A80),
  Color(0xFF2A2A2E),
  Color(0xFF000000),
  Color(0xFFFF3B30),
  Color(0xFFFF6A3D),
  Color(0xFFFF9500),
  Color(0xFFFFCC00),
  Color(0xFFD4FF3D),
  Color(0xFF3DFF6E),
  Color(0xFF00C7A8),
  Color(0xFF34F5FF),
  Color(0xFF6EA8FF),
  Color(0xFF1C7CD6),
  Color(0xFF5856D6),
  Color(0xFF8A66FF),
  Color(0xFFBF5AF2),
  Color(0xFFFF2BD6),
  Color(0xFFFF6FA5),
  Color(0xFFF3E3C8),
  Color(0xFFE0A85C),
  Color(0xFF8B5A2B),
  Color(0xFF0B1328),
];

/// Opens the colour picker. Returns the chosen colour, or [reset] when the
/// "по умолчанию" button is pressed, or null when dismissed.
Future<Color?> pickColor(
  BuildContext context, {
  required String title,
  required Color initial,
  bool alpha = false,
  Color? reset,
  ValueChanged<Color>? live,
}) => showModalBottomSheet<Color>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  barrierColor: veil(.5),
  builder: (_) => _Picker(
    title: title,
    initial: initial,
    alpha: alpha,
    reset: reset,
    live: live,
  ),
);

class _Picker extends StatefulWidget {
  const _Picker({
    required this.title,
    required this.initial,
    required this.alpha,
    this.reset,
    this.live,
  });
  final String title;
  final Color initial;
  final bool alpha;
  final Color? reset;
  final ValueChanged<Color>? live;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late HSVColor hsv = HSVColor.fromColor(widget.initial);
  late final hex = TextEditingController(text: _hex(widget.initial));

  Color get color => hsv.toColor();

  String _hex(Color c) {
    final v = c.toARGB32();
    final s = v.toRadixString(16).padLeft(8, '0').toUpperCase();
    return widget.alpha ? s : s.substring(2);
  }

  void _set(HSVColor v, {bool text = true}) {
    setState(() => hsv = v);
    if (text) hex.text = _hex(v.toColor());
    widget.live?.call(v.toColor());
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Skin.i.radius(30)),
        ),
        border: Border.fromBorderSide(BorderSide(color: shade(.2), width: .7)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: shade(.25),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: shade(.3)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(widget.title, style: type(18, weight: 650)),
                ),
                if (widget.reset != null)
                  TextButton(
                    onPressed: () => Navigator.pop(context, widget.reset),
                    child: Text(
                      'По умолчанию',
                      style: type(14, weight: 600, color: dim),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            AspectRatio(
              aspectRatio: 1.7,
              child: _Field(hsv: hsv, onChanged: (v) => _set(v)),
            ),
            const SizedBox(height: 16),
            _Track(
              value: hsv.hue / 360,
              colors: [
                for (var h = 0; h <= 360; h += 60)
                  HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
              ],
              onChanged: (v) => _set(hsv.withHue((v * 360).clamp(0, 360))),
            ),
            if (widget.alpha) ...[
              const SizedBox(height: 12),
              _Track(
                value: hsv.alpha,
                colors: [
                  color.withValues(alpha: 0),
                  color.withValues(alpha: 1),
                ],
                checker: true,
                onChanged: (v) => _set(hsv.withAlpha(v.clamp(0, 1))),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: swatches.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _set(
                      HSVColor.fromColor(
                        swatches[i].withValues(alpha: hsv.alpha),
                      ),
                    );
                  },
                  child: Container(
                    width: 34,
                    decoration: BoxDecoration(
                      color: swatches[i],
                      shape: BoxShape.circle,
                      border: Border.all(color: shade(.25)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('#', style: type(17, weight: 600, color: dim)),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: hex,
                    style: type(17, weight: 600, tabular: true),
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                      LengthLimitingTextInputFormatter(widget.alpha ? 8 : 6),
                    ],
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: tone(.08),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (s) {
                      if (s.length == 6 || s.length == 8) {
                        var v = int.parse(s, radix: 16);
                        if (s.length == 6) {
                          v |= (hsv.alpha * 255).round() << 24;
                        }
                        _set(HSVColor.fromColor(Color(v)), text: false);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    minimumSize: const Size(110, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, color),
                  child: Text(
                    'Готово',
                    style: type(16, weight: 700, color: onAccent),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Saturation left to right, brightness bottom to top.
class _Field extends StatelessWidget {
  const _Field({required this.hsv, required this.onChanged});
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void at(Offset p) => onChanged(
        hsv
            .withSaturation((p.dx / box.maxWidth).clamp(0.0, 1.0))
            .withValue(1 - (p.dy / box.maxHeight).clamp(0.0, 1.0)),
      );
      return GestureDetector(
        onPanDown: (d) => at(d.localPosition),
        onPanUpdate: (d) => at(d.localPosition),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: CustomPaint(painter: _FieldPainter(hsv), size: Size.infinite),
        ),
      );
    },
  );
}

class _FieldPainter extends CustomPainter {
  _FieldPainter(this.hsv);
  final HSVColor hsv;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFFFFFFFF),
            HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor(),
          ],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xFF000000)],
        ).createShader(rect),
    );
    final o = Offset(
      hsv.saturation * size.width,
      (1 - hsv.value) * size.height,
    );
    canvas.drawCircle(
      o,
      11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      o,
      12.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x66000000),
    );
  }

  @override
  bool shouldRepaint(_FieldPainter old) => old.hsv != hsv;
}

class _Track extends StatelessWidget {
  const _Track({
    required this.value,
    required this.colors,
    required this.onChanged,
    this.checker = false,
  });
  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;
  final bool checker;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 30,
    child: LayoutBuilder(
      builder: (context, box) {
        void at(double x) => onChanged((x / box.maxWidth).clamp(0.0, 1.0));
        return GestureDetector(
          onPanDown: (d) => at(d.localPosition.dx),
          onPanUpdate: (d) => at(d.localPosition.dx),
          child: CustomPaint(
            painter: _TrackPainter(value, colors, checker),
            size: Size.infinite,
          ),
        );
      },
    ),
  );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.value, this.colors, this.checker);
  final double value;
  final List<Color> colors;
  final bool checker;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(r);
    if (checker) {
      const cell = 7.5;
      final grey = Paint()..color = const Color(0xFF8A8A8A);
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0xFFDADADA),
      );
      for (var x = 0.0; x < size.width; x += cell) {
        for (var y = 0.0; y < size.height; y += cell) {
          if (((x / cell).round() + (y / cell).round()).isEven) {
            canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), grey);
          }
        }
      }
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(colors: colors)
            .createShader(Offset.zero & size),
    );
    canvas.restore();
    final x = (size.height / 2) + value * (size.width - size.height);
    final c = Offset(x, size.height / 2);
    canvas.drawCircle(
      c,
      size.height / 2 - 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      c,
      size.height / 2 - .5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x66000000),
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.value != value || old.colors != colors;
}
