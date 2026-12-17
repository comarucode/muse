import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/lyrics.dart';
import 'package:muse/screens/lyrics_sheet.dart';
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

  Duration ms(int v) => Duration(milliseconds: v);

  test('Apple TTML gives words, keeps spaces, drops backing vocals', () {
    const ttml =
        '<tt><body><div><p begin="27.395" end="28.960">'
        '<span begin="27.395" end="27.549">I</span> '
        '<span begin="27.549" end="27.740">been</span> '
        '<span begin="1:01.839" end="1:01.996">e</span>'
        '<span begin="1:01.996" end="1:02.529">nough</span>'
        '<span ttm:role="x-bg"><span begin="28.1" end="28.5">(ooh)</span></span>'
        '</p><p begin="0:01:05.000" end="0:01:06.000">Rock &amp; roll</p>'
        '</div></body></tt>';
    final l = LyricsSource.parseTtml(ttml, source: 'X')!;
    expect(l.lines.map((x) => x.text), ['I been enough', 'Rock & roll']);
    expect(l.hasWords, true);
    expect(l.wordsOf(0).map((w) => w.text), ['I ', 'been ', 'e', 'nough']);
    expect(l.wordsOf(0)[2].at, ms(61839));
    expect(l.wordsOf(1), isEmpty);
    expect(l.lines[1].at, ms(65000));
    // Syllables of one word stay one word.
    expect(SungLine.words(l.wordsOf(0)).map((w) => w.length), [1, 1, 2]);
  });

  test('LyricsPlus syllables: spaces join the word before, background out', () {
    final l = LyricsSource.parsePlus({
      'lyrics': [
        {
          'time': 1000,
          'duration': 900,
          'text': 'Группа крови',
          'syllabus': [
            {'time': 1000, 'duration': 300, 'text': 'Группа'},
            {'time': 1300, 'duration': 10, 'text': ' '},
            {'time': 1310, 'duration': 500, 'text': 'крови'},
            {'time': 1500, 'duration': 200, 'text': 'ah', 'isBackground': true},
          ],
        },
        {'time': 3000, 'duration': 1000, 'text': 'Line only'},
      ],
    })!;
    expect(l.lines.map((x) => x.text), ['Группа крови', 'Line only']);
    expect(l.wordsOf(0).map((w) => w.text), ['Группа ', 'крови']);
    expect(l.wordsOf(0).last.end, ms(1810));
    expect(l.wordsOf(1), isEmpty);
  });

  test('LRCLIB lyricsfile: words without ends last until the next', () {
    const yaml = """version: '1.0'
metadata:
  title: Song
lines:
- text: Load up on guns
  start_ms: 34860
  end_ms: 39080
  words:
  - text: 'Load '
    start_ms: 34860
  - text: 'It''s '
    start_ms: 37390
  - text: guns
    start_ms: 38845
- text: "Second \"line\""
  start_ms: 40000
""";
    final l = LyricsSource.parseLyricsFile(yaml)!;
    expect(l.lines.map((x) => x.text), ['Load up on guns', 'Second "line"']);
    expect(l.wordsOf(0).map((w) => w.text), ['Load ', "It's ", 'guns']);
    expect(l.wordsOf(0)[0].end, ms(37390));
    expect(l.wordsOf(0)[2].end, ms(39080));
    expect(l.wordsOf(1), isEmpty);
  });

  test('enhanced LRC times each word', () {
    final r = LyricsSource.parseLrcWords(
      '[00:12.00]<00:12.00>so <00:12.40>far <00:13.00>away\n[00:15.00]plain',
    );
    expect(r.lines.map((l) => l.text), ['so far away', 'plain']);
    expect(r.words[0].map((w) => w.text), ['so ', 'far ', 'away']);
    expect(r.words[0][0].end, ms(12400));
    expect(r.words[1], isEmpty);
  });

  test('credits before the words are left out', () {
    final t = Streaming.make('c', 'Группа крови', 'Кино', '', 286, null, 'x');
    final l = LyricsSource.tidy(
      const Lyrics([
        (at: Duration.zero, text: 'Группа крови - Кино (维克多·崔)'),
        (at: Duration(seconds: 1), text: '作词：Виктор Цой'),
        (at: Duration(seconds: 45), text: 'Тёплое место, но улицы ждут'),
      ], synced: true),
      t,
    )!;
    expect(l.lines.map((x) => x.text), ['Тёплое место, но улицы ждут']);
  });

  test('a word fills by letters as it is sung', () {
    final word = <Word>[
      (at: ms(0), end: ms(100), text: 'e'),
      (at: ms(100), end: ms(500), text: 'nough'),
    ];
    expect(SungLine.sung(word, ms(-10)), 0);
    expect(SungLine.sung(word, ms(100)), closeTo(1 / 6, 1e-9));
    expect(SungLine.sung(word, ms(300)), closeTo((1 + 2.5) / 6, 1e-9));
    expect(SungLine.sung(word, ms(900)), 1);
  });

  test('words beat lines, whatever the order of the providers', () async {
    LyricsSource.yandex = (_) async => '[00:01.00]Строка\n[00:02.00]Ещё';
    LyricsSource.get = (uri) async {
      switch (uri.host) {
        case 'lrclib.net':
          return jsonEncode({
            'duration': 200,
            'syncedLyrics': '[00:01.00]<00:01.00>По <00:01.50>словам',
          });
        case 'lyrics-api.boidu.dev':
          throw Exception('down');
        default:
          return null;
      }
    };
    final t = Streaming.make('w', 'Песня', 'Артист', '', 200, null, 'ya:5');
    final l = (await LyricsSource.find(t))!;
    expect(l.source, 'LRCLIB');
    expect(l.hasWords, true);

    // Without word timings anywhere, the first in order with lines wins.
    LyricsSource.forget();
    LyricsSource.get = (uri) async => null;
    final lines = (await LyricsSource.find(t))!;
    expect(lines.source, 'Яндекс Музыка');
    expect(lines.hasWords, false);
    expect(lines.synced, true);
  });
}
