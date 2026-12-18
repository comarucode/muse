// ignore_for_file: non_const_argument_for_const_parameter
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'glyph_table.dart';
import 'glyph_table_extra.dart';
import 'skin.dart';

/// One icon of the app that can be restyled.
class AppIcon {
  const AppIcon(this.id, this.glyph, this.name, this.group, this.material);
  final String id;

  /// The original glyph; null for icons Muse draws itself.
  final IconData? glyph;
  final String name, group;

  /// Closest Material icon name, base form.
  final String material;
}

const _c = 'CupertinoIcons';

/// Every icon Muse shows. Painted ones (play, skip, heart, modes) come first:
/// they keep their animation until replaced.
const appIcons = <AppIcon>[
  // Player.
  AppIcon(
    'play',
    CupertinoIcons.play_fill,
    'Воспроизвести',
    'Плеер',
    'play_arrow',
  ),
  AppIcon('pause', CupertinoIcons.pause_fill, 'Пауза', 'Плеер', 'pause'),
  AppIcon(
    'next',
    CupertinoIcons.forward_end_fill,
    'Следующий трек',
    'Плеер',
    'skip_next',
  ),
  AppIcon(
    'previous',
    CupertinoIcons.backward_end_fill,
    'Предыдущий трек',
    'Плеер',
    'skip_previous',
  ),
  AppIcon(
    'heart',
    CupertinoIcons.heart,
    'Нравится',
    'Плеер',
    'favorite_border',
  ),
  AppIcon(
    'heart_fill',
    CupertinoIcons.heart_fill,
    'Нравится (вкл.)',
    'Плеер',
    'favorite',
  ),
  AppIcon('shuffle', CupertinoIcons.shuffle, 'Перемешать', 'Плеер', 'shuffle'),
  AppIcon('repeat', CupertinoIcons.repeat, 'Повтор', 'Плеер', 'repeat'),
  AppIcon(
    'lyrics',
    CupertinoIcons.quote_bubble,
    'Текст песни',
    'Плеер',
    'lyrics',
  ),
  AppIcon(
    'lyrics_fill',
    CupertinoIcons.quote_bubble_fill,
    'Текст песни (вкл.)',
    'Плеер',
    'lyrics',
  ),
  AppIcon(
    'shp',
    CupertinoIcons.photo_on_rectangle,
    'Режим ЩП / фон',
    'Плеер',
    'photo_library',
  ),
  AppIcon('silk', null, 'Сияние', 'Плеер', 'graphic_eq'),
  AppIcon('sleep', CupertinoIcons.moon, 'Таймер сна', 'Плеер', 'bedtime'),
  AppIcon(
    'sleep_on',
    CupertinoIcons.moon_stars_fill,
    'Таймер сна (вкл.)',
    'Плеер',
    'nights_stay',
  ),
  AppIcon(
    'output',
    CupertinoIcons.speaker_2,
    'Где играет',
    'Плеер',
    'speaker_group',
  ),
  AppIcon('more', CupertinoIcons.ellipsis, 'Ещё', 'Плеер', 'more_horiz'),
  AppIcon(
    'queue',
    CupertinoIcons.list_bullet,
    'Очередь',
    'Плеер',
    'queue_music',
  ),
  AppIcon(
    'collapse',
    CupertinoIcons.chevron_down,
    'Свернуть',
    'Плеер',
    'keyboard_arrow_down',
  ),
  AppIcon(
    'drag',
    CupertinoIcons.line_horizontal_3,
    'Перетащить',
    'Плеер',
    'drag_handle',
  ),
  AppIcon(
    'mute',
    CupertinoIcons.speaker_slash_fill,
    'Без звука',
    'Плеер',
    'volume_off',
  ),
  AppIcon(
    'quiet',
    CupertinoIcons.speaker_1_fill,
    'Тихо',
    'Плеер',
    'volume_down',
  ),
  AppIcon(
    'loud',
    CupertinoIcons.speaker_3_fill,
    'Громко',
    'Плеер',
    'volume_up',
  ),
  AppIcon(
    'dim_less',
    CupertinoIcons.sun_min,
    'Тусклее',
    'Плеер',
    'brightness_low',
  ),
  AppIcon(
    'dim_more',
    CupertinoIcons.sun_max,
    'Ярче',
    'Плеер',
    'brightness_high',
  ),
  AppIcon(
    'layers',
    CupertinoIcons.square_stack_3d_up,
    'Слои сияния',
    'Плеер',
    'layers',
  ),
  AppIcon(
    'equalizer',
    CupertinoIcons.slider_horizontal_3,
    'Эквалайзер',
    'Плеер',
    'tune',
  ),
  // Navigation.
  AppIcon('home', CupertinoIcons.house, 'Главная', 'Навигация', 'home'),
  AppIcon(
    'home_fill',
    CupertinoIcons.house_fill,
    'Главная (вкл.)',
    'Навигация',
    'home',
  ),
  AppIcon('search', CupertinoIcons.search, 'Поиск', 'Навигация', 'search'),
  AppIcon(
    'recognize',
    CupertinoIcons.waveform,
    'Что играет',
    'Навигация',
    'graphic_eq',
  ),
  AppIcon(
    'library',
    CupertinoIcons.square_stack,
    'Медиатека',
    'Навигация',
    'library_music',
  ),
  AppIcon(
    'library_fill',
    CupertinoIcons.square_stack_fill,
    'Медиатека (вкл.)',
    'Навигация',
    'library_music',
  ),
  AppIcon(
    'back',
    CupertinoIcons.chevron_left,
    'Назад',
    'Навигация',
    'arrow_back_ios_new',
  ),
  AppIcon(
    'forward',
    CupertinoIcons.chevron_right,
    'Открыть',
    'Навигация',
    'chevron_right',
  ),
  AppIcon('close', CupertinoIcons.xmark, 'Закрыть', 'Навигация', 'close'),
  AppIcon(
    'close_circle',
    CupertinoIcons.xmark_circle,
    'Закрыть (круг)',
    'Навигация',
    'cancel',
  ),
  AppIcon(
    'settings',
    CupertinoIcons.gear_alt,
    'Настройки',
    'Навигация',
    'settings',
  ),
  AppIcon(
    'link',
    CupertinoIcons.arrow_up_right,
    'Внешняя ссылка',
    'Навигация',
    'north_east',
  ),
  // Library and tracks.
  AppIcon('add', CupertinoIcons.plus, 'Создать', 'Медиатека', 'add'),
  AppIcon(
    'add_circle',
    CupertinoIcons.add_circled,
    'Добавить в плейлист',
    'Медиатека',
    'add_circle',
  ),
  AppIcon(
    'added',
    CupertinoIcons.check_mark_circled_solid,
    'Уже в плейлисте',
    'Медиатека',
    'check_circle',
  ),
  AppIcon(
    'playlist',
    CupertinoIcons.music_note_list,
    'Плейлист',
    'Медиатека',
    'queue_music',
  ),
  AppIcon(
    'note',
    CupertinoIcons.music_note_2,
    'Нота',
    'Медиатека',
    'music_note',
  ),
  AppIcon(
    'play_next',
    CupertinoIcons.text_insert,
    'Играть следующим',
    'Медиатека',
    'playlist_play',
  ),
  AppIcon(
    'append',
    CupertinoIcons.text_append,
    'В конец очереди',
    'Медиатека',
    'playlist_add',
  ),
  AppIcon('artist', CupertinoIcons.person, 'Об артисте', 'Медиатека', 'person'),
  AppIcon(
    'wave',
    CupertinoIcons.dot_radiowaves_left_right,
    'Волна по треку',
    'Медиатека',
    'radio',
  ),
  AppIcon(
    'waveform',
    CupertinoIcons.waveform,
    'Источник: аудио',
    'Медиатека',
    'graphic_eq',
  ),
  AppIcon(
    'globe',
    CupertinoIcons.globe,
    'Источник: сеть / перевод',
    'Медиатека',
    'language',
  ),
  AppIcon('share', CupertinoIcons.share, 'Поделиться', 'Медиатека', 'share'),
  AppIcon('lock', CupertinoIcons.lock_fill, 'Недоступен', 'Медиатека', 'lock'),
  AppIcon(
    'clear',
    CupertinoIcons.xmark,
    'Очистить поиск',
    'Медиатека',
    'close',
  ),
  // Downloads.
  AppIcon(
    'download',
    CupertinoIcons.arrow_down_to_line,
    'Скачать',
    'Загрузки',
    'download',
  ),
  AppIcon(
    'downloads',
    CupertinoIcons.arrow_down_circle,
    'Раздел загрузок',
    'Загрузки',
    'download_for_offline',
  ),
  AppIcon(
    'retry',
    CupertinoIcons.arrow_clockwise,
    'Повторить',
    'Загрузки',
    'replay',
  ),
  AppIcon('refresh', CupertinoIcons.refresh, 'Обновить', 'Загрузки', 'refresh'),
  AppIcon('delete', CupertinoIcons.trash, 'Удалить', 'Загрузки', 'delete'),
  AppIcon('check', CupertinoIcons.check_mark, 'Готово', 'Загрузки', 'done'),
  AppIcon(
    'checkmark',
    CupertinoIcons.checkmark,
    'Выбрано',
    'Загрузки',
    'check',
  ),
  AppIcon('wifi', CupertinoIcons.wifi, 'Wi-Fi', 'Загрузки', 'wifi'),
  AppIcon(
    'cellular',
    Icons.signal_cellular_alt_rounded,
    'Мобильная сеть',
    'Загрузки',
    'signal_cellular_alt',
  ),
  AppIcon(
    'phone',
    CupertinoIcons.device_phone_portrait,
    'Память телефона',
    'Загрузки',
    'smartphone',
  ),
  AppIcon('sd', Icons.sd_card_outlined, 'Карта памяти', 'Загрузки', 'sd_card'),
  // Settings.
  AppIcon('photo', CupertinoIcons.photo, 'Фото', 'Настройки', 'photo'),
  AppIcon('info', CupertinoIcons.info, 'О приложении', 'Настройки', 'info'),
  AppIcon(
    'palette',
    CupertinoIcons.paintbrush,
    'Оформление',
    'Настройки',
    'palette',
  ),
];

