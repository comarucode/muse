/// How the full-screen player and the mini player are laid out and drawn.
/// Kept apart from the palette: a theme preset changes colours, not this.
library;

enum PlayerBg {
  plain('Фон темы'),
  cover('Размытая обложка'),
  glow('Свечение акцента'),
  planet('Планета'),
  stripes('Волны');

  const PlayerBg(this.label);
  final String label;
}

enum ArtShape {
  rounded('Скруглённая'),
  square('Квадрат'),
  circle('Круг'),
  vinyl('Пластинка');

  const ArtShape(this.label);
  final String label;
}

enum RingStyle {
  dots('Точки'),
  line('Линия'),
  bars('Столбики'),
  orbit('Орбита'),
  none('Нет');

  const RingStyle(this.label);
  final String label;
}

enum ScrubStyle {
  line('Линия'),
  thick('Толстая'),
  wave('Волна'),
  dots('Точки'),
  pill('Капсула');

  const ScrubStyle(this.label);
  final String label;
}

enum TimeMode {
  remaining('Осталось'),
  total('Длительность'),
  hidden('Скрыть');

  const TimeMode(this.label);
  final String label;
}

enum PlayStyle {
  solid('Заливка'),
  outline('Контур'),
  glass('Стекло'),
  bare('Без фона');

  const PlayStyle(this.label);
  final String label;
}

enum TitleAlign {
  left('Слева'),
  center('По центру');

  const TitleAlign(this.label);
  final String label;
}

enum MiniStyle {
  card('Карточка'),
  flat('Плоский'),
  pill('Капсула');

  const MiniStyle(this.label);
  final String label;
}

/// Buttons of the second row, in their default order.
const stripButtons = ['lyrics', 'shp', 'silk', 'sleep', 'output', 'more'];

class PlayerLook {
  // Background.
  PlayerBg background = PlayerBg.plain;
  double bgBlur = 40, bgDim = .55;

  // Artwork.
  double artSize = .8;
  ArtShape artShape = ArtShape.rounded;
  double artRadius = 22;
  bool artTilt = true, artBreath = true, artSpin = true;
  double artGlow = 0;

  // Ring around the artwork.
  RingStyle ring = RingStyle.dots;
  bool ringAccent = false;
  double ringSize = 1;

  // Gestures.
  bool doubleTapLike = true, swipeSkip = true, swipeDown = true;
  bool haptics = true;

  // Header.
  bool header = true;
  String headerText = '';
  bool queueButton = true;

  // Title.
  double titleSize = 28, artistSize = 16;
  int titleWeight = 700;
  TitleAlign align = TitleAlign.left;
  bool marquee = true;
  bool showLike = true, showDownload = true;

  // Progress.
  ScrubStyle scrub = ScrubStyle.line;
  double scrubWidth = 2;
  bool knob = false;
  TimeMode time = TimeMode.remaining;

  // Controls.
  double playSize = 62, skipSize = 28, modeSize = 1;
  PlayStyle playStyle = PlayStyle.solid;
  bool skipButtons = true, modeAccent = false;
  List<String> strip = [...stripButtons];
  double density = 1;

  // Mini player.
  MiniStyle mini = MiniStyle.card;
  bool miniCover = true,
      miniRound = false,
      miniNext = true,
      miniPrevious = false;
  bool miniArtist = true;

  Map<String, Object?> toJson() => {
    'bg': background.name,
    'bgBlur': bgBlur,
    'bgDim': bgDim,
    'artSize': artSize,
    'artShape': artShape.name,
    'artRadius': artRadius,
    'artTilt': artTilt,
    'artBreath': artBreath,
    'artSpin': artSpin,
    'artGlow': artGlow,
    'ring': ring.name,
    'ringAccent': ringAccent,
    'ringSize': ringSize,
    'doubleTap': doubleTapLike,
    'swipeSkip': swipeSkip,
    'swipeDown': swipeDown,
    'haptics': haptics,
    'header': header,
    'headerText': headerText,
    'queue': queueButton,
    'titleSize': titleSize,
    'artistSize': artistSize,
    'titleWeight': titleWeight,
    'align': align.name,
    'marquee': marquee,
    'like': showLike,
    'download': showDownload,
    'scrub': scrub.name,
    'scrubWidth': scrubWidth,
    'knob': knob,
    'time': time.name,
    'playSize': playSize,
    'skipSize': skipSize,
    'modeSize': modeSize,
    'playStyle': playStyle.name,
    'skip': skipButtons,
    'modeAccent': modeAccent,
    'strip': strip,
    'density': density,
    'mini': mini.name,
    'miniCover': miniCover,
    'miniRound': miniRound,
    'miniNext': miniNext,
    'miniPrevious': miniPrevious,
    'miniArtist': miniArtist,
  };

