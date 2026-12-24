export 'heart.dart' show LikeButton;
import 'heart.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cover.dart';
import 'data.dart';
import 'glass.dart';
import 'motion.dart';
import 'player.dart';
import 'screens/actions.dart';
import 'screens/now_playing.dart';
import 'theme.dart';

/// Space under scrolling content so it can pass behind the glass bars.
double bottomInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + 176;

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 32, 20, 12),
    child: Text(text, style: type(20, weight: 600, spacing: -0.3)),
  );
}

/// A screen with a large title that turns into a glass bar when scrolled.
class PageScaffold extends StatefulWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.action,
    required this.children,
    this.onRefresh,
  });
  final Widget? action;
  final String title;
  final List<Widget> children;

  /// When set, pulling the page down reloads it.
  final Future<void> Function()? onRefresh;

  @override
  State<PageScaffold> createState() => _PageScaffoldState();
}

class _PageScaffoldState extends State<PageScaffold> {
  final _scroll = ScrollController();
  bool _compact = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final compact = _scroll.hasClients && _scroll.offset > 64;
      if (compact != _compact) setState(() => _compact = compact);
    });
  }

  Widget _refreshable(double top, Widget list) => widget.onRefresh == null
      ? list
      : RefreshIndicator(
          onRefresh: widget.onRefresh!,
          edgeOffset: top,
          color: onAccent,
          backgroundColor: accent,
          child: list,
        );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        _refreshable(
          top,
          ListView(
            controller: _scroll,
            // Scrolling results puts the keyboard away.
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: widget.onRefresh == null
                ? const BouncingScrollPhysics()
                // The refresh circle needs the list not to bounce at the top.
                : const AlwaysScrollableScrollPhysics(
                    parent: ClampingScrollPhysics(),
                  ),
            padding: EdgeInsets.only(
              top: top + 12,
              bottom: bottomInset(context),
            ),
            children: [
              Reveal(
                index: 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.title,
                          style: type(34, weight: 800, spacing: -1.3),
                        ),
                      ),
                      ?widget.action,
                    ],
                  ),
                ),
              ),
              ...widget.children,
            ],
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AnimatedSlide(
            offset: Offset(0, _compact ? 0 : -1.05),
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            child: SizedBox(
              height: top + 54,
              child: Glass(
                radius: 0,
                rim: false,
                blur: 18,
                tint: 0.03,
                child: ColoredBox(
                  color: veil(0.502),
                  child: SafeArea(
                    bottom: false,
                    child: Stack(
                      alignment: Alignment.center,
                      fit: StackFit.expand,
                      children: [
                        Center(
                          child: Text(
                            widget.title,
                            style: type(16, weight: 600),
                          ),
                        ),
                        if (widget.action != null)
                          Positioned(right: 20, top: 3, child: widget.action!),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class TrackRow extends StatelessWidget {
  const TrackRow(
    this.track, {
    super.key,
    required this.queue,
    this.index = 99,
    this.playlistOrigin,
  });
  final Object? playlistOrigin;
  final Track track;
  final List<Track> queue;
  final int index;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final active = player.current.id == track.id;
    return Reveal(
      index: index,
      child: InkWell(
        onTap: () {
          if (track.locked) {
            Haptics.heavyImpact();
            return;
          }
          Haptics.selectionClick();
          // The song already on: show it rather than start it over.
          if (active &&
              player.started &&
              !player.failed &&
              (playlistOrigin == null ||
                  player.playlistOrigin == playlistOrigin)) {
            if (!player.playing) player.toggle();
            Navigator.of(context).push(nowPlayingRoute());
            return;
          }
          player.play(track, queue, Duration.zero, false, playlistOrigin);
        },
        onLongPress: track.locked
            ? null
            : () => showTrackActions(context, track),
        child: Opacity(
          opacity: track.locked ? 0.4 : 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(
              children: [
                Cover.track(track, size: 52, radius: 8),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 250),
                        style: type(16, weight: active ? 700 : 500),
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        track.locked
                            ? '${track.artist}  ·  защищён правообладателем'
                            : '${track.artist}  ·  ${clock(track.length)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type(13, color: dim),
                      ),
                    ],
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (c, a) => ScaleTransition(
                    scale: a,
                    child: FadeTransition(opacity: a, child: c),
                  ),
                  child: active
                      ? Padding(
                          key: const ValueKey('eq'),
                          padding: const EdgeInsets.only(right: 4),
                          child: EqBars(playing: player.playing),
                        )
                      : const SizedBox(key: ValueKey('none')),
                ),
                if (track.locked)
                  Padding(
                    padding: EdgeInsets.only(right: 14),
                    child: MIcon(
                      CupertinoIcons.lock_fill,
                      size: 16,
                      color: white,
                    ),
                  )
                else
                  LikeButton(track),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round button, 48dp or larger. Glass by default, white when [solid].
class GlassButton extends StatelessWidget {
  final bool waiting;
  const GlassButton({
    this.waiting = false,
    super.key,
    this.icon,
    this.playPause,
    required this.label,
    required this.onTap,
    this.size = 48,
    this.solid = false,
  }) : assert(icon != null || playPause != null);

  final IconData? icon;

  /// When set, shows the morphing play/pause icon in this state.
  final bool? playPause;
  final String label;
  final VoidCallback onTap;
  final double size;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final color = solid ? onAccent : white;
    final face = SizedBox.square(
      dimension: size,
      child: Center(
        child: playPause != null
            ? PlayPauseIcon(
                playing: playPause!,
                waiting: waiting,
                size: size * 0.43,
                color: color,
                solid: solid,
              )
            : MIcon(icon, size: size * 0.44, color: color, keepColor: solid),
      ),
    );
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap,
        // Glass swells under the finger; the solid button sinks.
        depth: solid ? 0.1 : -0.12,
        child: solid
            ? DecoratedBox(
                decoration: ShapeDecoration(
                  color: accent,
                  shape: Skin.i.buttonBorder(size),
                ),
                child: face,
              )
            : DecoratedBox(
                decoration: ShapeDecoration(
                  color: ink,
                  shape: Skin.i.buttonBorder(
                    size,
                    side: BorderSide(color: shade(0.4)),
                  ),
                ),
                child: face,
              ),
      ),
    );
  }
}

/// Glass capsule with a thumb that slides on a spring.
class GlassSegmented extends StatelessWidget {
  const GlassSegmented({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final n = labels.length;
    return Glass(
      radius: 24,
      tint: 0,
      child: ColoredBox(
        color: veil(0.18),
        child: SizedBox(
          height: 46,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Stack(
              children: [
                AnimatedAlign(
                  duration: const Duration(milliseconds: 460),
                  curve: Curves.easeOutBack,
                  alignment: Alignment(-1 + 2 * index / (n - 1), 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / n,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.all(
                          Radius.circular(Skin.i.radius(20)),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final (i, label) in labels.indexed)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == index,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              Haptics.selectionClick();
                              onChanged(i);
                            },
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 250),
                                style: type(
                                  14,
                                  weight: i == index ? 600 : 500,
                                  color: i == index ? onAccent : white,
                                ),
                                child: Text(label),
                              ),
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
    );
  }
}

/// Chart line: a big outlined rank number, then the track.
class ChartRow extends StatelessWidget {
  const ChartRow(
    this.rank,
    this.track, {
    super.key,
    required this.queue,
    this.index = 99,
  });
  final int rank;
  final Track track;
  final List<Track> queue;
  final int index;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final first = rank == 1;
    final base = type(40, weight: 800, spacing: -2, tabular: true);
    final number = first
        ? base
        : base.copyWith(
            color: null,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.1
              ..color = white,
          );
    return Reveal(
      index: index,
      child: Pressable(
        depth: 0.02,
        onTap: () {
          Haptics.selectionClick();
          player.play(track, queue);
        },
        onLongPress: () => showTrackActions(context, track),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
          child: Row(
            children: [
              SizedBox(width: 44, child: Text('$rank', style: number)),
              const SizedBox(width: 6),
              Cover.track(track, size: 56, radius: 12),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(16, weight: 600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(13, color: dim),
                    ),
                  ],
                ),
              ),
              Text(
                clock(track.length),
                style: type(13, color: faint, tabular: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
