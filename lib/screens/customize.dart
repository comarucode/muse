import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../cover.dart';
import '../glass.dart';
import '../heart.dart' show HeartMark;
import '../motion.dart';
import '../orb.dart';
import '../player.dart';
import '../skin.dart';
import '../skin_icons.dart';
import '../theme.dart';
import '../widgets.dart';
import 'actions.dart' show confirm;
import 'color_picker.dart';

void _open(BuildContext context, Widget page) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));

/// Settings → Оформление. Everything in Muse that has a look can be changed
/// here; each change shows at once, all over the app.
class CustomizeScreen extends StatelessWidget {
  const CustomizeScreen({super.key});

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Оформление',
    children: [
      const _Preview(),
      const _Label('Темы'),
      const _Presets(),
      const _Label('Настроить'),
      _Entry(
        _menu('palette', 'palette'),
        'Цвета',
        'Фон, текст, акцент, панели',
        () => _open(context, const _ColorsPage()),
      ),
      _Entry(
        _menu('textAa', 'type'),
        'Шрифт',
        '${fonts[Skin.i.font]} · ${(Skin.i.textScale * 100).round()}%',
        () => _open(context, const _TypePage()),
      ),
      _Entry(
        _menu('squaresFour', 'layoutGrid'),
        'Иконки',
        Skin.i.icons.isEmpty
            ? '${appIcons.length} ${_plural(appIcons.length, 'значок', 'значка', 'значков')}, набор ${Skin.i.iconSet.label}'
            : 'Изменено: ${Skin.i.icons.length} из ${appIcons.length}',
        () => _open(context, const _IconsPage()),
      ),
      _Entry(
        _menu('deviceMobile', 'smartphone'),
        'Иконка приложения',
        'Как Muse выглядит на рабочем столе',
        () => _open(context, const _AppIconPage()),
      ),
      _Entry(
        _menu('shapes', 'shapes'),
        'Формы и обложки',
        'Скругления, кнопки, цвет обложек',
        () => _open(context, const _ShapesPage()),
      ),
      _Entry(
        _menu('drop', 'droplet'),
        'Стекло',
        'Размытие, оттенок, линза, блик',
        () => _open(context, const _GlassPage()),
      ),
      _Entry(
        _menu('planet', 'orbit'),
        'Планета',
        '${planetModels[Skin.i.planetModel]} · цвета, скорость',
        () => _open(context, const _PlanetPage()),
      ),
      _Entry(
        _menu('sliders', 'slidersVertical'),
        'Плеер и навигация',
        'Какие кнопки видны, подписи вкладок',
        () => _open(context, const _LayoutPage()),
      ),
      _Entry(
        _menu('wind', 'wind'),
        'Анимации',
        'Скорость ×${_times(Skin.i.motion)}, заставка',
        () => _open(context, const _MotionPage()),
      ),
      _Entry(
        _menu('shareNetwork', 'share2'),
        'Обмен и сброс',
        'Код темы, вставка, всё как было',
        () => _open(context, const _SharePage()),
      ),
    ],
  );
}

/// A menu glyph in the weight of the chosen set.
IconData _menu(String phosphor, String lucide) {
  final prefix = switch (Skin.i.iconSet) {
    IconSet.phosphorThin => 'pt',
    IconSet.phosphorLight => 'pl',
    IconSet.phosphorBold => 'pb',
    IconSet.phosphorFill => 'pf',
    IconSet.lucideLight => 'll',
    IconSet.lucide => 'l',
    IconSet.lucideBold => 'lb',
    _ => 'p',
  };
  final name = lucideStyles.containsKey(prefix) ? lucide : phosphor;
  return glyph('$prefix:$name')!.data;
}

String _plural(int n, String one, String few, String many) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return one;
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
  return many;
}

String _times(double v) =>
    v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

// Building blocks.

class _Page extends StatelessWidget {
  const _Page({required this.title, required this.children, this.top});
  final String title;
  final List<Widget> children;

  /// Pinned above the list, e.g. a live preview.
  final Widget? top;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Skin.i,
    builder: (context, _) => Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Назад',
          icon: MIcon(CupertinoIcons.chevron_left, color: white, size: 22),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(title, style: type(17, weight: 600)),
      ),
      body: SafeArea(
        child: Column(
          children: [
            ?top,
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                children: children,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 26, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: type(12, weight: 650, color: dim, spacing: 1.2),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
    color: tone(.06),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Skin.i.radius(20)),
      side: BorderSide(color: hairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) Divider(height: 1, indent: 16, color: hairline),
          c,
        ],
      ],
    ),
  );
}

class _Entry extends StatelessWidget {
  const _Entry(this.icon, this.title, this.subtitle, this.onTap);
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: tone(.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Skin.i.radius(18)),
        side: BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(Skin.i.radius(12)),
                ),
                child: Center(child: Icon(icon, size: 21, color: accent)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: type(16, weight: 600)),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(13, color: dim),
                    ),
                  ],
                ),
              ),
              MIcon(CupertinoIcons.chevron_right, size: 16, color: faint),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Slide extends StatelessWidget {
  const _Slide({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.show,
    this.divisions,
    this.reset,
  });
  final String label;
  final double value, min, max;
  final ValueChanged<double> onChanged;
  final String Function(double) show;
  final int? divisions;

  /// Double tap on the value returns here.
  final double? reset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: type(15, weight: 550))),
            GestureDetector(
              onDoubleTap: reset == null ? null : () => onChanged(reset!),
              child: Text(
                show(value),
                style: type(14, weight: 600, color: dim, tabular: true),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: accent,
            inactiveTrackColor: shade(.14),
            thumbColor: accent,
            overlayColor: accent.withValues(alpha: .12),
            showValueIndicator: ShowValueIndicator.never,
            tickMarkShape: SliderTickMarkShape.noTickMark,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.label, this.value, this.onChanged, {this.hint});
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () {
      HapticFeedback.selectionClick();
      onChanged(!value);
    },
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: type(15, weight: 550)),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  Text(hint!, style: type(12.5, color: dim)),
                ],
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: onAccent,
            activeTrackColor: accent,
            inactiveThumbColor: dim,
            inactiveTrackColor: shade(.1),
            trackOutlineColor: WidgetStatePropertyAll(hairline),
          ),
        ],
      ),
    ),
  );
}

