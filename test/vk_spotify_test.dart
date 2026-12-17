import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/accounts.dart';
import 'package:muse/yandex_import.dart';

void main() {
  test('VK rows become tracks that play from VK', () {
    final t = Accounts.vkTrack({
      'id': 456239017,
      'owner_id': -2001,
      'title': ' Группа крови ',
      'artist': 'Кино',
      'duration': 285,
      'access_key': 'ab12',
      'url': 'https://cs1.vkuseraudio.net/s/v1/ac/x/index.m3u8',
      'album': {
        'thumb': {
          'photo_300': 'https://sun/300.jpg',
          'photo_600': 'https://sun/600.jpg',
        },
      },
    })!;
    expect(t.title, 'Группа крови');
    expect(t.artist, 'Кино');
    expect(t.endpoint, 'vk:-2001_456239017_ab12');
    expect(t.seconds, 285);
    expect(t.art, 'https://sun/600.jpg');
  });

  test('blocked and placeholder VK rows are skipped', () {
    expect(
      Accounts.vkTrack({
        'id': 1,
        'owner_id': 2,
        'title': 'x',
        'artist': 'y',
        'content_restricted': 1,
      }),
      isNull,
    );
    expect(
      Accounts.vkTrack({
        'id': 1,
        'owner_id': 2,
        'title': 'Аудио доступно на vk.com',
        'artist': '',
      }),
      isNull,
    );
    expect(Accounts.vkTrack({'id': 1, 'title': 'x'}), isNull);
  });

  test('VK HLS addresses turn into plain MP3 where the layout is known', () {
    expect(
      Accounts.vkMp3(
        'https://cs9-1v4.vkuseraudio.net/s/v1/acmp3/abcDEF/audios/'
        '1a2b3c4d/index.m3u8?extra=1',
      ),
      'https://cs9-1v4.vkuseraudio.net/s/v1/acmp3/audios/1a2b3c4d.mp3',
    );
    expect(
      Accounts.vkMp3(
        'https://psv4.vkuseraudio.net/c1234/u5678/p9/abcdef/x123/index.m3u8',
      ),
      isNotNull,
    );
    expect(Accounts.vkMp3('https://cs.vk/a.mp3'), isNull);
  });

  test('Spotify embed pages give their track list', () {
    final data = {
      'props': {
        'pageProps': {
          'state': {
            'data': {
              'entity': {
                'type': 'playlist',
                'name': 'Ночь',
                'title': 'Ночь',
                'coverArt': {
                  'sources': [
                    {'url': 'https://i.scdn.co/image/a'},
                  ],
                },
                'trackList': [
                  {
                    'uri': 'spotify:track:0VjIjW4GlUZAMYd2vXMi3b',
                    'title': 'Blinding Lights',
                    'subtitle': 'The\u00a0Weeknd',
                    'duration': 200040,
                    'entityType': 'track',
                  },
                  {
                    'uri': 'spotify:track:1',
                    'title': 'Under Pressure',
                    'subtitle': 'Queen, David Bowie',
                    'duration': 248000,
                  },
                  {
                    'uri': 'spotify:episode:2',
                    'title': 'Подкаст',
                    'subtitle': 'Кто-то',
                    'duration': 3600000,
                    'entityType': 'episode',
                  },
                ],
              },
            },
          },
        },
      },
    };
    final html =
        '<html><script id="__NEXT_DATA__" type="application/json">'
        '${jsonEncode(data)}</script></html>';
    final got = Accounts.spotifyEmbed(html);
    expect(got.cover, 'https://i.scdn.co/image/a');
    expect(got.tracks.map((t) => t.title), [
      'Blinding Lights',
      'Under Pressure',
    ]);
    expect(got.tracks.first.artist, 'The Weeknd');
    expect(got.tracks.first.seconds, 200);
    expect(got.tracks.last.artist, 'Queen, David Bowie');
    expect(got.tracks.first.endpoint, startsWith('sp:'));
  });

  test('Spotify links in all their forms', () {
    for (final (text, path, kind) in [
      (
        'Послушай https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc',
        'playlist/37i9dQZF1DXcBWIGoYBM5M',
        'Плейлист',
      ),
      (
        'https://open.spotify.com/intl-de/album/4yP0hdKOZPNshxUOjY0cZj',
        'album/4yP0hdKOZPNshxUOjY0cZj',
        'Альбом',
      ),
      (
        'https://open.spotify.com/embed/track/0VjIjW4GlUZAMYd2vXMi3b',
        'track/0VjIjW4GlUZAMYd2vXMi3b',
        'Трек',
      ),
      ('spotify:album:abc123', 'album/abc123', 'Альбом'),
    ]) {
      final l = YandexLink.parse(text)!;
      expect(l.service, Service.spotify, reason: text);
      expect(l.path, path, reason: text);
      expect(l.kind, kind, reason: text);
      expect(l.from, 'Spotify');
    }
  });

  test('VK playlist links in all their forms', () {
    for (final (text, path, kind) in [
      (
        'https://vk.com/music/playlist/-147845620_2914_8a8b9c0d1e',
        '-147845620_2914_8a8b9c0d1e',
        'Плейлист',
      ),
      (
        'https://vk.com/music/album/-2000214951_9214951_44a9c6a0d4e0b7c8e2',
        '-2000214951_9214951_44a9c6a0d4e0b7c8e2',
        'Альбом',
      ),
      (
        'https://vk.com/audios1?z=audio_playlist-147845620_2914%2Fabcdef12',
        '-147845620_2914_abcdef12',
        'Плейлист',
      ),
      (
        'https://m.vk.com/audio?act=audio_playlist1_5&access_hash=ff00',
        '1_5_ff00',
        'Плейлист',
      ),
      ('https://vk.com/music/playlist/1_7', '1_7_', 'Плейлист'),
    ]) {
      final l = YandexLink.parse(text);
      expect(l, isNotNull, reason: text);
      expect(l!.service, Service.vk, reason: text);
      expect(l.path, path, reason: text);
      expect(l.kind, kind, reason: text);
    }
    expect(YandexLink.parse('https://vk.com/id1'), isNull);
  });

  test('Yandex links are still Yandex', () {
    final l = YandexLink.parse('https://music.yandex.ru/album/123')!;
    expect(l.service, Service.yandex);
    expect(l.from, 'Яндекс Музыка');
    expect(const YandexLink.liked(Service.vk).path, 'liked');
  });
}
