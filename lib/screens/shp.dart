part of 'now_playing.dart';

Route<void> shpRoute() => PageRouteBuilder<void>(
  transitionDuration: const Duration(milliseconds: 240),
  reverseTransitionDuration: const Duration(milliseconds: 190),
  pageBuilder: (_, _, _) => const ShpScreen(),
  transitionsBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
);

class ShpScreen extends StatefulWidget {
  const ShpScreen({super.key, this.lookup = LyricsSource.find});
  final Future<Lyrics?> Function(Track) lookup;
  @override
  State<ShpScreen> createState() => _ShpState();
}

class _ShpState extends State<ShpScreen> with WidgetsBindingObserver {
  final deck = List.generate(52, (i) => i)
    ..remove(45)
    ..shuffle();
  int index = 0;
  Timer? slides, hide;
  bool controls = false, captions = true, active = true;
  int? track;
  int generation = 0;
  Lyrics? lyrics;

  ImageProvider photo(int i) => ResizeImage.resizeIfNeeded(
    1080,
    null,
    AssetImage('assets/shp/${deck[i].toString().padLeft(2, '0')}.webp'),
  );

  void warm() {
    if (mounted) {
      unawaited(precacheImage(photo((index + 1) % deck.length), context));
    }
  }

  final elapsed = timing.clock.stopwatch();
  bool canAdvance = false;

  void syncSlides() {
    if (!active || !canAdvance) {
      slides?.cancel();
      elapsed.stop();
      return;
    }
    if (slides?.isActive == true) return;
    warm();
    elapsed.start();
    slides = Timer(const Duration(seconds: 1) - elapsed.elapsed, () {
      slides = null;
      elapsed
        ..stop()
        ..reset();
      setState(() => index = (index + 1) % deck.length);
      syncSlides();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    syncSlides();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final t = PlayerScope.of(context).current;
    if (t.id != track) {
      track = t.id;
      lyrics = null;
      fetch(t, ++generation);
    }
    final player = PlayerScope.of(context);
    canAdvance =
        TickerMode.valuesOf(context).enabled &&
        player.playing &&
        !player.waiting &&
        !player.failed;
    syncSlides();
  }

  Future<void> fetch(Track t, int token) async {
    try {
      final result = await widget.lookup(t);
      if (mounted &&
          generation == token &&
          result != null &&
          result.hasTimedText) {
        setState(() => lyrics = result);
      }
    } catch (_) {
      // Images and playback remain available without a lyrics connection.
    }
  }

  void resetHide() {
    hide?.cancel();
    if (controls) {
      hide = Timer(
        const Duration(seconds: 5),
        () => setState(() => controls = false),
      );
    }
  }

  @override
  void dispose() {
    slides?.cancel();
    hide?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = PlayerScope.of(context);
    final t = p.current;
    final image = photo(index);
    final words = lyrics;
    final height = MediaQuery.sizeOf(context).height;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final panelHeight = min(height, 244.0 + bottom);
    return Material(
      color: ink,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => controls = !controls);
              resetHide();
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: ClipRect(
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: 24,
                        sigmaY: 24,
                        tileMode: TileMode.clamp,
                      ),
                      child: Image(
                        image: image,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        color: const Color(0x99000000),
                        colorBlendMode: BlendMode.darken,
                      ),
                    ),
                  ),
                ),
                Image(image: image, fit: BoxFit.contain, gaplessPlayback: true),
                if (words != null && captions)
                  Center(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        const squeeze = .63;
                        final width = box.maxWidth * .92 / squeeze;
                        final size = (box.maxWidth * .083).clamp(24.0, 35.0);
                        return OverflowBox(
                          minWidth: width,
                          maxWidth: width,
                          minHeight: 0,
                          maxHeight: box.maxHeight,
                          child: Transform.scale(
                            scaleX: squeeze,
                            scaleY: 1,
                            child: Tick(
                              builder: (_, player) {
                                final line = words.atPosition(player.position);
                                if (line.isEmpty)
                                  return const SizedBox.shrink();
                                return Text(
                                  line,
                                  textAlign: TextAlign.center,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'OldStandard',
                                    fontSize: size,
                                    fontWeight: FontWeight.w400,
                                    height: 1.2,
                                    letterSpacing: -.55,
                                    color: const Color(0xFFF4F5FF),
                                    shadows: const [
                                      Shadow(
                                        color: Color(0xFF09132F),
                                        blurRadius: 2,
                                      ),
                                      Shadow(
                                        color: Color(0xFF10204E),
                                        blurRadius: 4,
                                      ),
                                      Shadow(
                                        color: Color(0xDB1E3884),
                                        blurRadius: 9,
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: IgnorePointer(
              ignoring: !controls,
              child: AnimatedOpacity(
                opacity: controls ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: Listener(
                  onPointerDown: (_) => hide?.cancel(),
                  onPointerUp: (_) => resetHide(),
                  onPointerCancel: (_) => resetHide(),
                  child: Container(
                    height: panelHeight,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Color(0xAD000000),
                          Color(0xED000000),
                        ],
                        stops: [0, .34, 1],
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(22, 12, 22, bottom + 10),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 540),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 22),
                              Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(20, weight: 700, spacing: -.5),
                              ),
                              Text(
                                t.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(14, color: const Color(0xCCFFFFFF)),
                              ),
                              Tick(
                                builder: (_, player) => Column(
                                  children: [
                                    _Scrubber(
                                      progress: player.progress,
                                      onSeek: player.canSeek
                                          ? player.seek
                                          : null,
                                      busy: player.waiting,
                                    ),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          clock(player.position),
                                          style: type(12, tabular: true),
                                        ),
                                        Text(
                                          player.canSeek
                                              ? clock(player.duration)
                                              : '–:––',
                                          style: type(12, tabular: true),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  IconButton(
                                    tooltip: words == null
                                        ? 'Нет синхронного текста'
                                        : captions
                                        ? 'Скрыть текст'
                                        : 'Показать текст',
                                    onPressed: words == null
                                        ? null
                                        : () => setState(
                                            () => captions = !captions,
                                          ),
                                    color: captions ? white : dim,
                                    disabledColor: const Color(0x50FFFFFF),
                                    icon: Icon(
                                      captions && words != null
                                          ? CupertinoIcons.quote_bubble_fill
                                          : CupertinoIcons.quote_bubble,
                                    ),
                                  ),
                                  Tooltip(
                                    message: 'Предыдущий',
                                    child: SkipButton(
                                      previous: true,
                                      size: 25,
                                      hit: 44,
                                      onTap: p.previous,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: p.playing ? 'Пауза' : 'Слушать',
                                    onPressed: p.toggle,
                                    color: ink,
                                    style: IconButton.styleFrom(
                                      backgroundColor: white,
                                      fixedSize: const Size.square(54),
                                    ),
                                    icon: PlayPauseIcon(
                                      playing: p.playing,
                                      waiting: p.waiting,
                                      color: ink,
                                      size: 22,
                                    ),
                                  ),
                                  Tooltip(
                                    message: 'Следующий',
                                    child: SkipButton(
                                      size: 25,
                                      hit: 44,
                                      onTap: () => p.skip(1),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Выйти из ЩП',
                                    onPressed: () => Navigator.pop(context),
                                    color: white,
                                    icon: const Icon(
                                      CupertinoIcons.xmark_circle,
                                      size: 26,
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
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
