import 'package:flutter_test/flutter_test.dart';
import 'package:muse/streaming.dart';
import 'package:muse/data.dart';

void main() {
  test('Read real FLAC STREAMINFO split across packets', () async {
    expect(
      await ArchiveAudio.inspect(
        Stream.fromIterable([
          [102, 76, 97, 67, 0, 0, 0, 34],
          [
            18,
            0,
            18,
            0,
            0,
            4,
            181,
            0,
            4,
            181,
            10,
            196,
            64,
            240,
            0,
            0,
            17,
            58,
            151,
            10,
            134,
            2,
            234,
            202,
            159,
            221,
            229,
            152,
            48,
            126,
            167,
            135,
            103,
            75,
          ],
        ]),
      ),
      (bits: 16, hz: 44100),
    );
    expect(
      await ArchiveAudio.inspect(
        Stream.fromIterable([
          [102, 76, 97, 67, 0, 0, 0, 34],
          [
            32,
            0,
            32,
            0,
            0,
            5,
            255,
            0,
            32,
            84,
            23,
            112,
            1,
            112,
            0,
            0,
            37,
            128,
            143,
            61,
            24,
            247,
            78,
            175,
            146,
            243,
            85,
            197,
            61,
            243,
            166,
            113,
            166,
            176,
          ],
        ]),
      ),
      (bits: 24, hz: 96000),
    );
    await expectLater(
      ArchiveAudio.inspect(Stream.value(List.filled(42, 0))),
      throwsFormatException,
    );
    await expectLater(
      ArchiveAudio.inspect(Stream.value([102, 76, 97, 67])),
      throwsFormatException,
    );
  });
  test('Archive search tolerates a failed album and skips private or lossy files', () async {
    final tracks = await ArchiveAudio.search(
      'музыка',
      fetch: (url) async {
        if (url.contains('advancedsearch'))
          return '{"response":{"docs":[{"identifier":"a"},{"identifier":"b"}]}}';
        if (url.endsWith('/a')) throw Exception();
        return '{"metadata":{"creator":"Автор"},"files":[{"name":"01 Тест.flac","length":"3:05"},{"name":"1.mp3"},{"name":"2.flac","private":"true"}]}';
      },
    );
    final t = Track.fromJson(tracks.single.toJson());
    expect(t.artist, 'Автор');
    expect(t.seconds, 185);
    expect(ArchiveAudio.owns(t), true);
    expect(Uri.parse(t.endpoint!).pathSegments.last, '01 Тест.flac');
  });
}