class _ColorRow extends StatelessWidget {
  const _ColorRow(
    this.label,
    this.color,
    this.onChanged, {
    this.fallback,
    this.alpha = false,
    this.hint,
  });
  final String label;
  final String? hint;

  /// Null means "follows the theme": [fallback] is shown instead.
  final Color? color;
  final Color? fallback;
  final ValueChanged<Color?> onChanged;
  final bool alpha;

  @override
  Widget build(BuildContext context) {
    final shown = color ?? fallback ?? white;
    return InkWell(
      onTap: () async {
        final before = color;
        final got = await pickColor(
          context,
          title: label,
          initial: shown,
          alpha: alpha,
          reset: fallback != null ? const Color(0x00000001) : null,
          live: onChanged,
        );
        if (got == null) {
          onChanged(before);
        } else if (got.toARGB32() == 0x00000001) {
          onChanged(null);
        } else {
          onChanged(got);
        }
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: type(15, weight: 550)),
                  const SizedBox(height: 2),
                  Text(
                    hint ??
                        (color == null && fallback != null
                            ? 'Как у темы'
                            : '#${shown.toARGB32().toRadixString(16).padLeft(8, '0').substring(alpha ? 0 : 2).toUpperCase()}'),
                    style: type(12.5, color: dim, tabular: true),
                  ),
                ],
              ),
            ),
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: shown,
                shape: BoxShape.circle,
                border: Border.all(color: shade(.3)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chips<T> extends StatelessWidget {
  const _Chips({
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.style,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  final TextStyle Function(T, bool)? style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          _Chip(
            label: label(v),
            on: v == selected,
            style: style?.call(v, v == selected),
            onTap: () => onSelected(v),
          ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.on,
    required this.onTap,
    this.style,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Pressable(
    depth: .06,
    onTap: () {
      HapticFeedback.selectionClick();
      onTap();
    },
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: on ? accent : tone(.08),
        borderRadius: BorderRadius.circular(Skin.i.radius(20)),
        border: Border.all(color: on ? accent : hairline),
      ),
      child: Text(
        label,
        style:
            style?.copyWith(color: on ? onAccent : white) ??
            type(14, weight: on ? 650 : 500, color: on ? onAccent : white),
      ),
    ),
  );
}

/// A font by its own name, with a line of text set in it.
class _FontTile extends StatelessWidget {
  const _FontTile(this.font, {required this.on, required this.onTap});
  final String font;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final family = font == 'system' ? null : font;
    final scale = fontScales[font] ?? 1;
    TextStyle face(double size, double weight, Color color) => TextStyle(
      fontFamily: family,
      fontSize: size * scale,
      color: color,
      fontWeight: FontWeight.values[(weight ~/ 100) - 1],
      fontVariations: [FontVariation('wght', weight)],
      height: 1.2,
    );
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fonts[font]!,
                    style: face(21, 700, on ? accent : white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Ночной эфир, 128 BPM — громче!',
                    style: face(14, 400, dim),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: on ? 1 : 0,
              child: MIcon(
                CupertinoIcons.check_mark,
                id: 'checkmark',
                color: accent,
                size: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An icon set with a row of app icons drawn in it.
class _SetTile extends StatelessWidget {
  const _SetTile(this.set, {required this.on, required this.onTap});
  final IconSet set;
  final bool on;
  final VoidCallback onTap;

  static const _sample = [
    'play',
    'heart',
    'shuffle',
    'search',
    'download',
    'settings',
  ];

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () {
      HapticFeedback.selectionClick();
      onTap();
    },
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Row(
        children: [
          SizedBox(
            width: 118,
            child: Text(
              set.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(
                14,
                weight: on ? 700 : 500,
                color: on ? accent : white,
              ),
            ),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final id in _sample)
                  Icon(
                    glyphIn(id, set),
                    size: 19,
                    color: on ? accent : tone(.82),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// Preview and presets.

/// The current song as the player shows it, in the theme being edited.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final t = player.current;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Skin.i.radius(26)),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tone(.10), ink, accent.withValues(alpha: .18)],
                  ),
                ),
              ),
            ),
            Glass(
              radius: 26,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Cover.track(t, size: 64, radius: 14),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(17, weight: 700),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                t.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(14, color: dim),
                              ),
                            ],
                          ),
                        ),
                        LikeButton(t, size: 24),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Stack(
                      children: [
                        Container(height: 3, color: shade(.2)),
                        FractionallySizedBox(
                          widthFactor: .42,
                          child: Container(height: 3, color: accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        MIcon(CupertinoIcons.shuffle, size: 22, color: dim),
                        SkipButton(
                          previous: true,
                          size: 24,
                          hit: 44,
                          onTap: () => player.previous(),
                        ),
                        GlassButton(
                          playPause: player.playing,
                          waiting: player.waiting,
                          label: player.playing ? 'Пауза' : 'Слушать',
                          size: 54,
                          solid: true,
                          onTap: player.toggle,
                        ),
                        SkipButton(
                          size: 24,
                          hit: 44,
                          onTap: () => player.skip(1),
                        ),
                        MIcon(CupertinoIcons.repeat, size: 22, color: dim),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Presets extends StatelessWidget {
  const _Presets();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 104,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: presets.length,
      separatorBuilder: (_, _) => const SizedBox(width: 10),
      itemBuilder: (context, i) {
        final p = presets[i];
        return Pressable(
          onTap: () {
            HapticFeedback.mediumImpact();
            Skin.i.applyPreset(p);
          },
          child: Column(
            children: [
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: shade(.25)),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      left: 12,
                      top: 14,
                      child: Text(
                        'Aa',
                        style: TextStyle(
                          fontFamily: Skin.i.family,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: p.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      bottom: 14,
                      child: Container(
                        width: 26,
                        height: 3,
                        color: p.text.withValues(alpha: .5),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(p.name, style: type(12.5, weight: 550, color: dim)),
            ],
          ),
        );
      },
    ),
  );
}

// Colours.

class _ColorsPage extends StatelessWidget {
  const _ColorsPage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    String pct(double v) => '${(v * 100).round()}%';
    return _Page(
      title: 'Цвета',
      top: const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
        child: _Preview(),
      ),
      children: [
        const _Label('Основные'),
        _Card(
          children: [
            _ColorRow(
              'Фон',
              s.background,
              (c) =>
                  s.change((s) => s.background = c ?? const Color(0xFF000000)),
            ),
            _ColorRow(
              'Текст',
              s.text,
              (c) => s.change((s) => s.text = c ?? const Color(0xFFFFFFFF)),
            ),
            _ColorRow(
              'Акцент',
              s.accent,
              (c) => s.change((s) => s.accent = c ?? s.text),
              hint: 'Кнопка play, прогресс, переключатели',
            ),
            _ColorRow(
              'Панели и шторки',
              s.panel,
              (c) => s.change((s) => s.panel = c ?? s.background),
            ),
            _ColorRow(
              'Все иконки',
              s.iconColor,
              (c) => s.change((s) => s.iconColor = c),
              fallback: s.text,
            ),
          ],
        ),
        const _Label('Яркость текста'),
        _Card(
          children: [
            _Slide(
              label: 'Второстепенный текст',
              value: s.dimAlpha,
              min: .1,
              max: 1,
              reset: .6,
              show: pct,
              onChanged: (v) => s.change((s) => s.dimAlpha = v),
            ),
            _Slide(
              label: 'Подсказки',
              value: s.faintAlpha,
              min: .05,
              max: 1,
              reset: .38,
              show: pct,
              onChanged: (v) => s.change((s) => s.faintAlpha = v),
            ),
            _Slide(
              label: 'Разделители',
              value: s.lineAlpha,
              min: 0,
              max: .6,
              reset: .12,
              show: pct,
              onChanged: (v) => s.change((s) => s.lineAlpha = v),
            ),
          ],
        ),
        const _Label('Быстро'),
        _Card(
          children: [
            ListTile(
              title: Text('Поменять фон и текст местами', style: type(15)),
              leading: MIcon(CupertinoIcons.arrow_2_squarepath, color: white),
              onTap: () => s.change((s) {
                final b = s.background;
                s.background = s.text.withValues(alpha: 1);
                s.text = b;
                if (s.panel.toARGB32() == b.toARGB32()) {
                  s.panel = s.background;
                }
              }),
            ),
            ListTile(
              title: Text('Акцент как текст', style: type(15)),
              leading: MIcon(CupertinoIcons.drop_fill, color: white),
              onTap: () => s.change((s) => s.accent = s.text),
            ),
            ListTile(
              title: Text('Панели как фон', style: type(15)),
              leading: MIcon(
                CupertinoIcons.rectangle_on_rectangle,
                color: white,
              ),
              onTap: () => s.change((s) => s.panel = s.background),
            ),
          ],
        ),
      ],
    );
  }
}

// Type.

class _TypePage extends StatelessWidget {
  const _TypePage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    return _Page(
      title: 'Шрифт',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Muse', style: type(40, weight: 800, spacing: -1.5)),
              Text(
                'Съешь же ещё этих мягких французских булок',
                style: type(17, weight: 500),
              ),
              const SizedBox(height: 4),
              Text(
                '0:42 / 3:58 · 1 234 прослушивания',
                style: type(13, color: dim, tabular: true),
              ),
            ],
          ),
        ),
        const _Label('Гарнитура'),
        _Card(
          children: [
            for (final k in fonts.keys)
              _FontTile(
                k,
                on: k == s.font,
                onTap: () => s.change((s) => s.font = k),
              ),
          ],
        ),
        const _Label('Размер и вес'),
        _Card(
          children: [
            _Slide(
              label: 'Размер текста',
              value: s.textScale,
              min: .75,
              max: 1.4,
              divisions: 13,
              reset: 1,
              show: (v) => '${(v * 100).round()}%',
              onChanged: (v) => s.change((s) => s.textScale = v),
            ),
            _Slide(
              label: 'Насыщенность',
              value: s.weightShift.toDouble(),
              min: -300,
              max: 300,
              divisions: 6,
              reset: 0,
              show: (v) => v == 0
                  ? 'обычная'
                  : v > 0
                  ? '+${v.round()}'
                  : '${v.round()}',
              onChanged: (v) => s.change((s) => s.weightShift = v.round()),
            ),
            _Slide(
              label: 'Межбуквенный интервал',
              value: s.letterSpacing,
              min: -1,
              max: 3,
              divisions: 16,
              reset: 0,
              show: (v) => v.toStringAsFixed(2),
              onChanged: (v) => s.change((s) => s.letterSpacing = v),
            ),
          ],
        ),
      ],
    );
  }
}

