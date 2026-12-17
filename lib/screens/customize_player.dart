part of 'customize.dart';

/// Everything about the full-screen player and the mini player.
class _PlayerPage extends StatelessWidget {
  const _PlayerPage();

  static const _names = {
    'shuffle': 'Перемешать',
    'repeat': 'Повтор',
    'lyrics': 'Текст песни',
    'shp': 'Режим ЩП',
    'silk': 'Сияние',
    'sleep': 'Таймер сна',
    'output': 'Где играет',
    'more': 'Ещё',
  };

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    final p = s.player;
    void set(void Function(PlayerLook p) edit) =>
        s.change((s) => edit(s.player));
    String pc(double v) => '${(v * 100).round()}%';
    String pt(double v) => '${v.round()} pt';

    return _Page(
      title: 'Плеер',
      top: const _PlayerPreview(),
      children: [
        const _Label('Готовые раскладки'),
        _Card(
          children: [
            _Chips<String>(
              values: PlayerLook.presets.keys.toList(),
              selected: '',
              label: (k) => k,
              onSelected: (k) =>
                  s.change((s) => s.player = PlayerLook.preset(k)),
            ),
          ],
        ),
        const _Label('Фон'),
        _Card(
          children: [
            _Chips<PlayerBg>(
              values: PlayerBg.values,
              selected: p.background,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.background = v),
            ),
            if (p.background == PlayerBg.cover)
              _Slide(
                label: 'Размытие',
                value: p.bgBlur,
                min: 0,
                max: 100,
                divisions: 20,
                reset: 40,
                show: (v) => v.round().toString(),
                onChanged: (v) => set((p) => p.bgBlur = v),
              ),
            if (p.background != PlayerBg.plain)
              _Slide(
                label: 'Затемнение',
                value: p.bgDim,
                min: 0,
                max: .95,
                divisions: 19,
                reset: .55,
                show: pc,
                onChanged: (v) => set((p) => p.bgDim = v),
              ),
          ],
        ),
        const _Label('Обложка'),
        _Card(
          children: [
            _Chips<ArtShape>(
              values: ArtShape.values,
              selected: p.artShape,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.artShape = v),
            ),
            _Slide(
              label: 'Размер',
              value: p.artSize,
              min: .5,
              max: 1,
              divisions: 10,
              reset: .8,
              show: pc,
              onChanged: (v) => set((p) => p.artSize = v),
            ),
            if (p.artShape == ArtShape.rounded)
              _Slide(
                label: 'Скругление',
                value: p.artRadius,
                min: 0,
                max: 80,
                divisions: 40,
                reset: 22,
                show: pt,
                onChanged: (v) => set((p) => p.artRadius = v),
              ),
            _Slide(
              label: 'Свечение акцентом',
              value: p.artGlow,
              min: 0,
              max: 1,
              divisions: 10,
              reset: 0,
              show: (v) => v == 0 ? 'нет' : pc(v),
              onChanged: (v) => set((p) => p.artGlow = v),
            ),
            _Toggle(
              'Наклон и покачивание',
              p.artTilt,
              (v) => set((p) => p.artTilt = v),
              hint: 'Обложка наклоняется за пальцем и плывёт под музыку',
            ),
            _Toggle(
              'Сжимается на паузе',
              p.artBreath,
              (v) => set((p) => p.artBreath = v),
            ),
            if (p.artShape == ArtShape.circle || p.artShape == ArtShape.vinyl)
              _Toggle(
                'Вращается, пока играет',
                p.artSpin,
                (v) => set((p) => p.artSpin = v),
              ),
          ],
        ),
        const _Label('Кольцо вокруг обложки'),
        _Card(
          children: [
            _Chips<RingStyle>(
              values: RingStyle.values,
              selected: p.ring,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.ring = v),
            ),
            if (p.ring != RingStyle.none) ...[
              _Slide(
                label: 'Толщина',
                value: p.ringSize,
                min: .5,
                max: 2.5,
                divisions: 20,
                reset: 1,
                show: (v) => '×${_times(v)}',
                onChanged: (v) => set((p) => p.ringSize = v),
              ),
              _Toggle(
                'Цвет акцента',
                p.ringAccent,
                (v) => set((p) => p.ringAccent = v),
              ),
            ],
          ],
        ),
        const _Label('Шапка'),
        _Card(
          children: [
            _Toggle(
              'Надпись сверху',
              p.header,
              (v) => set((p) => p.header = v),
            ),
            if (p.header) const _HeaderField(),
            _Toggle(
              'Кнопка очереди',
              p.queueButton,
              (v) => set((p) => p.queueButton = v),
            ),
          ],
        ),
        const _Label('Название и артист'),
        _Card(
          children: [
            _Chips<TitleAlign>(
              values: TitleAlign.values,
              selected: p.align,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.align = v),
            ),
            _Slide(
              label: 'Размер названия',
              value: p.titleSize,
              min: 16,
              max: 44,
              divisions: 28,
              reset: 28,
              show: pt,
              onChanged: (v) => set((p) => p.titleSize = v),
            ),
            _Slide(
              label: 'Жирность названия',
              value: p.titleWeight.toDouble(),
              min: 100,
              max: 900,
              divisions: 8,
              reset: 700,
              show: (v) => v.round().toString(),
              onChanged: (v) => set((p) => p.titleWeight = v.round()),
            ),
            _Slide(
              label: 'Размер артиста',
              value: p.artistSize,
              min: 11,
              max: 26,
              divisions: 15,
              reset: 16,
              show: pt,
              onChanged: (v) => set((p) => p.artistSize = v),
            ),
            _Toggle(
              'Бегущая строка',
              p.marquee,
              (v) => set((p) => p.marquee = v),
              hint: 'Выключено: длинное название переносится на вторую строку',
            ),
            _Toggle('Сердце', p.showLike, (v) => set((p) => p.showLike = v)),
            _Toggle(
              'Кнопка загрузки',
              p.showDownload,
              (v) => set((p) => p.showDownload = v),
            ),
          ],
        ),
        const _Label('Полоса прогресса'),
        _Card(
          children: [
            _Chips<ScrubStyle>(
              values: ScrubStyle.values,
              selected: p.scrub,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.scrub = v),
            ),
            _Slide(
              label: 'Толщина',
              value: p.scrubWidth,
              min: 1,
              max: 8,
              divisions: 14,
              reset: 2,
              show: pt,
              onChanged: (v) => set((p) => p.scrubWidth = v),
            ),
            _Toggle(
              'Ползунок виден всегда',
              p.knob,
              (v) => set((p) => p.knob = v),
            ),
            const _Sub('Время справа'),
            _Chips<TimeMode>(
              values: TimeMode.values,
              selected: p.time,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.time = v),
            ),
          ],
        ),
        const _Label('Главная кнопка'),
        _Card(
          children: [
            _Chips<PlayStyle>(
              values: PlayStyle.values,
              selected: p.playStyle,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.playStyle = v),
            ),
            _Slide(
              label: 'Размер',
              value: p.playSize,
              min: 44,
              max: 96,
              divisions: 26,
              reset: 62,
              show: pt,
              onChanged: (v) => set((p) => p.playSize = v),
            ),
          ],
        ),
        const _Label('Остальные кнопки'),
        _Card(
          children: [
            _Toggle(
              'Перемотка назад и вперёд',
              p.skipButtons,
              (v) => set((p) => p.skipButtons = v),
              hint: 'Без них листай свайпом по обложке',
            ),
            if (p.skipButtons)
              _Slide(
                label: 'Размер перемотки',
                value: p.skipSize,
                min: 18,
                max: 44,
                divisions: 13,
                reset: 28,
                show: pt,
                onChanged: (v) => set((p) => p.skipSize = v),
              ),
            _Slide(
              label: 'Размер режимов',
              value: p.modeSize,
              min: .7,
              max: 1.5,
              divisions: 16,
              reset: 1,
              show: pc,
              onChanged: (v) => set((p) => p.modeSize = v),
            ),
            _Toggle(
              'Включённые режимы акцентом',
              p.modeAccent,
              (v) => set((p) => p.modeAccent = v),
              hint: 'Перемешивание, повтор и текст загораются цветом темы',
            ),
            for (final id in ['shuffle', 'repeat'])
              _Toggle(
                _names[id]!,
                !s.hiddenButtons.contains(id),
                (v) => s.change(
                  (s) =>
                      v ? s.hiddenButtons.remove(id) : s.hiddenButtons.add(id),
                ),
              ),
          ],
        ),
        const _Label('Нижний ряд: порядок и видимость'),
        const _StripEditor(names: _names),
        const _Label('Расстояния'),
        _Card(
          children: [
            _Slide(
              label: 'Воздух между блоками',
              value: p.density,
              min: .6,
              max: 1.6,
              divisions: 10,
              reset: 1,
              show: pc,
              onChanged: (v) => set((p) => p.density = v),
            ),
          ],
        ),
        const _Label('Жесты'),
        _Card(
          children: [
            _Toggle(
              'Двойной тап по обложке — лайк',
              p.doubleTapLike,
              (v) => set((p) => p.doubleTapLike = v),
            ),
            _Toggle(
              'Свайп по обложке листает',
              p.swipeSkip,
              (v) => set((p) => p.swipeSkip = v),
            ),
            _Toggle(
              'Свайп вниз сворачивает',
              p.swipeDown,
              (v) => set((p) => p.swipeDown = v),
            ),
            _Toggle(
              'Вибрация',
              p.haptics,
              (v) => set((p) => p.haptics = v),
              hint: 'Отклик на нажатия во всём приложении',
            ),
          ],
        ),
        const _Label('Мини-плеер'),
        _Card(
          children: [
            _Chips<MiniStyle>(
              values: MiniStyle.values,
              selected: p.mini,
              label: (v) => v.label,
              onSelected: (v) => set((p) => p.mini = v),
            ),
            _Toggle('Обложка', p.miniCover, (v) => set((p) => p.miniCover = v)),
            if (p.miniCover)
              _Toggle(
                'Круглая обложка',
                p.miniRound,
                (v) => set((p) => p.miniRound = v),
              ),
            _Toggle(
              'Артист под названием',
              p.miniArtist,
              (v) => set((p) => p.miniArtist = v),
            ),
            _Toggle(
              'Кнопка «назад»',
              p.miniPrevious,
              (v) => set((p) => p.miniPrevious = v),
            ),
            _Toggle(
              'Кнопка «вперёд»',
              p.miniNext,
              (v) => set((p) => p.miniNext = v),
            ),
            _Toggle(
              'Полоска прогресса',
              s.miniProgress,
              (v) => s.change((s) => s.miniProgress = v),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Center(
          child: TextButton(
            onPressed: () => s.change((s) => s.player = PlayerLook()),
            child: Text(
              'Вернуть плеер как был',
              style: type(15, weight: 600, color: accent),
            ),
          ),
        ),
      ],
    );
  }
}

