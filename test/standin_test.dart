import 'package:flutter_test/flutter_test.dart';
import 'package:muse/cover.dart';
import 'package:muse/data.dart';
import 'package:muse/streaming.dart';

void main() {
  Track t(String title, String artist) =>
      Track(1, title, artist, '', 0, CoverStyle.values.first, endpoint: 'yt:x');

  test('re-uploads are matched by the artist in the title', () {
    final c = Streaming.asCredited(
      t('Rick Astley - Never Gonna Give You Up [HQ]', 'AllKindsOfStuff'),
    );
    expect(c.artist, 'Rick Astley');
    expect(c.title, 'Never Gonna Give You Up');
    expect(c.endpoint, 'yt:x');
    expect(
      Streaming.asCredited(
        t('The Weeknd - Blinding Lights // Lyrics + Español', 'Bruno'),
      ).title,
      'Blinding Lights',
    );
    // Its own artist in front, or a remix after the dash: left as it is.
    expect(
      Streaming.asCredited(t('Кино - Группа крови', 'Кино')).artist,
      'Кино',
    );
    expect(
      Streaming.asCredited(t('Song - Someone Remix', 'Artist')).artist,
      'Artist',
    );
  });
}
