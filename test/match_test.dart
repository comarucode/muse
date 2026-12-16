import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data.dart';
import 'package:muse/streaming.dart';

void main() {
  var n = 0;
  Track t(String title, String artist, int seconds) =>
      Streaming.make('m${n++}', title, artist, '', seconds, null, 'x:$n');

  test('backup requires matching credit, duration and recording', () {
    final original = t('Song', 'River', 160);
    final other = t('Song', 'Another', 160);
    final remix = t('Song (Remix)', 'River', 160);
    final long = t('Song', 'River', 168);
    final copy = t('Song', 'River', 161);
    expect(Streaming.verifiedMatch(original, [other, remix, long]), isNull);
    expect(Streaming.verifiedMatch(original, [other, copy]), copy);
  });
  test('a stand-in is the same song, not a remix or cover', () {
    final wanted = t('Bohemian Rhapsody', 'Queen', 355);
    final copy = t('Queen - Bohemian Rhapsody', 'rizky.rilos', 352);
    expect(
      Streaming.sameSong(wanted, [
        t('Bohemian Rhapsody (Queen Cover)', 'PROTOMEN', 355),
        t('Queen - Bohemian Rhapsody - ReMastered Remix', 'X', 355),
        t('Queen-Bohemian Rhapsody{Sped Up}', 'Y', 354),
        t('Bohemian Rhapsody', 'Some Band', 330),
        copy,
      ]),
      copy,
    );
    expect(Streaming.sameSong(wanted, [t('Radio Ga Ga', 'Queen', 355)]), null);
    // Asking for a remix still finds the remix.
    final remix = t('Song (Club Remix)', 'A', 200);
    final same = t('Song (Club Remix)', 'A', 201);
    expect(Streaming.sameSong(remix, [same]), same);
  });
}
