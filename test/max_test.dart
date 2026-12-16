import 'package:flutter_test/flutter_test.dart';
import 'package:muse/streaming.dart';
import 'package:muse/downloads.dart';
import 'package:muse/data.dart';

void main() {
  test('SoundCloud streams high quality while profiles still work', () {
    final data = {
      'id': 1,
      'title': 'T',
      'duration': 120000,
      'media': {
        'transcodings': [
          for (final v in [
            'mp3_0_1',
            'aac_96k',
            'aac_160k',
            'aac_256k',
            'aac_320k',
          ])
            {
              'preset': v,
              'snipped': v == 'aac_320k',
              'url': 'https://api-v2.soundcloud.com/tracks/1/$v',
              'format': {
                'protocol': v == 'aac_256k'
                    ? 'encrypted_hls'
                    : v.startsWith('mp3')
                    ? 'progressive'
                    : 'hls',
                'mime_type': v.startsWith('mp3') ? 'audio/mpeg' : 'audio/mp4',
              },
            },
        ],
      },
    };
    Track chosen(int? profile) => Streaming.selectSoundCloud(data, profile)!;
    expect(chosen(null).format, 'AAC · 160 кбит/с');
    expect(chosen(0).format, 'AAC · 96 кбит/с');
    expect(chosen(1).format, 'MP3');
    expect(chosen(2).endpoint, chosen(null).endpoint);
    expect(audioInfo(Track.fromJson(chosen(null).toJson())), (
      format: 'AAC · 160 кбит/с',
      provider: 'SoundCloud',
    ));
  });
  test('YouTube estimate requires duration and length', () {
    expect(
      youtubeDetails('https://example.org/?itag=251&dur=60&clen=1200000'),
      'Opus · ≈160 кбит/с',
    );
    expect(
      youtubeDetails('https://example.org/?itag=140&dur=0&clen=1200000'),
      'AAC',
    );
    expect(youtubeDetails('https://example.org/?itag=140'), 'AAC');
  });
  test('HLS variant selection independent of playlist order', () {
    const lines = [
      '#EXTM3U',
      '#EXT-X-STREAM-INF:BANDWIDTH=128000',
      'medium',
      '#EXT-X-STREAM-INF:BANDWIDTH=250000,AVERAGE-BANDWIDTH=96000',
      'low',
      '#EXT-X-STREAM-INF:BANDWIDTH=160000',
      'high',
    ];
    expect(hlsVariant(lines, 2), 'high');
    expect(hlsVariant(lines, 0), 'low');
    expect(hlsVariant(lines, 1), 'medium');
  });
}
