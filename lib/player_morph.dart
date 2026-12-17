import 'dart:math' as math;
import 'dart:math' show max;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'cover.dart';
import 'motion.dart';
import 'player.dart';
import 'player_look.dart';
import 'skin.dart' show Skin;
import 'theme.dart';

const artworkCurve = Cubic(.27, .06, .25, 1);

enum PlayerPart { artwork, label, play, next }

/// Lift the cover before it grows across the two lines of type.
class _CoverPath extends RectTween {
  _CoverPath({super.begin, super.end});
  @override
  Rect lerp(double t) {
    final rect = Rect.lerp(begin, end, t)!;
    final lift = math.min(
      54.0,
      (end!.center.dy - begin!.center.dy).abs() * .32,
    );
    return rect.translate(0, -4 * t * (1 - t) * lift);
  }
}

class PlayerMorph extends StatelessWidget {
  const PlayerMorph(this.part, {required this.child, super.key});
  final PlayerPart part;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curve = switch (part) {
      PlayerPart.artwork => artworkCurve,
      PlayerPart.label => const Cubic(.34, .02, .28, 1),
      _ => const Cubic(.22, .12, .28, 1),
    };
    return Hero(
      tag: part,
      transitionOnUserGestures: true,
      curve: curve,
      reverseCurve: curve,
      createRectTween: (a, b) => part == PlayerPart.artwork
          ? _CoverPath(begin: a, end: b)
          : RectTween(begin: a, end: b),
      flightShuttleBuilder: (context, animation, direction, from, to) {
        final player = PlayerScope.of(context);
        final track = player.current;
        return AnimatedBuilder(
          animation: animation,
          builder: (_, _) {
            final v = animation.value;
            double mix(double a, double b) => ui.lerpDouble(a, b, v)!;
            switch (part) {
              case PlayerPart.artwork:
                final look = Skin.i.player;
                return LayoutBuilder(
                  builder: (_, box) {
                    // Radii are scaled by the theme inside Cover; undo that
                    // for the round shapes so they stay round.
                    final half =
                        box.maxWidth / 2 / max(Skin.i.coverRadius, .01);
                    final from = look.miniRound ? half : 11.0;
                    final to = switch (look.artShape) {
                      ArtShape.rounded =>
                        look.artRadius *
                            (player.playing || !look.artBreath ? 1 : .9),
                      ArtShape.square => 0.0,
                      ArtShape.circle || ArtShape.vinyl => half,
                    };
                    return Cover.track(track, radius: mix(from, to));
                  },
                );
              case PlayerPart.play:
                // Mini and full buttons share one look, so the flight only
                // grows it: no swap of style halfway.
                final look = Skin.i.player;
                return Center(
                  child: PlayFace(
                    style: look.playStyle,
                    size: mix(34, look.playSize),
                    playing: player.playing,
                    waiting: player.waiting,
                  ),
                );
              case PlayerPart.next:
                return Center(
                  child: SkipIcon(size: mix(19, Skin.i.player.skipSize)),
                );
              case PlayerPart.label:
                final look = Skin.i.player;
                final center = look.align == TitleAlign.center;
                // The mini player keeps the title on the left; the full one
                // may centre it, so the lines slide across while they grow.
                final x = center ? v : 0.0;
                Widget line(String value, TextStyle style, double y) => Align(
                  alignment: Alignment(-1 + x, y),
                  child: Text(
                    value,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    textAlign: center ? TextAlign.center : TextAlign.start,
                    style: style.copyWith(
                      inherit: false,
                      decoration: TextDecoration.none,
                    ),
                  ),
                );
                final artist = look.miniArtist ? 1.0 : v;
                return ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      line(
                        track.title,
                        type(
                          mix(15, look.titleSize),
                          weight: mix(600, look.titleWeight.toDouble()).round(),
                          spacing: mix(0, -.8 * look.titleSize / 28),
                        ),
                        // Alone in the mini player the title sits mid-height.
                        look.miniArtist ? -1 : -v,
                      ),
                      Opacity(
                        opacity: artist,
                        child: line(
                          player.failed && v > .5
                              ? player.failure
                              : (v > .5 ? player.notice : null) ?? track.artist,
                          type(mix(12.5, look.artistSize), color: dim),
                          1,
                        ),
                      ),
                    ],
                  ),
                );
            }
          },
        );
      },
      child: child,
    );
  }
}

/// The play button without its gesture, in the style the user chose. The mini
/// player, the full player and the flight between them all draw this.
class PlayFace extends StatelessWidget {
  const PlayFace({
    super.key,
    required this.style,
    required this.size,
    required this.playing,
    required this.waiting,
  });
  final PlayStyle style;
  final double size;
  final bool playing, waiting;

  @override
  Widget build(BuildContext context) {
    final border = Skin.i.buttonBorder;
    final icon = PlayPauseIcon(
      playing: playing,
      waiting: waiting,
      size: size * (style == PlayStyle.bare ? .6 : .43),
      color: switch (style) {
        PlayStyle.solid => onAccent,
        PlayStyle.outline => accent,
        _ => white,
      },
      solid: style != PlayStyle.glass && style != PlayStyle.bare,
    );
    final face = SizedBox.square(
      dimension: size,
      child: Center(child: icon),
    );
    return switch (style) {
      PlayStyle.solid => DecoratedBox(
        decoration: ShapeDecoration(color: accent, shape: border(size)),
        child: face,
      ),
      PlayStyle.outline => DecoratedBox(
        decoration: ShapeDecoration(
          shape: border(
            size,
            side: BorderSide(color: accent, width: (size / 31).clamp(1.4, 3.0)),
          ),
        ),
        child: face,
      ),
      PlayStyle.glass => ClipPath(
        clipper: ShapeBorderClipper(shape: border(size)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: shade(.12),
              shape: border(size, side: BorderSide(color: shade(.3))),
            ),
            child: face,
          ),
        ),
      ),
      PlayStyle.bare => face,
    };
  }
}
