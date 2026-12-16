import 'package:flutter_test/flutter_test.dart';
import 'package:muse/lyrics.dart';
import 'package:muse/streaming.dart';

void main() {
  test('upload titles are cleaned before searching', () {
    final t = Streaming.make(
      'a',
      'Nafe Smallz - Know me better (Groove Edit)  [FREE DL]',
      "Louca's Groove",
      '',
      331,
      null,
      'x',
    );
    expect(LyricsSource.clean(t), (
      title: 'Know me better',
      artist: 'Nafe Smallz',
    ));
  });

  test('timed text is used only for a recording of the same length', () {
    final results = [
      {
        'duration': 200.0,
        'syncedLyrics': '[00:12.50] b\n[00:02.00][00:20.00] a',
        'plainLyrics': 'a\nb',
      },
    ];
    final same = LyricsSource.choose(results, 201)!;
    expect(same.synced, true);
    expect(same.lines.map((l) => l.text), ['a', 'b', 'a']);
    expect(same.lines[1].at, const Duration(seconds: 12, milliseconds: 500));
    expect(LyricsSource.choose(results, 212)!.synced, false);
    expect(LyricsSource.choose(results, 400), null);
  });
}