const iconGroups = ['Плеер', 'Навигация', 'Медиатека', 'Загрузки', 'Настройки'];

final Map<String, AppIcon> _byId = {for (final a in appIcons) a.id: a};

/// The original glyph → id. The first id wins where two share a glyph.
final Map<(String?, int), String> _byGlyph = () {
  final map = <(String?, int), String>{};
  for (final a in appIcons) {
    final g = a.glyph;
    if (g != null) map.putIfAbsent((g.fontFamily, g.codePoint), () => a.id);
  }
  return map;
}();

AppIcon? appIcon(String id) => _byId[id];

String? idOf(IconData? icon) =>
    icon == null ? null : _byGlyph[(icon.fontFamily, icon.codePoint)];

// Catalogue.

class Glyph {
  const Glyph(this.key, this.name, this.data);

  /// `c:name` for Cupertino, `m:name` for Material.
  final String key;
  final String name;
  final IconData data;
}

List<Glyph> _parse(
  String table,
  String prefix,
  IconData Function(int, bool) make,
) => [
  for (final part in table.split(';'))
    if (part.isNotEmpty)
      () {
        final i = part.indexOf(':');
        final rtl = part.endsWith('!');
        final hex = part.substring(i + 1, rtl ? part.length - 1 : null);
        final name = part.substring(0, i);
        return Glyph(
          '$prefix:$name',
          name,
          make(int.parse(hex, radix: 16), rtl),
        );
      }(),
];

