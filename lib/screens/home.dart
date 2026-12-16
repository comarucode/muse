import 'wave_style.dart';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../cover.dart';
import '../data.dart';
import '../orb.dart';
import '../motion.dart';
import '../player.dart';
import '../taste.dart';
import '../theme.dart';
import '../widgets.dart';
import 'for_you.dart';
import 'library.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen(this.catalog, {super.key, this.onRefresh});
  final Catalog catalog;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final tracks = catalog.tracks;
    final artists = <String, Track>{};
    for (final t in tracks) {
      artists.putIfAbsent(t.artist, () => t);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<WaveStyle>(
          valueListenable: WaveStyle.current,
          builder: (_, style, _) => WaveBackdrop(style),
        ),
        PageScaffold(
          title: 'Muse',
          onRefresh: onRefresh,
          children: [
            Reveal(index: 1, child: _Wave(tracks)),
            const ForYou(),
            const Reveal(index: 8, child: Heading('Чарт SoundCloud')),
            for (final (i, t) in tracks.take(5).indexed)
              ChartRow(i + 1, t, queue: tracks, index: 9 + i),
            const Heading('Артисты'),
            SizedBox(
              height: 128,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: artists.length,
                separatorBuilder: (_, _) => const SizedBox(width: 18),
                itemBuilder: (_, i) {
                  final t = artists.values.elementAt(i);
                  return Pressable(
                    depth: 0.06,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      chooseArtist(context, t);
                    },
                    child: SizedBox(
                      width: 84,
                      child: Column(
                        children: [
                          ClipOval(child: Cover.track(t, size: 84, radius: 0)),
                          const SizedBox(height: 8),
                          Text(
                            t.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type(12.5, weight: 500),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const Heading('Ещё в тренде'),
            for (final (i, t) in tracks.skip(5).indexed)
              TrackRow(t, queue: tracks, index: i < 3 ? i + 6 : 99),
          ],
        ),
      ],
    );
  }
}

/// Muse Wave: the planet, and one button that starts an endless stream picked
/// for the listener.
class _Wave extends StatelessWidget {
  const _Wave(this.chart);

  /// Played until there is enough to go on.
  final List<Track> chart;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final on = player.wave && player.playing;
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      children: [
        SizedBox(
          width: width,
          height: width * 1.06,
          child: Orb(lively: on),
        ),
        Text('Muse Wave', style: type(34, weight: 800, spacing: -1.4)),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Text(
              player.wave
                  ? '${player.current.artist}  ·  ${player.current.title}'
                  : 'Поток без конца под ваш вкус',
              key: ValueKey(player.wave ? player.current.id : 0),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type(14, color: dim),
            ),
          ),
        ),
        const SizedBox(height: 18),
        GlassButton(
          playPause: on,
          waiting: player.wave && player.waiting,
          label: on ? 'Пауза' : 'Запустить Muse Wave',
          size: 68,
          solid: true,
          onTap: () {
            HapticFeedback.mediumImpact();
            if (player.wave) {
              player.toggle();
            } else {
              player.startWave(Taste.instance.wave(player.likedTracks, chart));
            }
          },
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}
