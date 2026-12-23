import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../glass.dart';
import '../streaming.dart';
import '../theme.dart';

/// Where to search: a glass strip with a white pill that slides to the choice.
class SourcePicker extends StatefulWidget {
  const SourcePicker(this.value, this.onChanged, {super.key});
  final Source value;
  final ValueChanged<Source> onChanged;

  @override
  State<SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends State<SourcePicker> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sources = [...Source.available, if (Source.flac.enabled) Source.flac];
    // Segment widths follow their labels, so the pill can glide between
    // exact positions.
    final scaler = MediaQuery.textScalerOf(context);
    final widths = [
      for (final s in sources)
        (TextPainter(
              text: TextSpan(text: s.label, style: type(13.5, weight: 650)),
              textDirection: TextDirection.ltr,
              textScaler: scaler,
            )..layout()).width +
            18,
    ];
    final i = sources.indexOf(widget.value).clamp(0, sources.length - 1);
    final left = widths.take(i).fold(0.0, (a, b) => a + b);
    final total = widths.fold(0.0, (a, b) => a + b);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Glass(
        radius: 22,
        blur: 14,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: SizedBox(
              width: total,
              height: 36,
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 460),
                    curve: Curves.easeOutBack,
                    left: left,
                    width: widths[i],
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: white,
                        borderRadius: BorderRadius.all(Radius.circular(18)),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (n, s) in sources.indexed)
                        Semantics(
                          button: true,
                          selected: n == i,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              Haptics.selectionClick();
                              widget.onChanged(s);
                            },
                            child: SizedBox(
                              width: widths[n],
                              height: 36,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedDefaultTextStyle(
                                    duration: const Duration(milliseconds: 220),
                                    style: type(
                                      13.5,
                                      weight: 650,
                                      color: n == i ? ink : dim,
                                    ),
                                    child: Text(s.label),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