late final List<Glyph> cupertinoCatalog = _parse(
  cupertinoGlyphs,
  'c',
  (cp, rtl) => IconData(
    cp,
    fontFamily: _c,
    fontPackage: 'cupertino_icons',
    matchTextDirection: rtl,
  ),
);

late final List<Glyph> materialCatalog = _parse(
  materialGlyphs,
  'm',
  (cp, rtl) =>
      IconData(cp, fontFamily: 'MaterialIcons', matchTextDirection: rtl),
);

late final Map<String, Glyph> _glyphs = {
  for (final g in cupertinoCatalog) g.key: g,
  for (final g in materialCatalog) g.key: g,
};

Map<String, int> _codes(String table) => {
  for (final part in table.split(';'))
    if (part.isNotEmpty)
      part.substring(0, part.indexOf(':')): int.parse(
        part.substring(part.indexOf(':') + 1),
        radix: 16,
      ),
};

late final Map<String, int> _phosphor = _codes(phosphorGlyphs);
late final Map<String, int> _lucide = _codes(lucideGlyphs);

/// Weights of the two modern families, by key prefix.
const phosphorStyles = {
  'pt': 'PhosphorThin',
  'pl': 'PhosphorLight',
  'p': 'PhosphorRegular',
  'pb': 'PhosphorBold',
  'pf': 'PhosphorFill',
};
const lucideStyles = {'ll': 'Lucide200', 'l': 'Lucide400', 'lb': 'Lucide600'};

