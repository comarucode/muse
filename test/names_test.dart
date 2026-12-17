import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/names.dart';
import 'package:muse/streaming.dart';
import 'package:muse/taste.dart';

void main() {
  Track t(String artist, String title, {int s = 200, String e = 'yt:x'}) =>
      Streaming.make('$artist$title$e', title, artist, '', s, null, e);

  test('one artist however a service spells it', () {
    for (final (a, b) in [
      ('Оксимирон', 'Oxxxymiron'),
      ('OXXXYMIRON', 'оксимирон'),
      ('Скриптонит', 'Skriptonit'),
      // Typed with look-alike letters of the other script.
      ('Cкриптoнит', 'Скриптонит'),
      ('РНАRАОН', 'PHARAOH'),
      ('Земфира', 'Zemfira'),
      ('Кино', 'Kino'),
      ('Джиган', 'Jigan'),
    ]) {
      expect(spellingKey(a), spellingKey(b), reason: '$a / $b');
    }
    for (final (a, b) in [
      ('Кино', 'Сплин'),
      ('Oxxxymiron', 'Oxygen'),
      ('Мот', 'Монеточка'),
    ]) {
      expect(spellingKey(a), isNot(spellingKey(b)), reason: '$a / $b');
    }
  });

  test('the wave counts them as one artist and one song', () {
    final ru = t('Оксимирон', 'Город под подошвой');
    final en = t('Oxxxymiron', 'Город Под Подошвой', e: 'sc:1');
    expect(artistKey(ru), artistKey(en));
    expect(songKey(ru), songKey(en));
    // An upload that names the artist in the title.
    final upload = t('fan page', 'Oxxxymiron - Город под подошвой', e: 'sc:2');
    learnArtist('Oxxxymiron');
    expect(songKey(upload), songKey(ru));
  });

  test('another service finds the song under another spelling', () {
    final wanted = t('Оксимирон', 'Где нас нет', s: 245);
    final found = Streaming.verifiedMatch(wanted, [
      t('Oxxxymiron', 'Где нас нет (Remix)', s: 246, e: 'sc:1'),
      t('Someone', 'Где нас нет', s: 245, e: 'sc:2'),
      t('Oxxxymiron', 'Где нас нет', s: 244, e: 'sc:3'),
    ]);
    expect(found?.endpoint, 'sc:3');
  });

  test('stand-ins: every other service once, its own never', () {
    final yt = t('Кино', 'Кукушка', e: 'yt:a');
    final tried = <String>{};
    final first = Streaming.standIns(yt, tried);
    expect(first, isNot(contains('YouTube')));
    expect(first, contains('SoundCloud'));
    tried.addAll(first);
    expect(Streaming.standIns(yt, tried), isEmpty);
    final cloud = t(
      'Кино',
      'Кукушка',
      e: 'https://api-v2.soundcloud.com/media/soundcloud:tracks:1/x',
    );
    expect(Streaming.sourceName(cloud), 'SoundCloud');
    expect(Streaming.standIns(cloud, {}), isNot(contains('SoundCloud')));
    if (Streaming.youtubeEnabled) {
      expect(Streaming.standIns(cloud, {}), contains('YouTube'));
    }
  });
}