  static PlayerLook fromJson(Object? raw) {
    final p = PlayerLook();
    if (raw is! Map) return p;
    double n(String k, double fallback, double lo, double hi) {
      final v = raw[k];
      return v is num ? v.toDouble().clamp(lo, hi) : fallback;
    }

    bool b(String k, bool fallback) {
      final v = raw[k];
      return v is bool ? v : fallback;
    }

    T e<T extends Enum>(List<T> values, String k, T fallback) =>
        values.asNameMap()[raw[k]] ?? fallback;

    p.background = e(PlayerBg.values, 'bg', p.background);
    p.bgBlur = n('bgBlur', p.bgBlur, 0, 100);
    p.bgDim = n('bgDim', p.bgDim, 0, .95);
    p.artSize = n('artSize', p.artSize, .5, 1);
    p.artShape = e(ArtShape.values, 'artShape', p.artShape);
    p.artRadius = n('artRadius', p.artRadius, 0, 80);
    p.artTilt = b('artTilt', p.artTilt);
    p.artBreath = b('artBreath', p.artBreath);
    p.artSpin = b('artSpin', p.artSpin);
    p.artGlow = n('artGlow', p.artGlow, 0, 1);
    p.ring = e(RingStyle.values, 'ring', p.ring);
    p.ringAccent = b('ringAccent', p.ringAccent);
    p.ringSize = n('ringSize', p.ringSize, .5, 2.5);
    p.doubleTapLike = b('doubleTap', p.doubleTapLike);
    p.swipeSkip = b('swipeSkip', p.swipeSkip);
    p.swipeDown = b('swipeDown', p.swipeDown);
    p.haptics = b('haptics', p.haptics);
    p.header = b('header', p.header);
    final text = raw['headerText'];
    p.headerText = text is String
        ? text.substring(0, text.length.clamp(0, 40))
        : '';
    p.queueButton = b('queue', p.queueButton);
    p.titleSize = n('titleSize', p.titleSize, 16, 44);
    p.artistSize = n('artistSize', p.artistSize, 11, 26);
    p.titleWeight = n('titleWeight', 700, 100, 900).round();
    p.align = e(TitleAlign.values, 'align', p.align);
    p.marquee = b('marquee', p.marquee);
    p.showLike = b('like', p.showLike);
    p.showDownload = b('download', p.showDownload);
    p.scrub = e(ScrubStyle.values, 'scrub', p.scrub);
    p.scrubWidth = n('scrubWidth', p.scrubWidth, 1, 8);
    p.knob = b('knob', p.knob);
    p.time = e(TimeMode.values, 'time', p.time);
    p.playSize = n('playSize', p.playSize, 44, 96);
    p.skipSize = n('skipSize', p.skipSize, 18, 44);
    p.modeSize = n('modeSize', p.modeSize, .7, 1.5);
    p.playStyle = e(PlayStyle.values, 'playStyle', p.playStyle);
    p.skipButtons = b('skip', p.skipButtons);
    p.modeAccent = b('modeAccent', p.modeAccent);
    final strip = raw['strip'];
    if (strip is List) {
      final known = [
        for (final s in strip)
          if (s is String && stripButtons.contains(s)) s,
      ];
      // Buttons added in later versions join at the end, but «Ещё» stays
      // last where the listener had it last.
      final merged = {...known, ...stripButtons}.toList();
      if (known.isNotEmpty && known.last == 'more') {
        merged
          ..remove('more')
          ..add('more');
      }
      p.strip = merged;
    }
    p.density = n('density', p.density, .6, 1.6);
    p.mini = e(MiniStyle.values, 'mini', p.mini);
    p.miniCover = b('miniCover', p.miniCover);
    p.miniRound = b('miniRound', p.miniRound);
    p.miniNext = b('miniNext', p.miniNext);
    p.miniPrevious = b('miniPrevious', p.miniPrevious);
    p.miniArtist = b('miniArtist', p.miniArtist);
    return p;
  }

  PlayerLook copy() => fromJson(toJson());

  /// Ready-made layouts, applied over the current one.
  static const presets = <String, Map<String, Object?>>{
    'Muse': {},
    'Пластинка': {
      'artShape': 'vinyl',
      'artSize': .86,
      'ring': 'orbit',
      'align': 'center',
      'scrub': 'wave',
      'playStyle': 'outline',
    },
    'Минимал': {
      'header': false,
      'ring': 'none',
      'artTilt': false,
      'artSize': .74,
      'align': 'center',
      'titleSize': 22,
      'titleWeight': 600,
      'scrub': 'line',
      'scrubWidth': 1.0,
      'time': 'hidden',
      'playStyle': 'bare',
      'playSize': 56,
      'skip': true,
      'strip': ['lyrics', 'more', 'shp', 'silk', 'sleep', 'output'],
      'density': .8,
    },
    'Атмосфера': {
      'bg': 'cover',
      'bgBlur': 60.0,
      'bgDim': .5,
      'ring': 'none',
      'artGlow': .7,
      'artSize': .84,
      'scrub': 'pill',
      'scrubWidth': 6.0,
      'playStyle': 'glass',
      'playSize': 70,
    },
    'Космос': {
      'bg': 'planet',
      'bgDim': .35,
      'ring': 'none',
      'artShape': 'circle',
      'artSize': .62,
      'align': 'center',
      'scrub': 'dots',
      'playStyle': 'outline',
    },
    'Крупно': {
      'artSize': 1.0,
      'artRadius': 30.0,
      'ring': 'none',
      'titleSize': 36,
      'titleWeight': 800,
      'artistSize': 19,
      'scrub': 'thick',
      'scrubWidth': 5.0,
      'knob': true,
      'playSize': 80,
      'skipSize': 36,
      'density': 1.2,
    },
    'Неон': {
      'bg': 'glow',
      'bgDim': .3,
      'ring': 'bars',
      'ringAccent': true,
      'modeAccent': true,
      'artGlow': 1.0,
      'scrub': 'wave',
      'scrubWidth': 3.0,
      'playStyle': 'outline',
    },
  };

  static PlayerLook preset(String name) => fromJson(presets[name]);
}
