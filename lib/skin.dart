import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'player_look.dart';
import 'store.dart';

export 'player_look.dart';

/// How a single icon of the app is drawn. Everything is optional: an empty
/// look keeps the original glyph.
class IconLook {
  const IconLook({
    this.glyph,
    this.image,
    this.color,
    this.scale = 1,
    this.turn = 0,
    this.mirror = false,
    this.hidden = false,
    this.tint = true,
  });

  /// A catalogue key such as `m:favorite_rounded` or `c:heart`.
  final String? glyph;

  /// File name of a picture in the app folder (icon-*.png).
  final String? image;
  final Color? color;
  final double scale;

  /// Rotation in quarter turns, fractional allowed.
  final double turn;
  final bool mirror, hidden;

  /// Paints a custom picture in the icon colour instead of its own colours.
  final bool tint;

  bool get replaces => glyph != null || image != null || hidden;
  bool get isEmpty =>
      !replaces && color == null && scale == 1 && turn == 0 && !mirror;

  IconLook copy({
    Object? glyph = _keep,
    Object? image = _keep,
    Object? color = _keep,
    double? scale,
    double? turn,
    bool? mirror,
    bool? hidden,
    bool? tint,
  }) => IconLook(
    glyph: glyph == _keep ? this.glyph : glyph as String?,
    image: image == _keep ? this.image : image as String?,
    color: color == _keep ? this.color : color as Color?,
    scale: scale ?? this.scale,
    turn: turn ?? this.turn,
    mirror: mirror ?? this.mirror,
    hidden: hidden ?? this.hidden,
    tint: tint ?? this.tint,
  );

  Map<String, Object?> toJson({bool portable = false}) => {
    if (glyph != null) 'g': glyph,
    if (image != null && !portable) 'i': image,
    if (color != null) 'c': color!.toARGB32(),
    if (scale != 1) 's': scale,
    if (turn != 0) 't': turn,
    if (mirror) 'm': true,
    if (hidden) 'h': true,
    if (!tint) 'n': true,
  };

  static IconLook fromJson(Map data) {
    final image = data['i'];
    return IconLook(
      glyph: data['g'] is String ? data['g'] as String : null,
      image: image is String && RegExp(r'^icon-[0-9]+\.png$').hasMatch(image)
          ? image
          : null,
      color: data['c'] is int ? Color(data['c'] as int) : null,
      scale: ((data['s'] as num?)?.toDouble() ?? 1).clamp(.4, 2.5),
      turn: ((data['t'] as num?)?.toDouble() ?? 0).clamp(-4, 4),
      mirror: data['m'] == true,
      hidden: data['h'] == true,
      tint: data['n'] != true,
    );
  }
}

const _keep = Object();

/// The icon families the whole app can switch to at once.
enum IconSet {
  phosphorThin('Phosphor Thin'),
  phosphorLight('Phosphor Light'),
  phosphor('Phosphor'),
  phosphorBold('Phosphor Bold'),
  phosphorFill('Phosphor Fill'),
  lucideLight('Lucide Light'),
  lucide('Lucide'),
  lucideBold('Lucide Bold'),
  original('Классика'),
  material('Material'),
  outlined('Контур'),
  rounded('Мягкие'),
  sharp('Острые');

  const IconSet(this.label);
  final String label;
}

enum CoverTone {
  mono('Ч/Б'),
  color('Цвет'),
  accent('Акцент'),
  sepia('Сепия');

  const CoverTone(this.label);
  final String label;
}

enum ButtonShape {
  circle('Круг'),
  squircle('Скруглённые'),
  square('Квадрат');

  const ButtonShape(this.label);
  final String label;
}

/// Everything the user can restyle. One instance, changed in place; every
/// change repaints the whole app and is saved a moment later.
class Skin extends ChangeNotifier {
  Skin._();
  static final i = Skin._();