// Icons.

class _IconsPage extends StatefulWidget {
  const _IconsPage();
  @override
  State<_IconsPage> createState() => _IconsPageState();
}

class _IconsPageState extends State<_IconsPage> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    final q = query.toLowerCase();
    final shown = [
      for (final a in appIcons)
        if (q.isEmpty || a.name.toLowerCase().contains(q) || a.id.contains(q))
          a,
    ];
    return _Page(
      title: 'Иконки',
      children: [
        const _Label('Набор для всех'),
        _Card(
          children: [
            for (final v in IconSet.values)
              _SetTile(
                v,
                on: v == s.iconSet,
                onTap: () => s.change((s) => s.iconSet = v),
              ),
            _Slide(
              label: 'Размер всех иконок',
              value: s.iconScale,
              min: .6,
              max: 1.6,
              divisions: 20,
              reset: 1,
              show: (v) => '${(v * 100).round()}%',
              onChanged: (v) => s.change((s) => s.iconScale = v),
            ),
            _ColorRow(
              'Цвет всех иконок',
              s.iconColor,
              (c) => s.change((s) => s.iconColor = c),
              fallback: s.text,
            ),
            _Toggle(
              'Анимированные значки',
              s.animatedIcons,
              (v) => s.change((s) => s.animatedIcons = v),
              hint: 'Play, перемотка и сердце рисуются вживую поверх любого набора',
            ),
          ],
        ),
        const _Label('Каждая иконка'),
        TextField(
          onChanged: (v) => setState(() => query = v),
          style: type(15),
          decoration: InputDecoration(
            hintText: 'Найти: пауза, поиск, сердце…',
            hintStyle: type(15, color: faint),
            prefixIcon: MIcon(CupertinoIcons.search, size: 18, color: dim),
            filled: true,
            fillColor: tone(.07),
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Skin.i.radius(16)),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        for (final group in iconGroups)
          if (shown.any((a) => a.group == group)) ...[
            _Label(group),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: .82,
              children: [
                for (final a in shown)
                  if (a.group == group) _IconTile(a),
              ],
            ),
          ],
        const SizedBox(height: 20),
        if (s.icons.isNotEmpty || s.iconSet != IconSet.original)
          Center(
            child: TextButton(
              onPressed: () async {
                if (await confirm(
                  context,
                  'Вернуть все иконки как было?',
                  'Вернуть',
                )) {
                  s.clearIcons();
                }
              },
              child: Text(
                'Сбросить все иконки',
                style: type(15, weight: 600, color: dim),
              ),
            ),
          ),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile(this.icon);
  final AppIcon icon;

  @override
  Widget build(BuildContext context) {
    final look = Skin.i.look(icon.id);
    final edited = !look.isEmpty;
    return Pressable(
      depth: .08,
      onTap: () => _open(context, _IconEditor(icon)),
      child: Container(
        decoration: BoxDecoration(
          color: tone(.06),
          borderRadius: BorderRadius.circular(Skin.i.radius(16)),
          border: Border.all(
            color: edited ? accent.withValues(alpha: .7) : hairline,
            width: edited ? 1.4 : 1,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
        child: Column(
          children: [
            Expanded(child: Center(child: _IconFace(icon, size: 26))),
            const SizedBox(height: 4),
            Text(
              icon.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: type(10.5, color: dim, height: 1.15),
            ),
          ],
        ),
      ),
    );
  }
}

/// How an app icon looks now: the glyph, the picture, or Muse's own drawing.
class _IconFace extends StatelessWidget {
  const _IconFace(this.icon, {required this.size, this.color});
  final AppIcon icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = iconPaint(icon.id, color ?? white);
    if (!replaced(icon.id)) {
      switch (icon.id) {
        case 'play' || 'pause':
          return PlayPauseIcon(
            playing: icon.id == 'pause',
            size: size * .8,
            color: color,
          );
        case 'next' || 'previous':
          return SkipIcon(
            previous: icon.id == 'previous',
            size: size,
            color: color,
          );
        case 'heart' || 'heart_fill':
          return HeartMark(on: icon.id == 'heart_fill', size: size);
      }
    }
    return SkinGlyph(
      id: icon.id,
      original: icon.glyph,
      size: size,
      color: c,
      fallback: icon.id == 'silk'
          ? CustomPaint(painter: _SilkPreview(c))
          : null,
    );
  }
}

class _SilkPreview extends CustomPainter {
  _SilkPreview(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * .075
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 5; i++) {
      final h = [2.0, 5.0, 9.0, 4.0, 2.0][i] * s.height / 24;
      final x = (3 + i * 4.5) * s.width / 24;
      canvas.drawLine(
        Offset(x, s.height / 2 - h),
        Offset(x, s.height / 2 + h),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_SilkPreview old) => old.color != color;
}

class _IconEditor extends StatelessWidget {
  const _IconEditor(this.icon);
  final AppIcon icon;

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    final look = s.look(icon.id);
    void set(IconLook l) => s.setLook(icon.id, l);
    final current = look.glyph == null ? null : glyph(look.glyph!);
    return _Page(
      title: icon.name,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _Stage(background: ink, child: _IconFace(icon, size: 56)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stage(
                background: tone(.12),
                child: _IconFace(icon, size: 32, color: dim),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stage(
                background: accent,
                child: _IconFace(icon, size: 32, color: onAccent),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          icon.glyph == null && !look.replaces
              ? 'Сейчас: рисунок Muse с анимацией'
              : look.image != null
              ? 'Сейчас: своя картинка'
              : current != null
              ? 'Сейчас: ${current.name} (${current.key.startsWith('c') ? 'Cupertino' : 'Material'})'
              : look.hidden
              ? 'Сейчас: скрыта'
              : 'Сейчас: из набора ${s.iconSet.label}',
          textAlign: TextAlign.center,
          style: type(13, color: dim),
        ),
        const _Label('Значок'),
        _Card(
          children: [
            ListTile(
              leading: MIcon(CupertinoIcons.square_grid_3x2, color: white),
              title: Text('Выбрать из каталога', style: type(15, weight: 550)),
              subtitle: Text(
                '${cupertinoCatalog.length + materialCatalog.length} значков, есть поиск',
                style: type(12.5, color: dim),
              ),
              trailing: MIcon(
                CupertinoIcons.chevron_right,
                size: 16,
                color: faint,
              ),
              onTap: () async {
                final key = await Navigator.of(context).push<String>(
                  CupertinoPageRoute(
                    builder: (_) =>
                        _GlyphPicker(icon: icon, selected: look.glyph),
                  ),
                );
                if (key != null) {
                  set(look.copy(glyph: key, image: null, hidden: false));
                }
              },
            ),
            ListTile(
              leading: MIcon(CupertinoIcons.photo, color: white),
              title: Text('Своя картинка', style: type(15, weight: 550)),
              subtitle: Text(
                'PNG с прозрачностью смотрится лучше всего',
                style: type(12.5, color: dim),
              ),
              onTap: () async {
                try {
                  final name = await s.pickImage();
                  if (name != null) {
                    set(look.copy(image: name, glyph: null, hidden: false));
                  }
                } catch (_) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Не удалось открыть картинку'),
                    ),
                  );
                }
              },
            ),
            if (look.image != null)
              _Toggle(
                'Красить картинку',
                look.tint,
                (v) => set(look.copy(tint: v)),
                hint: 'В цвет иконки; выключи для цветной картинки',
              ),
            _Toggle(
              'Скрыть',
              look.hidden,
              (v) => set(look.copy(hidden: v)),
              hint: 'Место под иконку останется пустым',
            ),
          ],
        ),
        const _Label('Вид'),
        _Card(
          children: [
            _ColorRow(
              'Цвет',
              look.color,
              (c) => set(look.copy(color: c)),
              fallback: s.iconColor ?? s.text,
              alpha: true,
            ),
            _Slide(
              label: 'Размер',
              value: look.scale,
              min: .4,
              max: 2.5,
              divisions: 42,
              reset: 1,
              show: (v) => '${(v * 100).round()}%',
              onChanged: (v) => set(look.copy(scale: v)),
            ),
            _Slide(
              label: 'Поворот',
              value: look.turn,
              min: -2,
              max: 2,
              divisions: 48,
              reset: 0,
              show: (v) => '${(v * 90).round()}°',
              onChanged: (v) => set(look.copy(turn: v)),
            ),
            _Toggle('Отразить', look.mirror, (v) => set(look.copy(mirror: v))),
          ],
        ),
        const SizedBox(height: 22),
        if (!look.isEmpty)
          Center(
            child: TextButton(
              onPressed: () => s.setLook(icon.id, const IconLook()),
              child: Text(
                'Вернуть исходную',
                style: type(15, weight: 600, color: dim),
              ),
            ),
          ),
      ],
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage({required this.background, required this.child});
  final Color background;
  final Widget child;
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Skin.i.radius(22)),
        border: Border.all(color: hairline),
      ),
      child: Center(child: child),
    ),
  );
}

