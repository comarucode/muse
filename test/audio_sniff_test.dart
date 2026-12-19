import 'package:flutter_test/flutter_test.dart';
import 'package:muse/art.dart';
import 'package:muse/player.dart';

void main() {
  test('audio format from the first bytes', () {
    expect(audioExtension('ID3\x04\x00'.codeUnits), 'mp3');
    expect(audioExtension([0xFF, 0xFB, 0x90, 0x00]), 'mp3');
    expect(audioExtension([0xFF, 0xF1, 0x50, 0x80]), 'aac');
    expect(audioExtension([0, 0, 0, 0x20, ...'ftypM4A '.codeUnits]), 'm4a');
    expect(audioExtension('fLaC\x00'.codeUnits), 'flac');
    expect(audioExtension('RIFF\x00\x00\x00\x00WAVEfmt '.codeUnits), 'wav');
    expect(audioExtension('OggS\x00'.codeUnits), 'ogg');
    expect(audioExtension([1, 2, 3]), isNull);
    expect(audioExtension([]), isNull);
  });

  test('big covers ask for sharper pictures', () {
    expect(
      CachedArt.sharper('https://lh3.googleusercontent.com/abc=w544-h544-l90-rj'),
      'https://lh3.googleusercontent.com/abc=w1200-h1200-l90-rj',
    );
    expect(
      CachedArt.sharper('https://avatars.yandex.net/get-music-content/1/x/400x400'),
      'https://avatars.yandex.net/get-music-content/1/x/1000x1000',
    );
    expect(CachedArt.sharper('https://i1.sndcdn.com/a-t500x500.jpg'), 'https://i1.sndcdn.com/a-t500x500.jpg');
  });
}