  // Palette.
  Color background = const Color(0xFF000000);
  Color text = const Color(0xFFFFFFFF);
  Color accent = const Color(0xFFFFFFFF);
  Color panel = const Color(0xFF000000);
  Color? iconColor;
  double dimAlpha = .60, faintAlpha = .38, lineAlpha = .12;

  // Type.
  String font = 'Onest';
  double textScale = 1;
  int weightShift = 0;
  double letterSpacing = 0;

  // Icons.
  IconSet iconSet = IconSet.phosphor;
  double iconScale = 1;
  bool animatedIcons = true;
  Map<String, IconLook> icons = {};

  // Shapes.
  double coverRadius = 1, panelRadius = 1;
  ButtonShape buttonShape = ButtonShape.circle;
  CoverTone coverTone = CoverTone.mono;

  // Glass.
  double glassBlur = 1, glassTint = 0, glassLens = 1;
  bool glassRim = true;
  Color glassColor = const Color(0xFFFFFFFF);

  // Planet.
  Color orbLight = const Color(0xFFFFFFFF), orbDark = const Color(0xFF000000);
  double orbBrightness = 1, orbSpeed = 1;

  /// Index into [planetModels]; the shader draws a different body for each.
  int planetModel = 0;

  // Motion and layout.
  double motion = 1;
  bool intro = true, tabLabels = false, miniProgress = true;
  Set<String> hiddenButtons = {};

  /// Layout of the full and the mini player.
  PlayerLook player = PlayerLook();

  /// Bumped on every change, for widgets that cache what they draw.
  int revision = 0;

  String? _dir;

  Color get dim => text.withValues(alpha: dimAlpha * text.a);
  Color get faint => text.withValues(alpha: faintAlpha * text.a);
  Color get hairline => text.withValues(alpha: lineAlpha * text.a);
  Color get onAccent => contrast(accent);
  bool get light => background.computeLuminance() > .45;

  /// Black or white, whichever reads better on [c].
  static Color contrast(Color c) => c.computeLuminance() > .42
      ? const Color(0xFF000000)
      : const Color(0xFFFFFFFF);

  /// Font family for [type]; null means the system font.
  String? get family => font == 'system' ? null : font;

  /// Wide faces are set a little smaller so lines keep their length.
  double get fontScale => fontScales[font] ?? 1;

  double radius(double r) => r * panelRadius;

  // Persistence.

  Map<String, Object?> toJson({bool portable = false}) => {
    'v': 2,
    'bg': background.toARGB32(),
    'text': text.toARGB32(),
    'accent': accent.toARGB32(),
    'panel': panel.toARGB32(),
    if (iconColor != null) 'iconColor': iconColor!.toARGB32(),
    'dim': dimAlpha,
    'faint': faintAlpha,
    'line': lineAlpha,
    'font': font,
    'textScale': textScale,
    'weight': weightShift,
    'spacing': letterSpacing,
    'iconSet': iconSet.name,
    'iconScale': iconScale,
    'animated': animatedIcons,
    'icons': {
      for (final e in icons.entries)
        if (!e.value.isEmpty) e.key: e.value.toJson(portable: portable),
    },
    'coverRadius': coverRadius,
    'panelRadius': panelRadius,
    'buttonShape': buttonShape.name,
    'coverTone': coverTone.name,
    'glassBlur': glassBlur,
    'glassTint': glassTint,
    'glassLens': glassLens,
    'glassRim': glassRim,
    'glassColor': glassColor.toARGB32(),
    'orbLight': orbLight.toARGB32(),
    'orbDark': orbDark.toARGB32(),
    'orbBright': orbBrightness,
    'orbSpeed': orbSpeed,
    'planet': planetModel,
    'motion': motion,
    'intro': intro,
    'tabLabels': tabLabels,
    'miniProgress': miniProgress,
    'hidden': hiddenButtons.toList()..sort(),
    'player': player.toJson(),
  };