IconData _phosphorData(int cp, String family) =>
    IconData(cp, fontFamily: family, fontPackage: 'phosphor_flutter');

IconData _lucideData(int cp, String family) =>
    IconData(cp, fontFamily: family, fontPackage: 'lucide_icons_flutter');

/// Every Phosphor or Lucide glyph in one weight, for the picker.
List<Glyph> modernCatalog(String prefix) {
  final phosphor = phosphorStyles[prefix];
  final table = phosphor != null ? _phosphor : _lucide;
  final family = phosphor ?? lucideStyles[prefix]!;
  return [
    for (final e in table.entries)
      Glyph(
        '$prefix:${e.key}',
        e.key,
        phosphor != null
            ? _phosphorData(e.value, family)
            : _lucideData(e.value, family),
      ),
  ];
}

Glyph? glyph(String key) {
  final known = _glyphs[key];
  if (known != null) return known;
  final i = key.indexOf(':');
  if (i < 0) return null;
  final prefix = key.substring(0, i), name = key.substring(i + 1);
  final phosphor = phosphorStyles[prefix];
  if (phosphor != null) {
    final cp = _phosphor[name];
    return cp == null ? null : Glyph(key, name, _phosphorData(cp, phosphor));
  }
  final lucide = lucideStyles[prefix];
  if (lucide != null) {
    final cp = _lucide[name];
    return cp == null ? null : Glyph(key, name, _lucideData(cp, lucide));
  }
  return null;
}