enum _Family {
  phosphor('Phosphor', 'p'),
  phosphorThin('Thin', 'pt'),
  phosphorLight('Light', 'pl'),
  phosphorBold('Bold', 'pb'),
  phosphorFill('Fill', 'pf'),
  lucide('Lucide', 'l'),
  lucideLight('Lucide Light', 'll'),
  lucideBold('Lucide Bold', 'lb'),
  all('Все'),
  cupertino('Cupertino'),
  filled('Material'),
  outlined('Контур'),
  rounded('Мягкие'),
  sharp('Острые');

  const _Family(this.label, [this.prefix]);
  final String label;

  /// Key prefix of a Phosphor or Lucide weight.
  final String? prefix;
}

final _modernCache = <String, List<Glyph>>{};
List<Glyph> _modern(String prefix) =>
    _modernCache[prefix] ??= modernCatalog(prefix);

class _GlyphPicker extends StatefulWidget {
  const _GlyphPicker({required this.icon, this.selected});
  final AppIcon icon;
  final String? selected;
  @override
  State<_GlyphPicker> createState() => _GlyphPickerState();
}

class _GlyphPickerState extends State<_GlyphPicker> {
  String query = '';
  _Family family = _Family.phosphor;
  late List<Glyph> shown = _filter();

  /// English words for the Russian searches people actually type.
  static const _words = {
    'игра': 'play',
    'плей': 'play',
    'пауз': 'pause',
    'след': 'next',
    'пред': 'previous',
    'серд': 'heart',
    'лайк': 'favorite',
    'звезд': 'star',
    'поиск': 'search',
    'дом': 'home',
    'глав': 'home',
    'настр': 'settings',
    'шестер': 'gear',
    'музык': 'music',
    'нот': 'music',
    'плейл': 'playlist',
    'очеред': 'queue',
    'скач': 'download',
    'загруз': 'download',
    'удал': 'delete',
    'корз': 'trash',
    'закр': 'close',
    'крест': 'xmark',
    'назад': 'back',
    'стрел': 'arrow',
    'вниз': 'down',
    'вверх': 'up',
    'луна': 'moon',
    'сон': 'bed',
    'солн': 'sun',
    'огон': 'fire',
    'перем': 'shuffle',
    'повтор': 'repeat',
    'текст': 'text',
    'цитат': 'quote',
    'фото': 'photo',
    'карт': 'image',
    'звук': 'volume',
    'громк': 'volume',
    'дина': 'speaker',
    'наушн': 'headphones',
    'микроф': 'mic',
    'волн': 'wave',
    'радио': 'radio',
    'плюс': 'add',
    'добав': 'add',
    'галоч': 'check',
    'замок': 'lock',
    'глобус': 'globe',
    'язык': 'language',
    'подел': 'share',
    'челов': 'person',
    'артист': 'person',
    'инфо': 'info',
    'кист': 'brush',
    'палитр': 'palette',
    'цвет': 'color',
    'телеф': 'phone',
    'карта памяти': 'sd',
    'вайфай': 'wifi',
    'сеть': 'signal',
    'еще': 'more',
    'ещё': 'more',
    'меню': 'menu',
    'кот': 'pets',
    'собак': 'pets',
    'череп': 'skull',
    'смайл': 'smile',
    'лиц': 'face',
    'молн': 'bolt',
    'кофе': 'coffee',
  };