  /// Applies [data] over the defaults. Unknown or broken fields are ignored.
  void _read(Map data) {
    _defaults();
    Color color(String key, Color fallback) =>
        data[key] is int ? Color(data[key] as int) : fallback;
    double number(String key, double fallback, double low, double high) {
      final v = data[key];
      return v is num && v.isFinite ? v.toDouble().clamp(low, high) : fallback;
    }

    bool flag(String key, bool fallback) =>
        data[key] is bool ? data[key] as bool : fallback;
    background = color('bg', background);
    text = color('text', text);
    accent = color('accent', accent);
    panel = color('panel', panel);
    iconColor = data['iconColor'] is int ? Color(data['iconColor']) : null;
    dimAlpha = number('dim', dimAlpha, .1, 1);
    faintAlpha = number('faint', faintAlpha, .05, 1);
    lineAlpha = number('line', lineAlpha, 0, .6);
    final asked = _legacyFonts[data['font']] ?? data['font'];
    if (asked is String && fonts.containsKey(asked)) {
      font = asked;
    }
    textScale = number('textScale', 1, .75, 1.4);
    weightShift = number('weight', 0, -300, 300).round();
    letterSpacing = number('spacing', 0, -1, 3);
    iconSet = IconSet.values.asNameMap()[data['iconSet']] ?? IconSet.phosphor;
    // Themes saved before the new sets kept the old default by accident.
    if ((data['v'] as num? ?? 1) < 2 && iconSet == IconSet.original) {
      iconSet = IconSet.phosphor;
    }
    iconScale = number('iconScale', 1, .6, 1.6);
    animatedIcons = flag('animated', true);
    final list = data['icons'];
    icons = {
      if (list is Map)
        for (final e in list.entries)
          if (e.key is String && e.value is Map)
            e.key as String: IconLook.fromJson(e.value as Map),
    };
    coverRadius = number('coverRadius', 1, 0, 6);
    panelRadius = number('panelRadius', 1, 0, 2);
    buttonShape =
        ButtonShape.values.asNameMap()[data['buttonShape']] ??
        ButtonShape.circle;
    coverTone =
        CoverTone.values.asNameMap()[data['coverTone']] ?? CoverTone.mono;
    glassBlur = number('glassBlur', 1, 0, 3);
    glassTint = number('glassTint', 0, 0, .6);
    glassLens = number('glassLens', 1, 0, 2.5);
    glassRim = flag('glassRim', true);
    glassColor = color('glassColor', glassColor);
    orbLight = color('orbLight', orbLight);
    orbDark = color('orbDark', orbDark);
    orbBrightness = number('orbBright', 1, .3, 2);
    orbSpeed = number('orbSpeed', 1, 0, 4);
    planetModel = number('planet', 0, 0, planetModels.length - 1.0).round();
    motion = number('motion', 1, .25, 3);
    intro = flag('intro', true);
    tabLabels = flag('tabLabels', false);
    miniProgress = flag('miniProgress', true);
    hiddenButtons = {
      if (data['hidden'] is List)
        for (final v in data['hidden'] as List)
          if (v is String) v,
    };
    player = PlayerLook.fromJson(data['player']);
  }

  void _defaults() {
    background = const Color(0xFF000000);
    text = const Color(0xFFFFFFFF);
    accent = const Color(0xFFFFFFFF);
    panel = const Color(0xFF000000);
    iconColor = null;
    dimAlpha = .60;
    faintAlpha = .38;
    lineAlpha = .12;
    font = 'Onest';
    textScale = 1;
    weightShift = 0;
    letterSpacing = 0;
    iconSet = IconSet.phosphor;
    iconScale = 1;
    animatedIcons = true;
    icons = {};
    coverRadius = 1;
    panelRadius = 1;
    buttonShape = ButtonShape.circle;
    coverTone = CoverTone.mono;
    glassBlur = 1;
    glassTint = 0;
    glassLens = 1;
    glassRim = true;
    glassColor = const Color(0xFFFFFFFF);
    orbLight = const Color(0xFFFFFFFF);
    orbDark = const Color(0xFF000000);
    orbBrightness = 1;
    orbSpeed = 1;
    planetModel = 0;
    motion = 1;
    intro = true;
    tabLabels = false;
    miniProgress = true;
    hiddenButtons = {};
    player = PlayerLook();
  }

