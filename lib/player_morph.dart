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
                final look = Skin.i.player;
                // The mini button is always filled; the big one may not be.
                final filled = look.playStyle == PlayStyle.solid;
                final end = switch (look.playStyle) {
                  PlayStyle.solid => onAccent,
                  PlayStyle.outline => accent,
                  _ => white,
                };
                return DecoratedBox(
                  decoration: ShapeDecoration(
                    color: filled ? accent : accent.withValues(alpha: 1 - v),
                    shape: Skin.i.buttonBorder(mix(34, look.playSize)),
                  ),
                  child: Center(
                    child: PlayPauseIcon(
                      waiting: player.waiting,
                      playing: player.playing,
                      color: Color.lerp(onAccent, end, v),
                      solid: true,
                      size: mix(
                        15,
                        look.playSize *
                            (look.playStyle == PlayStyle.bare ? .6 : .43),
                      ),
                    ),
                  ),
                );
              case PlayerPart.next:
                return Center(
                  child: SkipIcon(size: mix(19, Skin.i.player.skipSize)),
                );
              case PlayerPart.label:
                Widget line(String value, TextStyle style, Alignment anchor) =>
                    Align(
                      alignment: anchor,
                      child: Text(
                        value,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(
                          inherit: false,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    );
                return ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      line(
                        track.title,
                        type(
                          mix(15, 28),
                          weight: mix(600, 700).round(),
                          spacing: mix(0, -.8),
                        ),
                        Alignment.topLeft,
                      ),
                      line(
                        player.failed && v > .5 ? player.failure : track.artist,
                        type(mix(12.5, 16), color: dim),
                        Alignment.bottomLeft,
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
