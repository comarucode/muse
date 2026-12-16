import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/streaming.dart';
import 'package:muse/taste.dart';

void main() {
  var n = 0;
  t(String title, String artist) =>
      Streaming.make('t${n++}', title, artist, '', 100, null, 'yt:x$n');

  test('shared picks rank first, known songs and artist floods are cut', () {
    final liked = t('Seed', 'Me');
    final other = t('Other seed', 'Me');
    final shared = t('Shared', 'B');
    final picks = blend(
      [(track: liked, weight: 2), (track: other, weight: 1)],
      [
        [t('Seed (Remastered)', 'Me'), t('A1', 'A'), shared, t('A2', 'A')],
        [t('A3', 'A'), t('Shared', 'B')],
      ],
      known: [liked],
    );
    expect(picks.first.track.title, 'Shared');
    expect(picks.first.because, liked);
    expect(picks.where((p) => p.track.artist == 'A').length, 2);
    expect(picks.any((p) => p.track.title.startsWith('Seed')), false);
  });

  test('YouTube Music radio returns similar songs', () async {
    HttpOverrides.global = null;
    final found = await Streaming.youtubeRadio('AbH_X9gLyKo');
    expect(found.length, greaterThan(10));
    // ignore: avoid_print
    print(
      'radio: ${found.length}, ${found.first.artist} - ${found.first.title}',
    );
  });
}