/// A small caption inside a card.
class _Sub extends StatelessWidget {
  const _Sub(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(text, style: type(13, color: dim)),
    ),
  );
}

/// The player itself, shrunk and frozen, above the settings. A tap opens
/// the real one.
class _PlayerPreview extends StatelessWidget {
  const _PlayerPreview();

  static const _phone = Size(390, 844);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    child: SizedBox(
      height: 270,
      child: Row(
        children: [
          AspectRatio(
            aspectRatio: _phone.width / _phone.height,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: hairline),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: HeroMode(
                  enabled: false,
                  child: IgnorePointer(
                    child: FittedBox(
                      child: SizedBox.fromSize(
                        size: _phone,
                        child: MediaQuery(
                          data: MediaQuery.of(context).copyWith(
                            size: _phone,
                            padding: const EdgeInsets.only(top: 24),
                            viewPadding: const EdgeInsets.only(top: 24),
                          ),
                          child: const NowPlaying(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Так выглядит плеер', style: type(17, weight: 650)),
                const SizedBox(height: 6),
                Text(
                  'Меняется вместе с настройками ниже.',
                  style: type(13, color: dim),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                  ),
                  onPressed: () => Navigator.push(context, nowPlayingRoute()),
                  child: Text(
                    'Открыть',
                    style: type(14, weight: 650, color: onAccent),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// The words above the cover, typed by the user.
class _HeaderField extends StatefulWidget {
  const _HeaderField();
  @override
  State<_HeaderField> createState() => _HeaderFieldState();
}

class _HeaderFieldState extends State<_HeaderField> {
  late final _text = TextEditingController(text: Skin.i.player.headerText);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: TextField(
      controller: _text,
      maxLength: 40,
      style: type(15),
      onChanged: (v) => Skin.i.change((s) => s.player.headerText = v.trim()),
      decoration: InputDecoration(
        hintText: 'Сейчас играет',
        hintStyle: type(15, color: faint),
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: tone(.08),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Skin.i.radius(12)),
          borderSide: BorderSide.none,
        ),
      ),
    ),
  );
}

/// The second row of the player: drag to reorder, switch to hide.
class _StripEditor extends StatelessWidget {
  const _StripEditor({required this.names});
  final Map<String, String> names;

  static const _icons = {
    'lyrics': CupertinoIcons.quote_bubble,
    'shp': CupertinoIcons.photo_on_rectangle,
    'silk': CupertinoIcons.sparkles,
    'sleep': CupertinoIcons.moon,
    'output': CupertinoIcons.speaker_2,
    'more': CupertinoIcons.ellipsis,
  };

  @override
  Widget build(BuildContext context) {
    final s = Skin.i;
    final order = s.player.strip;
    return Material(
      color: tone(.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Skin.i.radius(20)),
        side: BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        proxyDecorator: (child, _, _) =>
            Material(color: tone(.12), elevation: 0, child: child),
        onReorder: (from, to) => s.change((s) {
          final list = s.player.strip;
          if (to > from) to--;
          list.insert(to, list.removeAt(from));
        }),
        children: [
          for (final (i, id) in order.indexed)
            Row(
              key: ValueKey(id),
              children: [
                ReorderableDragStartListener(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                    child: MIcon(
                      CupertinoIcons.line_horizontal_3,
                      id: 'drag',
                      size: 20,
                      color: faint,
                    ),
                  ),
                ),
                MIcon(
                  id == 'silk' ? null : _icons[id],
                  id: id,
                  size: 20,
                  color: s.hiddenButtons.contains(id) ? faint : white,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    names[id]!,
                    style: type(
                      15,
                      weight: 550,
                      color: s.hiddenButtons.contains(id) ? faint : white,
                    ),
                  ),
                ),
                Switch(
                  value: !s.hiddenButtons.contains(id),
                  activeThumbColor: onAccent,
                  activeTrackColor: accent,
                  onChanged: (v) => s.change(
                    (s) => v
                        ? s.hiddenButtons.remove(id)
                        : s.hiddenButtons.add(id),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
        ],
      ),
    );
  }
}
