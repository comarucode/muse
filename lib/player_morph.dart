import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'cover.dart';
import 'motion.dart';
import 'player.dart';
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
                return Cover.track(
                  track,
                  radius: mix(11, player.playing ? 22 : 19.8),
                );
              case PlayerPart.play:
                return DecoratedBox(
                  decoration: ShapeDecoration(
                    color: accent,
                    shape: Skin.i.buttonBorder(mix(34, 62)),
                  ),
                  child: Center(
                    child: PlayPauseIcon(
                      waiting: player.waiting,
                      playing: player.playing,
                      color: onAccent,
                      solid: true,
                      size: mix(15, 26.66),
                    ),
                  ),
                );
              case PlayerPart.next:
                return Center(child: SkipIcon(size: mix(19, 27.88)));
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