  List<Glyph> _filter() {
    var q = query.trim().toLowerCase();
    for (final e in _words.entries) {
      if (q.startsWith(e.key)) {
        q = e.value;
        break;
      }
    }
    q = q.replaceAll(' ', '_');
    final flat = q.replaceAll('_', '');
    bool style(Glyph g) => switch (family) {
      _ when family == _Family.all || family.prefix != null => true,
      _Family.cupertino => g.key.startsWith('c:'),
      _Family.filled =>
        g.key.startsWith('m:') &&
            !g.name.endsWith('_outlined') &&
            !g.name.endsWith('_rounded') &&
            !g.name.endsWith('_sharp'),
      _Family.outlined => g.name.endsWith('_outlined'),
      _Family.rounded => g.name.endsWith('_rounded'),
      _Family.sharp => g.name.endsWith('_sharp'),
      _ => true,
    };
    final prefix = family.prefix;
    final source = prefix != null
        ? _modern(prefix)
        : family == _Family.cupertino
        ? cupertinoCatalog
        : family == _Family.all
        ? [
            ..._modern('p'),
            ..._modern('pf'),
            ..._modern('l'),
            ...cupertinoCatalog,
            ...materialCatalog,
          ]
        : materialCatalog;
    bool named(Glyph g) =>
        g.name.contains(q) || g.name.toLowerCase().contains(flat);
    return [
      for (final g in source)
        if (style(g) && (q.isEmpty || named(g))) g,
    ];
  }