/// Phosphor and Lucide names for each app icon.
const _modern = <String, (String, String)>{
  'play': ('play', 'play'),
  'pause': ('pause', 'pause'),
  'next': ('skipForward', 'skipForward'),
  'previous': ('skipBack', 'skipBack'),
  'heart': ('heart', 'heart'),
  'heart_fill': ('heart', 'heart'),
  'shuffle': ('shuffle', 'shuffle'),
  'repeat': ('repeat', 'repeat'),
  'lyrics': ('quotes', 'messageSquareQuote'),
  'lyrics_fill': ('quotes', 'messageSquareQuote'),
  'shp': ('images', 'images'),
  'silk': ('sparkle', 'sparkles'),
  'sleep': ('moon', 'moon'),
  'sleep_on': ('moonStars', 'moonStar'),
  'output': ('speakerHifi', 'speaker'),
  'more': ('dotsThree', 'ellipsis'),
  'queue': ('queue', 'listMusic'),
  'collapse': ('caretDown', 'chevronDown'),
  'drag': ('list', 'gripHorizontal'),
  'mute': ('speakerSlash', 'volumeX'),
  'quiet': ('speakerLow', 'volume1'),
  'loud': ('speakerHigh', 'volume2'),
  'dim_less': ('sunDim', 'sunDim'),
  'dim_more': ('sun', 'sun'),
  'layers': ('stack', 'layers'),
  'equalizer': ('slidersHorizontal', 'slidersHorizontal'),
  'home': ('house', 'house'),
  'home_fill': ('house', 'house'),
  'search': ('magnifyingGlass', 'search'),
  'recognize': ('waveform', 'audioLines'),
  'library': ('vinylRecord', 'libraryBig'),
  'library_fill': ('vinylRecord', 'libraryBig'),
  'back': ('caretLeft', 'chevronLeft'),
  'forward': ('caretRight', 'chevronRight'),
  'close': ('x', 'x'),
  'close_circle': ('xCircle', 'circleX'),
  'settings': ('gearSix', 'settings'),
  'link': ('arrowUpRight', 'arrowUpRight'),
  'add': ('plus', 'plus'),
  'add_circle': ('plusCircle', 'circlePlus'),
  'added': ('checkCircle', 'circleCheck'),
  'playlist': ('playlist', 'listMusic'),
  'note': ('musicNote', 'music'),
  'play_next': ('arrowBendDownRight', 'listStart'),
  'append': ('listPlus', 'listEnd'),
  'artist': ('microphoneStage', 'micVocal'),
  'wave': ('radio', 'radio'),
  'waveform': ('waveform', 'audioWaveform'),
  'globe': ('globe', 'globe'),
  'share': ('shareNetwork', 'share2'),
  'lock': ('lock', 'lock'),
  'clear': ('x', 'x'),
  'download': ('downloadSimple', 'download'),
  'downloads': ('cloudArrowDown', 'circleArrowDown'),
  'retry': ('arrowClockwise', 'rotateCw'),
  'refresh': ('arrowsClockwise', 'refreshCw'),
  'delete': ('trash', 'trash2'),
  'check': ('check', 'check'),
  'checkmark': ('check', 'check'),
  'wifi': ('wifiHigh', 'wifi'),
  'cellular': ('cellSignalFull', 'signal'),
  'phone': ('deviceMobile', 'smartphone'),
  'sd': ('simCard', 'memoryStick'),
  'photo': ('image', 'image'),
  'info': ('info', 'info'),
  'palette': ('palette', 'palette'),
};

/// States that read as "on" or as the main action: drawn solid in the line
/// sets too, so a liked heart still differs from an empty one.
const _solid = {
  'play',
  'pause',
  'next',
  'previous',
  'heart_fill',
  'home_fill',
  'library_fill',
  'lyrics_fill',
  'sleep_on',
};

const _morphing = {'play', 'pause', 'next', 'previous', 'heart', 'heart_fill'};

IconData? _modernGlyph(String id, IconSet set) {
  final names = _modern[id];
  if (names == null) return null;
  final solid = _solid.contains(id);
  final prefix = switch (set) {
    IconSet.phosphorThin => solid ? 'pf' : 'pt',
    IconSet.phosphorLight => solid ? 'pf' : 'pl',
    IconSet.phosphor => solid ? 'pf' : 'p',
    IconSet.phosphorBold => solid ? 'pf' : 'pb',
    IconSet.phosphorFill => 'pf',
    // Lucide has no filled shapes: the solid ones come from Phosphor.
    IconSet.lucideLight => solid ? 'pf' : 'll',
    IconSet.lucide => solid ? 'pf' : 'l',
    IconSet.lucideBold => solid ? 'pf' : 'lb',
    _ => null,
  };
  if (prefix == null) return null;
  final name = phosphorStyles.containsKey(prefix) ? names.$1 : names.$2;
  return glyph('$prefix:$name')?.data;
}

/// The same Material icon in the style of [set], if the font has it.
IconData? _styled(String base, IconSet set) {
  final suffix = switch (set) {
    IconSet.outlined => '_outlined',
    IconSet.rounded => '_rounded',
    IconSet.sharp => '_sharp',
    _ => '',
  };
  return (_glyphs['m:$base$suffix'] ?? _glyphs['m:$base'])?.data;
}

/// How [id] looks in [set], for previews of sets not chosen yet.
IconData? glyphIn(String id, IconSet set) {
  final original = _byId[id]?.glyph;
  if (set == IconSet.original) return original;
  return _modernGlyph(id, set) ?? _styled(_byId[id]!.material, set) ?? original;
}