  Future<void> load() async {
    try {
      _dir = await Store.channel.invokeMethod<String>('filesDir');
    } catch (_) {}
    final data = await Store.read('skin');
    if (data is Map) {
      try {
        _read(data);
      } catch (e) {
        debugPrint('muse: skin unreadable: $e');
        _defaults();
      }
    }
    _drop();
    _applyGlobals();
  }

  /// Forgets pictures that are gone from the disk.
  void _drop() {
    final dir = _dir;
    if (dir == null) return;
    icons.updateAll(
      (_, look) =>
          look.image != null && !File('$dir/${look.image}').existsSync()
          ? look.copy(image: null)
          : look,
    );
  }

  File? imageFile(String name) => _dir == null ? null : File('$_dir/$name');

  Timer? _save;

  /// Changes the skin: [edit] mutates it, the app repaints, and the result is
  /// written to disk once the edits stop for a moment.
  void change(void Function(Skin s) edit) {
    edit(this);
    _changed();
  }

  void _changed() {
    revision++;
    _applyGlobals();
    notifyListeners();
    // Marking is cheap and idempotent within a frame: however many edits a
    // slider sends, the app rebuilds once per frame.
    refreshTree();
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), save);
  }

  Future<void> save() async {
    _save?.cancel();
    await Store.write('skin', toJson());
    _sweep();
  }

  /// Deletes icon pictures nothing points to any more.
  Future<void> _sweep() async {
    final dir = _dir;
    if (dir == null) return;
    final used = {for (final l in icons.values) ?l.image};
    try {
      await for (final f in Directory(dir).list()) {
        final name = f.uri.pathSegments.last;
        if (f is File &&
            RegExp(r'^icon-[0-9]+\.png$').hasMatch(name) &&
            !used.contains(name)) {
          await FileImage(f).evict();
          await f.delete();
        }
      }
    } catch (_) {}
  }

  void _applyGlobals() {
    timeDilation = 1 / motion;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
        statusBarBrightness: light ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: const Color(0x00000000),
        systemNavigationBarIconBrightness: light
            ? Brightness.dark
            : Brightness.light,
      ),
    );
  }

  void reset() {
    _defaults();
    _changed();
  }

  /// Takes the colours, type and shapes of a preset, keeps per-icon edits.
  void applyPreset(SkinPreset p) {
    final keep = icons, layout = player;
    _read(p.data);
    icons = keep;
    player = layout;
    _changed();
  }

  String export() =>
      base64Url.encode(utf8.encode(jsonEncode(toJson(portable: true))));

  /// Reads a theme exported by [export] or plain JSON. Returns false when the
  /// text is not a theme.
  bool import(String code) {
    Object? data;
    final trimmed = code.trim();
    try {
      data = jsonDecode(trimmed);
    } catch (_) {
      try {
        data = jsonDecode(
          utf8.decode(
            base64Url.decode(
              base64Url.normalize(trimmed.replaceAll(RegExp(r'\s'), '')),
            ),
          ),
        );
      } catch (_) {}
    }
    if (data is! Map || (data['v'] != 1 && data['v'] != 2)) return false;
    final keepImages = {
      for (final e in icons.entries)
        if (e.value.image != null) e.key: e.value.image,
    };
    _read(data);
    // A shared theme carries no pictures; keep the user's own.
    for (final e in keepImages.entries) {
      final look = icons[e.key];
      if (look != null && look.glyph == null && !look.hidden) {
        icons[e.key] = look.copy(image: e.value);
      } else if (look == null) {
        icons[e.key] = IconLook(image: e.value);
      }
    }
    _changed();
    return true;
  }

  // Icons.

  IconLook look(String id) => icons[id] ?? const IconLook();

  void setLook(String id, IconLook look) {
    if (look.isEmpty) {
      icons.remove(id);
    } else {
      icons[id] = look;
    }
    _changed();
  }

  void clearIcons() {
    icons = {};
    iconSet = IconSet.phosphor;
    iconScale = 1;
    iconColor = null;
    _changed();
  }

  /// Picks a picture from the phone, squares it to 256 px and keeps it in the
  /// app folder. Returns the file name, or null when nothing was chosen.
  Future<String?> pickImage() async {
    final src = await const MethodChannel('muse/share')
        .invokeMethod<String>('wavePhoto');
    if (src == null) return null;
    if (src == 'error') throw const FormatException();
    _dir ??= await Store.channel.invokeMethod<String>('filesDir');
    final temp = File(src);
    ui.ImmutableBuffer? bytes;
    ui.ImageDescriptor? desc;
    ui.Codec? codec;
    ui.Image? image;
    try {
      bytes = await ui.ImmutableBuffer.fromFilePath(src);
      desc = await ui.ImageDescriptor.encoded(bytes);
      final ratio = math.min(1.0, 256 / math.max(desc.width, desc.height));
      codec = await desc.instantiateCodec(
        targetWidth: math.max(1, (desc.width * ratio).round()),
        targetHeight: math.max(1, (desc.height * ratio).round()),
      );
      image = (await codec.getNextFrame()).image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw const FormatException();
      final name = 'icon-${DateTime.now().microsecondsSinceEpoch}.png';
      await File('$_dir/$name')
          .writeAsBytes(png.buffer.asUint8List(), flush: true);
      return name;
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

  /// The planet is drawn in grey: paint its shadows and light in two colours.
  ColorFilter? get orbFilter {
    if (orbLight.toARGB32() == 0xFFFFFFFF &&
        orbDark.toARGB32() == 0xFF000000 &&
        orbBrightness == 1) {
      return null;
    }
    return ColorFilter.matrix(
      _ramp(orbDark, orbLight, brightness: orbBrightness),
    );
  }

  /// Colour filter for album artwork.
  ColorFilter? get coverFilter => switch (coverTone) {
    CoverTone.color => null,
    CoverTone.mono => const ColorFilter.matrix([
      0.30, 0.59, 0.11, 0, -18, //
      0.30, 0.59, 0.11, 0, -18,
      0.30, 0.59, 0.11, 0, -18,
      0, 0, 0, 1, 0,
    ]),
    CoverTone.sepia => const ColorFilter.matrix([
      0.393, 0.769, 0.189, 0, 0, //
      0.349, 0.686, 0.168, 0, 0,
      0.272, 0.534, 0.131, 0, 0,
      0, 0, 0, 1, 0,
    ]),
    CoverTone.accent => ColorFilter.matrix(_duotone(background, accent)),
  };

  static List<double> _duotone(Color dark, Color light) =>
      _ramp(dark, light, weights: const [.30, .59, .11]);

  /// Maps the brightness of a pixel onto the line from [dark] to [light].
  static List<double> _ramp(
    Color dark,
    Color light, {
    List<double> weights = const [1 / 3, 1 / 3, 1 / 3],
    double brightness = 1,
  }) {
    List<double> row(double from, double to) {
      final d = (to - from) * brightness;
      return [weights[0] * d, weights[1] * d, weights[2] * d, 0, from * 255];
    }

    return [
      ...row(dark.r, light.r),
      ...row(dark.g, light.g),
      ...row(dark.b, light.b),
      0,
      0,
      0,
      1,
      0,
    ];
  }

  // Shape of round buttons.
  ShapeBorder buttonBorder(double size, {BorderSide side = BorderSide.none}) =>
      switch (buttonShape) {
        ButtonShape.circle => CircleBorder(side: side),
        ButtonShape.squircle => RoundedSuperellipseBorder(
          side: side,
          borderRadius: BorderRadius.circular(size * .34),
        ),
        ButtonShape.square => RoundedRectangleBorder(
          side: side,
          borderRadius: BorderRadius.circular(size * .12),
        ),
      };
}

/// Fonts offered in the editor, by family, with the name shown.
/// All carry Cyrillic; the variable ones take any weight.
const fonts = {
  'Onest': 'Onest',
  'Unbounded': 'Unbounded',
  'Manrope': 'Manrope',
  'GolosText': 'Golos',
  'Exo2': 'Exo 2',
  'Jura': 'Jura',
  'Comfortaa': 'Comfortaa',
  'TenorSans': 'Tenor Sans',
  'PlayfairDisplay': 'Playfair',
  'Cormorant': 'Cormorant',
  'OldStandard': 'Old Standard',
  'RussoOne': 'Russo One',
  'PressStart2P': 'Press Start',
  'system': 'Системный',
};

const fontScales = {
  'Unbounded': .88,
  'RussoOne': .94,
  'PressStart2P': .62,
  'Cormorant': 1.12,
  'Jura': 1.04,
  'Comfortaa': .96,
};

/// Keys of fonts that were dropped, and what replaces them.
const _legacyFonts = {
  'condensed': 'Jura',
  'serif': 'PlayfairDisplay',
  'mono': 'PressStart2P',
};

/// Bodies the planet shader can draw, by index.
const planetModels = [
  'Сатурн',
  'Луна',
  'Глобус',
  'Юпитер',
  'Атом',
  'Чёрная дыра',
  'Пыль',
];

class SkinPreset {
  const SkinPreset(this.name, this.data);
  final String name;
  final Map<String, Object?> data;

  Color get background => Color(data['bg'] as int? ?? 0xFF000000);
  Color get text => Color(data['text'] as int? ?? 0xFFFFFFFF);
  Color get accent => Color(data['accent'] as int? ?? 0xFFFFFFFF);
}

const presets = [
  SkinPreset('Muse', {'v': 2}),
  SkinPreset('Полночь', {
    'v': 2,
    'bg': 0xFF060B1A,
    'panel': 0xFF0B1328,
    'text': 0xFFE8EEFF,
    'accent': 0xFF6EA8FF,
    'coverTone': 'color',
    'orbLight': 0xFF8FB8FF,
    'orbDark': 0xFF02040C,
    'glassColor': 0xFF9CC2FF,
    'glassTint': .04,
    'font': 'Manrope',
    'iconSet': 'phosphorLight',
    'planet': 1,
  }),
  SkinPreset('Неон', {
    'v': 2,
    'bg': 0xFF07000F,
    'panel': 0xFF120022,
    'text': 0xFFFFFFFF,
    'accent': 0xFFFF2BD6,
    'iconColor': 0xFF34F5FF,
    'coverTone': 'color',
    'orbLight': 0xFFFF5BE1,
    'orbDark': 0xFF0A0030,
    'glassColor': 0xFFFF2BD6,
    'glassTint': .06,
    'font': 'Unbounded',
    'weight': 0,
    'iconSet': 'phosphorThin',
    'planet': 4,
  }),
  SkinPreset('Матрица', {
    'v': 2,
    'bg': 0xFF000800,
    'panel': 0xFF001100,
    'text': 0xFF3DFF6E,
    'accent': 0xFF3DFF6E,
    'coverTone': 'accent',
    'orbLight': 0xFF3DFF6E,
    'orbDark': 0xFF000800,
    'glassColor': 0xFF3DFF6E,
    'glassTint': .03,
    'coverRadius': 0.0,
    'panelRadius': 0.3,
    'buttonShape': 'square',
    'font': 'Jura',
    'iconSet': 'lucide',
    'planet': 2,
  }),
  SkinPreset('Сепия', {
    'v': 2,
    'bg': 0xFF1A130C,
    'panel': 0xFF241A10,
    'text': 0xFFF3E3C8,
    'accent': 0xFFE0A85C,
    'coverTone': 'sepia',
    'orbLight': 0xFFF3D19C,
    'orbDark': 0xFF1A0F05,
    'glassColor': 0xFFF3E3C8,
    'font': 'Cormorant',
    'iconSet': 'phosphorLight',
    'planet': 3,
  }),
  SkinPreset('Закат', {
    'v': 2,
    'bg': 0xFF140508,
    'panel': 0xFF22090D,
    'text': 0xFFFFE9E1,
    'accent': 0xFFFF6A3D,
    'coverTone': 'color',
    'orbLight': 0xFFFFB36B,
    'orbDark': 0xFF3A0010,
    'glassColor': 0xFFFFB199,
    'glassTint': .04,
    'buttonShape': 'squircle',
    'font': 'Comfortaa',
    'iconSet': 'phosphorBold',
    'planet': 5,
  }),
  SkinPreset('Бумага', {
    'v': 2,
    'bg': 0xFFF4F1EA,
    'panel': 0xFFFFFFFF,
    'text': 0xFF151515,
    'accent': 0xFF151515,
    'coverTone': 'color',
    'dim': .62,
    'faint': .42,
    'line': .14,
    'glassColor': 0xFF000000,
    'glassTint': .03,
    'orbLight': 0xFF151515,
    'orbDark': 0xFFF4F1EA,
    'font': 'PlayfairDisplay',
    'iconSet': 'lucideLight',
    'planet': 0,
  }),
  SkinPreset('Лёд', {
    'v': 2,
    'bg': 0xFFEAF3FA,
    'panel': 0xFFF7FBFF,
    'text': 0xFF0D2233,
    'accent': 0xFF1C7CD6,
    'coverTone': 'color',
    'orbLight': 0xFF1C7CD6,
    'orbDark': 0xFFEAF3FA,
    'glassColor': 0xFF1C7CD6,
    'glassTint': .04,
    'buttonShape': 'squircle',
    'font': 'Exo2',
    'iconSet': 'phosphor',
    'planet': 6,
  }),
];

/// Marks every widget dirty and every render object for repaint, so values
/// read straight from [Skin] (colours, fonts, icons) show up at once.
bool _built = false, _painted = false;

void refreshTree() {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  if (!_built) {
    _built = true;
    void build(Element e) {
      e.markNeedsBuild();
      e.visitChildren(build);
    }

    root.visitChildren(build);
  }
  if (!_painted) {
    _painted = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _built = _painted = false;
      void paint(Element e) {
        if (e is RenderObjectElement) {
          final r = e.renderObject;
          if (r.attached) {
            r.markNeedsPaint();
            if (r is RenderParagraph) r.markNeedsLayout();
          }
        }
        e.visitChildren(paint);
      }

      WidgetsBinding.instance.rootElement?.visitChildren(paint);
    });
  }
  SchedulerBinding.instance.ensureVisualUpdate();
}

/// [HapticFeedback] that keeps quiet when the user turned vibration off.
abstract final class Haptics {
  static bool get _on => Skin.i.player.haptics;
  static Future<void> lightImpact() =>
      _on ? HapticFeedback.lightImpact() : Future.value();
  static Future<void> mediumImpact() =>
      _on ? HapticFeedback.mediumImpact() : Future.value();
  static Future<void> heavyImpact() =>
      _on ? HapticFeedback.heavyImpact() : Future.value();
  static Future<void> selectionClick() =>
      _on ? HapticFeedback.selectionClick() : Future.value();
  static Future<void> vibrate() =>
      _on ? HapticFeedback.vibrate() : Future.value();
}
