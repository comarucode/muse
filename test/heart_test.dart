import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/heart.dart';
import 'package:muse/data.dart';
import 'package:muse/screens/now_playing.dart';
import 'package:muse/player_morph.dart';

import 'shp_test.dart' show TestPlayer;

class _Likes extends TestPlayer {
  @override
  void like(Track t) {
    if (isLiked(t)) {
      likedTracks.clear();
    } else {
      likedTracks.add(t);
    }
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'heart animates in both directions and the cover responds to a double tap',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final p = _Likes();
      await tester.pumpWidget(
        PlayerScope(
          player: p,
          child: const MaterialApp(home: NowPlaying()),
        ),
      );
      for (final on in [true, false]) {
        await tester.tap(find.byType(LikeButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 170));
        final button = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(HeartMark),
            matching: find.byType(CustomPaint),
          ),
        );
        final effect = button.painter! as HeartPainter;
        expect(effect.on, on);
        expect(effect.clock.value, inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 700));
        expect(effect.clock.value, 1);
      }
      final cover = find.byWidgetPredicate(
        (w) => w is PlayerMorph && w.part == PlayerPart.artwork,
      );
      await tester.tap(cover);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(cover);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(p.isLiked(p.current), true);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
      p.dispose();
    },
  );
}
