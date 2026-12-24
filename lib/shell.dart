import 'player_look.dart';
import 'player_morph.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'cover.dart';
import 'data.dart';
import 'glass.dart';
import 'motion.dart';
import 'player.dart';
import 'screens/shared_playlist.dart' show openIncomingFile;
import 'screens/home.dart';
import 'screens/library.dart';
import 'screens/now_playing.dart';
import 'screens/recognize_sheet.dart' show showRecognize;
import 'screens/search.dart';
import 'theme.dart';

class Shell extends StatefulWidget {
  const Shell(this.catalog, {super.key, this.initialTab = 0, this.onRefresh});
  final Catalog catalog;
  final Future<void> Function()? onRefresh;
  final int initialTab;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late int _tab = widget.initialTab;
  int _dir = 1;

  static const _shortcut = MethodChannel('muse/shortcut');
  static const _open = MethodChannel('muse/open');

  @override
  void initState() {
    super.initState();
    // «Что играет» from the launcher icon: now, or when the app was closed.
    _shortcut.setMethodCallHandler((call) async {
      if (call.method == 'recognize') _recognize();
      return null;
    });
    // A playlist file opened in Muse from another app: now, or at start.
    _open.setMethodCallHandler((call) async {
      if (call.method == 'ready') _takeFile();
      return null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (await _shortcut.invokeMethod<bool>('pending') == true) _recognize();
      } catch (_) {}
      _takeFile();
    });
  }

  Future<void> _takeFile() async {
    Object? got;
    try {
      got = await _open.invokeMethod<Object>('pending');
    } catch (_) {
      return;
    }
    if (got == null || !mounted) return;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    await openIncomingFile(context, got);
  }

  void _recognize() {
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    showRecognize(context);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pages = [
      HomeScreen(widget.catalog, onRefresh: widget.onRefresh),
      SearchScreen(widget.catalog),
      LibraryScreen(widget.catalog),
    ];
    final under =
        ModalRoute.of(context)?.secondaryAnimation ?? kAlwaysDismissedAnimation;
    final shell = Scaffold(
      resizeToAvoidBottomInset: false,
      body: AnimatedBuilder(
        animation: under,
        // When the player sheet opens, this screen recedes: smaller and darker.
        builder: (_, child) {
          final v = Curves.easeOut.transform(under.value);
          return Transform.scale(
            scale: 1 - 0.07 * v,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                IgnorePointer(
                  child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.6 * v)),
                ),
              ],
            ),
          );
        },
        child: Stack(
          children: [
            for (final (i, page) in pages.indexed)
              _TabPage(visible: i == _tab, dir: _dir, child: page),
            // Darken the very bottom so labels stay readable over white artwork.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: pad + 182,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: keyboard ? 0 : 1,
                  duration: const Duration(milliseconds: 250),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), veil(0.4), veil(0.6)],
                        stops: [0, 0.55, 1],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: pad + 10,
              child: AnimatedSlide(
                offset: Offset(0, keyboard ? 2 : 0),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                child: _Dock(_tab, (i) {
                  Haptics.selectionClick();
                  setState(() {
                    _dir = i >= _tab ? 1 : -1;
                    _tab = i;
                  });
                }),
              ),
            ),
          ],
        ),
      ),
    );
    // "Back" from another tab returns home instead of closing the app.
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        setState(() {
          _dir = -1;
          _tab = 0;
        });
      },
      child: shell,
    );
  }
}

/// Cross-fades between tabs while sliding a little in the direction of travel.
/// Hidden tabs stay alive (scroll position, search text) but are not painted.
class _TabPage extends StatefulWidget {
  const _TabPage({
    required this.visible,
    required this.dir,
    required this.child,
  });
  final bool visible;

  /// Direction of travel: 1 when moving to a tab on the right, -1 to the left.
  final int dir;
  final Widget child;

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage>
    with SingleTickerProviderStateMixin {
  // The old page leaves quickly, then the new one arrives: no ghosting.
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
    reverseDuration: const Duration(milliseconds: 160),
    value: widget.visible ? 1 : 0,
  );

  @override
  void didUpdateWidget(_TabPage old) {
    super.didUpdateWidget(old);
    if (widget.visible != old.visible) {
      widget.visible ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      if (_c.isDismissed) {
        return Offstage(child: TickerMode(enabled: false, child: child!));
      }
      final leaving = _c.status == AnimationStatus.reverse;
      final k = leaving
          ? Curves.easeIn.transform(_c.value)
          : const Interval(
              0.25,
              1,
              curve: Curves.easeOutCubic,
            ).transform(_c.value);
      final shift = (1 - k) * 44 * widget.dir * (leaving ? -1 : 1);
      return IgnorePointer(
        ignoring: !widget.visible,
        child: Opacity(
          opacity: k,
          child: Transform.translate(offset: Offset(shift, 0), child: child),
        ),
      );
    },
    child: widget.child,
  );
}

/// Two floating pieces of glass with air between them: the playing track,
/// and below it the navigation.
class _Dock extends StatelessWidget {
  const _Dock(this.index, this.onSelect);
  final int index;
  final ValueChanged<int> onSelect;

  static Widget _island(double radius, Widget child) => Glass(
    radius: radius,
    blur: 22,
    tint: 0,
    child: ColoredBox(color: veil(0.451), child: child),
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const MiniPlayerIsland(),
      const SizedBox(height: 10),
      _island(29, _TabBar(index, onSelect)),
    ],
  );
}

class MiniPlayerIsland extends StatelessWidget {
  const MiniPlayerIsland({super.key});

