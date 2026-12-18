import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/youtube_direct.dart';

void main() {
  Map<String, dynamic> answer({
    String status = 'OK',
    String id = 'abc',
    List<Map<String, Object>> formats = const [],
  }) => {
    'playabilityStatus': {'status': status},
    'videoDetails': {'videoId': id},
    'streamingData': {'adaptiveFormats': formats},
  };

  test('iPhone takes the richest audio/mp4, never WebM', () {
    final url = YouTubeDirect.pickAudio(
      answer(
        formats: [
          {
            'mimeType': 'audio/mp4; codecs="mp4a.40.5"',
            'averageBitrate': 48000,
            'url': 'https://g/139',
          },
          {
            'mimeType': 'audio/webm; codecs="opus"',
            'averageBitrate': 160000,
            'url': 'https://g/251',
          },
          {
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'averageBitrate': 129000,
            'url': 'https://g/140',
          },
          {
            'mimeType': 'video/mp4',
            'averageBitrate': 900000,
            'url': 'https://g/137',
          },
        ],
      ),
      'abc',
      'NONCE',
    );
    expect(url, 'https://g/140&cpn=NONCE');
  });

  test('refusals and wrong videos are errors', () {
    expect(
      () => YouTubeDirect.pickAudio(answer(status: 'UNPLAYABLE'), 'abc', 'n'),
      throwsA(isA<HttpException>()),
    );
    expect(
      () => YouTubeDirect.pickAudio(
        answer(
          id: 'other',
          formats: [
            {'mimeType': 'audio/mp4', 'url': 'https://g/140'},
          ],
        ),
        'abc',
        'n',
      ),
      throwsA(isA<HttpException>()),
    );
    expect(
      () => YouTubeDirect.pickAudio(
        answer(
          formats: [
            {'mimeType': 'audio/mp4', 'signatureCipher': 's=x'},
          ],
        ),
        'abc',
        'n',
      ),
      throwsA(isA<HttpException>()),
    );
  });

  test('a playback nonce is 16 characters of the URL-safe alphabet', () {
    final n = YouTubeDirect.nonce();
    expect(n, matches(RegExp(r'^[A-Za-z0-9_-]{16}$')));
  });
}
