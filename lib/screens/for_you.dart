import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../cover.dart';
import '../data.dart';
import '../motion.dart';
import '../player.dart';
import '../taste.dart';
import '../theme.dart';
import '../widgets.dart';
import 'actions.dart';

/// "For you" and "Recently played" on the home screen.
class ForYou extends StatelessWidget {
  const ForYou({super.key});

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    final taste = Taste.instance;
    return ListenableBuilder(
      listenable: taste,
      builder: (context, _) {
        // After the frame: the update may notify listeners.
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => taste.update(player.likedTracks),
        );
        final picks = taste.picks;
        final queue = [for (final p in picks) p.track];
        final recent = taste.recent;
        final String? note = picks.isNotEmpty
            ? null
            : taste.busy
            ? 'Подбираю…'
            : taste.seeds(player.likedTracks).isEmpty
            ? 'Поставьте сердце паре треков или послушайте что-нибудь, '
                  'и здесь появится подборка под ваш вкус.'
            : 'Пока ничего не подобралось. Попробую ещё раз чуть позже.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Expanded(child: Heading('Для вас')),
                  if (picks.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Pressable(
                        depth: 0.08,
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          player.play(queue.first, queue);
                        },
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MIcon(
                                CupertinoIcons.play_fill,
                                size: 13,
                                color: onAccent,
                                keepColor: true,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Слушать всё',
                                style: type(13, weight: 650, color: onAccent),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(note, style: type(14, color: dim, height: 1.4)),
              )
            else
              _Shelf(
                [
                  for (final p in picks)
                    (p.track, 'Похоже на «${p.because.title}»'),
                ],
                queue,
                size: 156,
              ),
            if (recent.isNotEmpty) ...[
              const Heading('Недавно слушали'),
              _Shelf(
                [for (final t in recent) (t, t.artist)],
                recent,
                size: 118,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf(this.items, this.queue, {required this.size});
  final List<(Track, String)> items;
  final List<Track> queue;
  final double size;

  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    return SizedBox(
      height: size + MediaQuery.textScalerOf(context).scale(52),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final (t, line) = items[i];
          return Reveal(
            key: ValueKey(t.id),
            index: i < 4 ? i + 2 : 99,
            child: Pressable(
              depth: 0.05,
              onTap: () {
                HapticFeedback.selectionClick();
                player.play(t, queue);
              },
              onLongPress: () => showTrackActions(context, t),
              child: SizedBox(
                width: size,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Cover.track(t, size: size),
                    const SizedBox(height: 8),
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(14, weight: 500),
                    ),
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(12, color: dim),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