  @override
  Widget build(BuildContext context) => switch (Skin.i.player.mini) {
    MiniStyle.card => _Dock._island(24, const MiniPlayer()),
    MiniStyle.pill => _Dock._island(31, const MiniPlayer()),
    MiniStyle.flat => DecoratedBox(
      decoration: ShapeDecoration(
        color: panel,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(Skin.i.radius(12)),
          side: BorderSide(color: hairline),
        ),
      ),
      child: const MiniPlayer(),
    ),
  };
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer();

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final t = player.current;
    final look = Skin.i.player;
    void open() => Navigator.push(context, nowPlayingRoute());

    Widget swap(Widget child, Object key) => AnimatedSwitcher(
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      duration: const Duration(milliseconds: 300),
      child: KeyedSubtree(key: ValueKey(key), child: child),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() < 350) return;
        Haptics.selectionClick();
        // Left for the next song, right for the one before.
        player.skip(v < 0 ? 1 : -1);
      },
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -250) open();
      },
      onTap: open,
      child: SizedBox(
        height: 62,
        child: Stack(
          // Without this the row sticks to the top of the card.
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
              child: Row(
                children: [
                  if (look.miniCover) ...[
                    PlayerMorph(
                      PlayerPart.artwork,
                      child: swap(
                        SizedBox.square(
                          dimension: 40,
                          child: look.miniRound
                              ? ClipOval(child: Cover.track(t, radius: 0))
                              : Cover.track(t, radius: 11),
                        ),
                        'c${t.id}',
                      ),
                    ),
                    const SizedBox(width: 12),
                  ] else
                    const SizedBox(width: 6),
                  Expanded(
                    child: PlayerMorph(
                      PlayerPart.label,
                      child: swap(
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type(15, weight: 600),
                            ),
                            if (look.miniArtist) ...[
                              const SizedBox(height: 1),
                              Text(
                                t.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type(12.5, color: dim),
                              ),
                            ],
                          ],
                        ),
                        't${t.id}',
                      ),
                    ),
                  ),
                  if (look.miniPrevious)
                    SkipButton(
                      previous: true,
                      size: 19,
                      hit: 44,
                      onTap: () => player.previous(),
                    ),
                  PlayerMorph(
                    PlayerPart.play,
                    child: Pressable(
                      depth: 0.14,
                      onTap: () {
                        Haptics.lightImpact();
                        player.toggle();
                      },
                      // Same look as the big button, so the morph between
                      // them only grows it.
                      child: PlayFace(
                        style: look.playStyle,
                        size: 34,
                        playing: player.playing,
                        waiting: player.waiting,
                      ),
                    ),
                  ),
                  if (look.miniNext)
                    PlayerMorph(
                      PlayerPart.next,
                      child: SkipButton(
                        size: 19,
                        hit: 44,
                        onTap: () => player.skip(1),
                      ),
                    )
                  else
                    const SizedBox(width: 6),
                ],
              ),
            ),
            // Progress is a hairline along the bottom of the card, kept clear
            // of the rounded corners.
            if (Skin.i.miniProgress)
              Positioned(
                left: 20,
                right: 20,
                bottom: 0,
                child: Tick(
                  every: const Duration(milliseconds: 500),
                  builder: (_, p) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: p.progress.clamp(0.0, 1.0),
                    child: SizedBox(
                      height: 1.5,
                      child: ColoredBox(color: accent),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TabBar extends StatefulWidget {
  const _TabBar(this.index, this.onSelect);
  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<_TabBar> createState() => _TabBarState();
}

class _TabBarState extends State<_TabBar> with SingleTickerProviderStateMixin {
  static const _items = [
    (
      CupertinoIcons.house,
      CupertinoIcons.house_fill,
      'Главная',
      'home',
      'home_fill',
    ),
    (CupertinoIcons.search, CupertinoIcons.search, 'Поиск', 'search', 'search'),
    (
      CupertinoIcons.square_stack,
      CupertinoIcons.square_stack_fill,
      'Медиатека',
      'library',
      'library_fill',
    ),
  ];

  late final _c = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );

  @override
  void didUpdateWidget(_TabBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _c.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 260, damping: 16),
          _c.value,
          widget.index.toDouble(),
          _c.velocity,
        ),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          double sel(int i) => (1 - (_c.value - i).abs()).clamp(0.0, 1.0);
          // The marker stretches while it travels, like a drop of liquid.
          final stretch = (_c.velocity.abs() * 0.09).clamp(0.0, 1.4);
          return Stack(
            children: [
              Positioned.fill(
                child: Align(
                  alignment: Alignment(_c.value - 1, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / 3,
                    heightFactor: 1,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SizedBox(
                          width: 16 * (1 + stretch * 1.6),
                          height: 3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.all(
                                Radius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, item) in _items.indexed)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == widget.index,
                        label: item.$3,
                        child: Pressable(
                          depth: 0.1,
                          onTap: () => widget.onSelect(i),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Transform.scale(
                                scale: 1 + 0.1 * sel(i),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MIcon(
                                      sel(i) > 0.5 ? item.$2 : item.$1,
                                      id: sel(i) > 0.5 ? item.$5 : item.$4,
                                      size: 24,
                                      color: Color.lerp(
                                        shade(0.549),
                                        white,
                                        sel(i),
                                      ),
                                    ),
                                    if (Skin.i.tabLabels)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          item.$3,
                                          maxLines: 1,
                                          style: type(
                                            10.5,
                                            weight: sel(i) > .5 ? 650 : 500,
                                            color: Color.lerp(
                                              shade(0.549),
                                              white,
                                              sel(i),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