  void _update() => setState(() => shown = _filter());

  @override
  Widget build(BuildContext context) {
    final color = iconPaint(widget.icon.id, white);
    return Scaffold(
      backgroundColor: ink,
      appBar: AppBar(
        backgroundColor: ink,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Назад',
          icon: MIcon(CupertinoIcons.chevron_left, color: white, size: 22),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            autofocus: false,
            onChanged: (v) {
              query = v;
              _update();
            },
            style: type(16),
            decoration: InputDecoration(
              hintText: 'Поиск: heart, play, star, сердце…',
              hintStyle: type(15, color: faint),
              filled: true,
              fillColor: tone(.08),
              isDense: true,
              prefixIcon: MIcon(CupertinoIcons.search, size: 18, color: dim),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Skin.i.radius(14)),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              children: [
                for (final f in _Family.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _Chip(
                      label: f.label,
                      on: f == family,
                      onTap: () {
                        family = f;
                        _update();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Найдено: ${shown.length}',
                style: type(12.5, color: dim),
              ),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? Center(
                    child: Text(
                      'Ничего. Попробуй по-английски',
                      style: type(15, color: dim),
                    ),
                  )
                : GridView.builder(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      4,
                      14,
                      MediaQuery.paddingOf(context).bottom + 20,
                    ),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 64,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final g = shown[i];
                      final on = g.key == widget.selected;
                      return Tooltip(
                        message: g.name,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.pop(context, g.key);
                          },
                          child: Ink(
                            decoration: BoxDecoration(
                              color: on ? accent : tone(.05),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Center(
                              child: Icon(
                                g.data,
                                size: 26,
                                color: on ? onAccent : color,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// Shapes.

class _ShapesPage extends StatelessWidget {
  const _ShapesPage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    final t = PlayerScope.of(context).current;
    return _Page(
      title: 'Формы и обложки',
      children: [
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Cover.track(t, size: 96, radius: 14),
            GlassButton(
              playPause: false,
              label: 'Пример',
              size: 62,
              solid: true,
              onTap: () {},
            ),
            GlassButton(
              icon: CupertinoIcons.ellipsis,
              label: 'Пример',
              size: 52,
              onTap: () {},
            ),
          ],
        ),
        const _Label('Обложки'),
        _Card(
          children: [
            _Slide(
              label: 'Скругление',
              value: s.coverRadius,
              min: 0,
              max: 6,
              divisions: 24,
              reset: 1,
              show: (v) => v == 0
                  ? 'квадрат'
                  : v >= 6
                  ? 'круг'
                  : '×${_times(v)}',
              onChanged: (v) => s.change((s) => s.coverRadius = v),
            ),
            _Chips<CoverTone>(
              values: CoverTone.values,
              selected: s.coverTone,
              label: (v) => v.label,
              onSelected: (v) => s.change((s) => s.coverTone = v),
            ),
          ],
        ),
        const _Label('Кнопки'),
        _Card(
          children: [
            _Chips<ButtonShape>(
              values: ButtonShape.values,
              selected: s.buttonShape,
              label: (v) => v.label,
              onSelected: (v) => s.change((s) => s.buttonShape = v),
            ),
          ],
        ),
        const _Label('Панели, стекло, шторки'),
        _Card(
          children: [
            _Slide(
              label: 'Скругление панелей',
              value: s.panelRadius,
              min: 0,
              max: 2,
              divisions: 20,
              reset: 1,
              show: (v) => v == 0 ? 'острые' : '×${_times(v)}',
              onChanged: (v) => s.change((s) => s.panelRadius = v),
            ),
          ],
        ),
      ],
    );
  }
}

// Glass.

class _GlassPage extends StatelessWidget {
  const _GlassPage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    return _Page(
      title: 'Стекло',
      top: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: SizedBox(
          height: 150,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(s.radius(26)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const _Stripes(),
                Center(
                  child: SizedBox(
                    width: 220,
                    height: 84,
                    child: Glass(
                      radius: 28,
                      child: Center(
                        child: Text('Стекло', style: type(20, weight: 700)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      children: [
        const _Label('Настройки'),
        _Card(
          children: [
            _Slide(
              label: 'Размытие',
              value: s.glassBlur,
              min: 0,
              max: 3,
              divisions: 30,
              reset: 1,
              show: (v) => v == 0 ? 'нет' : '×${_times(v)}',
              onChanged: (v) => s.change((s) => s.glassBlur = v),
            ),
            _Slide(
              label: 'Оттенок',
              value: s.glassTint,
              min: 0,
              max: .6,
              divisions: 30,
              reset: 0,
              show: (v) => '${(v * 100).round()}%',
              onChanged: (v) => s.change((s) => s.glassTint = v),
            ),
            _Slide(
              label: 'Линза по краю',
              value: s.glassLens,
              min: 0,
              max: 2.5,
              divisions: 25,
              reset: 1,
              show: (v) => v == 0 ? 'нет' : '×${_times(v)}',
              onChanged: (v) => s.change((s) => s.glassLens = v),
            ),
            _ColorRow(
              'Цвет стекла и блика',
              s.glassColor,
              (c) =>
                  s.change((s) => s.glassColor = c ?? const Color(0xFFFFFFFF)),
            ),
            _Toggle(
              'Блик по краю',
              s.glassRim,
              (v) => s.change((s) => s.glassRim = v),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(
            'Линза работает там, где телефон рисует через Impeller. На остальных — обычное матовое стекло.',
            style: type(12.5, color: faint),
          ),
        ),
      ],
    );
  }
}

/// Something busy behind the glass, so its effect is visible.
class _Stripes extends StatelessWidget {
  const _Stripes();
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _StripesPainter(white, accent, ink));
}

class _StripesPainter extends CustomPainter {
  _StripesPainter(this.a, this.b, this.bg);
  final Color a, b, bg;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    for (var i = 0; i < 16; i++) {
      final p = Paint()
        ..color = (i.isEven ? a : b).withValues(alpha: .8)
        ..strokeWidth = 7;
      final x = i * size.width / 12 - 40;
      canvas.drawLine(Offset(x, 0), Offset(x + 60, size.height), p);
    }
    canvas.drawCircle(
      Offset(size.width * .7, size.height * .3),
      30,
      Paint()..color = b,
    );
  }

  @override
  bool shouldRepaint(_StripesPainter old) =>
      old.a != a || old.b != b || old.bg != bg;
}

// Planet.

/// One body of the planet shader, live, in the theme's colours.
class _ModelTile extends StatelessWidget {
  const _ModelTile(this.model, {required this.on, required this.onTap});
  final int model;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: planetModels[model],
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 116,
        decoration: BoxDecoration(
          color: Skin.i.orbDark,
          borderRadius: BorderRadius.circular(Skin.i.radius(20)),
          border: Border.all(color: on ? accent : hairline, width: on ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Expanded(
              child: IgnorePointer(child: Orb(model: model)),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10, top: 2),
              child: Text(
                planetModels[model],
                style: type(
                  12.5,
                  weight: on ? 700 : 500,
                  color: on ? accent : Skin.i.orbLight.withValues(alpha: .8),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PlanetPage extends StatelessWidget {
  const _PlanetPage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    return _Page(
      title: 'Планета',
      top: const SizedBox(height: 220, child: Orb()),
      children: [
        const _Label('Модель'),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: planetModels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => _ModelTile(
              i,
              on: i == s.planetModel,
              onTap: () => s.change((s) => s.planetModel = i),
            ),
          ),
        ),
        const _Label('Цвет'),
        _Card(
          children: [
            _ColorRow(
              'Свет',
              s.orbLight,
              (c) => s.change((s) => s.orbLight = c ?? const Color(0xFFFFFFFF)),
            ),
            _ColorRow(
              'Тень',
              s.orbDark,
              (c) => s.change((s) => s.orbDark = c ?? const Color(0xFF000000)),
            ),
            _Slide(
              label: 'Яркость',
              value: s.orbBrightness,
              min: .3,
              max: 2,
              divisions: 17,
              reset: 1,
              show: (v) => '${(v * 100).round()}%',
              onChanged: (v) => s.change((s) => s.orbBrightness = v),
            ),
          ],
        ),
        const _Label('Движение'),
        _Card(
          children: [
            _Slide(
              label: 'Скорость вращения',
              value: s.orbSpeed,
              min: 0,
              max: 4,
              divisions: 16,
              reset: 1,
              show: (v) => v == 0 ? 'стоит' : '×${_times(v)}',
              onChanged: (v) => s.change((s) => s.orbSpeed = v),
            ),
          ],
        ),
        const _Label('Готовые'),
        _Card(
          children: [
            _Chips<(String, int, int)>(
              values: const [
                ('Белая', 0xFFFFFFFF, 0xFF000000),
                ('Лёд', 0xFF9FD8FF, 0xFF020A18),
                ('Марс', 0xFFFF7A45, 0xFF1A0300),
                ('Венера', 0xFFFFD580, 0xFF2A1200),
                ('Нептун', 0xFF4D7CFF, 0xFF00031A),
                ('Токсик', 0xFFB6FF3D, 0xFF061200),
                ('Неон', 0xFFFF3DDA, 0xFF14002A),
              ],
              selected: ('', s.orbLight.toARGB32(), s.orbDark.toARGB32()),
              label: (v) => v.$1,
              onSelected: (v) => s.change((s) {
                s.orbLight = Color(v.$2);
                s.orbDark = Color(v.$3);
              }),
            ),
          ],
        ),
      ],
    );
  }
}

// Layout.

class _LayoutPage extends StatelessWidget {
  const _LayoutPage();

  static const _buttons = [
    ('shuffle', 'Перемешать'),
    ('repeat', 'Повтор'),
    ('lyrics', 'Текст песни'),
    ('shp', 'Режим ЩП'),
    ('silk', 'Сияние'),
    ('sleep', 'Таймер сна'),
    ('more', 'Ещё'),
  ];

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    return _Page(
      title: 'Плеер и навигация',
      children: [
        const _Label('Кнопки плеера'),
        _Card(
          children: [
            for (final (id, name) in _buttons)
              _Toggle(
                name,
                !s.hiddenButtons.contains(id),
                (v) => s.change((s) {
                  if (v) {
                    s.hiddenButtons.remove(id);
                  } else {
                    s.hiddenButtons.add(id);
                  }
                }),
                hint: id == 'more'
                    ? 'Меню трека останется по долгому нажатию'
                    : null,
              ),
          ],
        ),
        const _Label('Мини-плеер и вкладки'),
        _Card(
          children: [
            _Toggle(
              'Полоска прогресса в мини-плеере',
              s.miniProgress,
              (v) => s.change((s) => s.miniProgress = v),
            ),
            _Toggle(
              'Подписи под вкладками',
              s.tabLabels,
              (v) => s.change((s) => s.tabLabels = v),
            ),
          ],
        ),
      ],
    );
  }
}

// Motion.

class _MotionPage extends StatelessWidget {
  const _MotionPage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    return _Page(
      title: 'Анимации',
      children: [
        const _Label('Скорость'),
        _Card(
          children: [
            _Slide(
              label: 'Все анимации',
              value: math.log(s.motion) / math.ln2,
              min: -2,
              max: math.log(3) / math.ln2,
              reset: 0,
              show: (v) {
                final m = math.pow(2, v).toDouble();
                return m < .99
                    ? 'медленнее ×${_times(1 / m)}'
                    : m > 1.01
                    ? 'быстрее ×${_times(m)}'
                    : 'обычная';
              },
              onChanged: (v) => s.change(
                (s) => s.motion = (math.pow(2, v) * 20).round() / 20,
              ),
            ),
          ],
        ),
        const _Label('Запуск'),
        _Card(
          children: [
            _Toggle(
              'Заставка Muse',
              s.intro,
              (v) => s.change((s) => s.intro = v),
              hint: 'Кольца и буквы при запуске и возвращении',
            ),
          ],
        ),
      ],
    );
  }
}

// Sharing.

class _SharePage extends StatelessWidget {
  const _SharePage();

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    void say(String text) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    return _Page(
      title: 'Обмен и сброс',
      children: [
        const _Label('Поделиться темой'),
        _Card(
          children: [
            ListTile(
              leading: MIcon(CupertinoIcons.doc_on_clipboard, color: white),
              title: Text('Скопировать код темы', style: type(15, weight: 550)),
              subtitle: Text(
                'Цвета, шрифт, иконки, формы. Свои картинки не передаются',
                style: type(12.5, color: dim),
              ),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: s.export()));
                HapticFeedback.mediumImpact();
                say('Код темы скопирован');
              },
            ),
            ListTile(
              leading: MIcon(CupertinoIcons.arrow_down_doc, color: white),
              title: Text('Вставить тему', style: type(15, weight: 550)),
              subtitle: Text('Из буфера обмена', style: type(12.5, color: dim)),
              onTap: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final ok = data?.text != null && s.import(data!.text!);
                HapticFeedback.mediumImpact();
                say(ok ? 'Тема применена' : 'В буфере нет темы Muse');
              },
            ),
          ],
        ),
        const _Label('Сброс'),
        _Card(
          children: [
            ListTile(
              leading: MIcon(
                CupertinoIcons.arrow_counterclockwise,
                color: white,
              ),
              title: Text('Всё как было', style: type(15, weight: 550)),
              subtitle: Text(
                'Чёрный, белый, Onest и исходные иконки',
                style: type(12.5, color: dim),
              ),
              onTap: () async {
                if (await confirm(
                  context,
                  'Сбросить всё оформление?',
                  'Сбросить',
                )) {
                  s.reset();
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

// Launcher icon.

class _AppIconPage extends StatefulWidget {
  const _AppIconPage();
  @override
  State<_AppIconPage> createState() => _AppIconPageState();
}

class _AppIconPageState extends State<_AppIconPage> {
  static const _channel = MethodChannel('muse/share');
  static const _icons = [
    ('classic', 'Классика'),
    ('inverse', 'Негатив'),
    ('neon', 'Неон'),
    ('ocean', 'Океан'),
    ('matrix', 'Матрица'),
    ('sunset', 'Закат'),
    ('gold', 'Золото'),
    ('paper', 'Бумага'),
  ];
  String? current;

  @override
  void initState() {
    super.initState();
    _channel
        .invokeMethod<String>('appIconCurrent')
        .then((v) {
          if (mounted) setState(() => current = v ?? 'classic');
        })
        .catchError((_) {
          if (mounted) setState(() => current = 'classic');
        });
  }

  Future<void> _pick(String name) async {
    if (name == current) return;
    HapticFeedback.mediumImpact();
    try {
      final got = await _channel.invokeMethod<String>('appIcon', name);
      if (mounted) setState(() => current = got ?? name);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Иконка сменится через пару секунд. Ярлык мог пропасть с экрана — добавь его заново из списка приложений',
            ),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Лаунчер не дал сменить иконку')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
    title: 'Иконка приложения',
    children: [
      const SizedBox(height: 16),
      GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 14,
        crossAxisSpacing: 12,
        childAspectRatio: .78,
        children: [
          for (final (name, label) in _icons)
            Pressable(
              onTap: () => _pick(name),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: name == current ? accent : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                    child: ClipOval(
                      child: Image.asset(
                        'assets/app_icons/$name.png',
                        width: 60,
                        height: 60,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    style: type(
                      12.5,
                      weight: name == current ? 650 : 500,
                      color: name == current ? white : dim,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 22, 6, 0),
        child: Text(
          'Форму (круг, квадрат, капля) задаёт сам лаунчер. На Android 13+ при включённых «тематических значках» система может перекрасить иконку по-своему.',
          style: type(12.5, color: faint),
        ),
      ),
    ],
  );
}