/// The glyph an icon of the app shows now, ignoring per-icon pictures.
IconData? skinGlyph(IconData? original, {String? id}) {
  id ??= idOf(original);
  final skin = Skin.i;
  if (id == null) return original;
  final look = skin.look(id);
  if (look.glyph != null) return glyph(look.glyph!)?.data ?? original;
  final set = skin.iconSet;
  if (set == IconSet.original) return original;
  return _modernGlyph(id, set) ?? _styled(_byId[id]!.material, set) ?? original;
}

/// Whether the painted, animated version of [id] should give way to a glyph.
bool replaced(String id) {
  final skin = Skin.i;
  // Play, skip and the heart morph as they change, so they stay drawn over
  // any set while animations are on; the rest follow the set.
  return skin.look(id).replaces ||
      !skin.animatedIcons ||
      (skin.iconSet != IconSet.original && !_morphing.contains(id));
}

/// Colour for an icon: the skin's icon colour or the per-icon one, keeping
/// the opacity the screen asked for, so dimmed icons stay dimmed.
Color iconPaint(String? id, Color asked) {
  final skin = Skin.i;
  final own = id == null ? null : skin.look(id).color;
  final base = own ?? skin.iconColor;
  if (base == null) return asked;
  // Icons drawn in the background colour sit on a solid fill: keep it.
  if (asked.toARGB32() == skin.background.toARGB32() && own == null) {
    return asked;
  }
  return base.withValues(alpha: asked.a * base.a);
}

double iconScale(String? id) =>
    Skin.i.iconScale * (id == null ? 1 : Skin.i.look(id).scale);

/// Drop-in for [Icon] that follows the skin.
class MIcon extends StatelessWidget {
  const MIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
    this.id,
    this.keepColor = false,
  });

  final IconData? icon;

  /// On a filled button: only a per-icon colour may change it.
  final bool keepColor;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  /// Names the app icon when the glyph alone is ambiguous.
  final String? id;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final key = id ?? idOf(icon);
    final base = size ?? theme.size ?? 24;
    final asked = this.color ?? theme.color ?? const Color(0xFFFFFFFF);
    final own = key == null ? null : Skin.i.look(key).color;
    final color = keepColor ? (own ?? asked) : iconPaint(key, asked);
    return SkinGlyph(
      id: key,
      original: icon,
      size: base,
      color: color,
      semanticLabel: semanticLabel,
    );
  }
}

/// Draws an app icon at [size] (before scaling) in a ready [color].
class SkinGlyph extends StatelessWidget {
  const SkinGlyph({
    super.key,
    required this.id,
    required this.original,
    required this.size,
    required this.color,
    this.semanticLabel,
    this.fallback,
  });
  final String? id;
  final IconData? original;
  final double size;
  final Color color;
  final String? semanticLabel;

  /// Painted when there is neither a picture nor a glyph.
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final look = id == null ? const IconLook() : Skin.i.look(id!);
    final s = size * iconScale(id);
    Widget child;
    if (look.hidden) {
      child = SizedBox.square(dimension: s);
    } else if (look.image != null && Skin.i.imageFile(look.image!) != null) {
      child = Image.file(
        Skin.i.imageFile(look.image!)!,
        width: s,
        height: s,
        fit: BoxFit.contain,
        color: look.tint ? color : null,
        colorBlendMode: BlendMode.srcIn,
        opacity: look.tint ? null : AlwaysStoppedAnimation(color.a),
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => Icon(original, size: s, color: color),
      );
    } else {
      final g = skinGlyph(original, id: id);
      child = g == null && fallback != null
          ? SizedBox.square(dimension: s, child: fallback)
          : Icon(g, size: s, color: color, semanticLabel: semanticLabel);
    }
    if (look.turn != 0 || look.mirror) {
      child = Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..rotateZ(look.turn * math.pi / 2)
          ..scaleByDouble(look.mirror ? -1 : 1, 1, 1, 1),
        child: child,
      );
    }
    return child;
  }
}
