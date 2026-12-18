// Runs inside the real app on an iPhone simulator (GitHub Actions, workflow
// «iOS check»): the native channels, the network and both stream sources,
// with every step written to the log as CHECK lines.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:muse/data.dart';
import 'package:muse/native_http.dart';
import 'package:muse/store.dart';
import 'package:muse/streaming.dart';
import 'package:muse/youtube_direct.dart';

void report(String name, Object? result) =>
    // ignore: avoid_print
    print('CHECK $name: $result');

Future<void> step(String name, Future<Object?> Function() body) async {
  try {
    report(name, 'OK ${await body().timeout(const Duration(seconds: 40))}');
  } catch (e) {
    report(name, 'FAIL ${e.runtimeType}: $e');
  }
}

Future<String> head(String url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('Range', 'bytes=0-1023');
    final res = await req.close();
    await res.drain<void>();
    return 'HTTP ${res.statusCode}';
  } finally {
    client.close(force: true);
  }
}

Future<String> play(String url) async {
  final player = AudioPlayer();
  try {
    final d = await player.setUrl(url);
    return 'duration $d';
  } finally {
    await player.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iPhone check', (t) async {
    // Exactly as the app starts on an iPhone: URLSession for every request.
    HttpOverrides.global = NativeHttpOverrides();
    await t.runAsync(() async {
      report('http client', HttpClient().runtimeType);
      report(
        'platform',
        '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      );
      await step(
        'muse/accounts filesDir',
        () => Store.channel.invokeMethod<String>('filesDir'),
      );
      await step(
        'muse/accounts deckDir',
        () => Store.channel.invokeMethod<String>('deckDir'),
      );
      await step(
        'muse/share appIconCurrent',
        () =>
            const MethodChannel('muse/share')
                .invokeMethod<String>('appIconCurrent'),
      );
      await step(
        'muse/output list',
        () => const MethodChannel('muse/output').invokeMethod<Object>('list'),
      );
      await step(
        'muse/listen allowed',
        () =>
            const MethodChannel('muse/listen').invokeMethod<Object>('allowed'),
      );
      await step(
        'muse/open pending',
        () => const MethodChannel('muse/open').invokeMethod<Object>('pending'),
      );
      await step(
        'muse/shortcut pending',
        () =>
            const MethodChannel('muse/shortcut')
                .invokeMethod<Object>('pending'),
      );
      await step('store write/read', () async {
        await Store.write('ios_check', {'ok': true});
        return Store.read('ios_check');
      });

      for (final host in [
        'https://api-v2.soundcloud.com/',
        'https://soundcloud.com/',
        'https://www.youtube.com/',
        'https://youtubei.googleapis.com/',
      ]) {
        await step('tls $host', () => head(host));
      }

      await step('big download', () async {
        final c = HttpClient();
        final req = await c.getUrl(
          Uri.parse('https://speed.cloudflare.com/__down?bytes=3000000'),
        );
        final res = await req.close();
        var n = 0;
        await for (final piece in res) {
          n += piece.length;
        }
        return 'HTTP ${res.statusCode} · $n bytes';
      });
      await step('gzip json', () async {
        final c = HttpClient();
        final req = await c.getUrl(Uri.parse('https://httpbin.org/gzip'));
        final res = await req.close();
        final text = await res.transform(utf8.decoder).join();
        return 'HTTP ${res.statusCode} · ${jsonDecode(text)['gzipped']}';
      });

      // SoundCloud, the way the player does it.
      List<Track> found = const [];
      await step('soundcloud search', () async {
        found = await Streaming.soundcloudSearch('Жирнастия');
        return '${found.length} · ${found.take(3).map((t) => '${t.artist} – ${t.title} [${t.endpoint}]').join(' | ')}';
      });
      for (final track in found.where((t) => !t.locked).take(2)) {
        ResolvedAudio? got;
        await step('soundcloud resolve ${track.title}', () async {
          got = await Streaming.resolve(track);
          return '${got!.hls ? 'HLS' : 'file'} ${got!.url.split('?').first}';
        });
        if (got case final g?) {
          await step('soundcloud fetch ${track.title}', () => head(g.url));
          await step('soundcloud just_audio ${track.title}', () => play(g.url));
        }
      }

      // YouTube: the iPhone resolver directly and through the player path.
      String? yt;
      await step(
        'youtube direct',
        () async => yt = await YouTubeDirect.audio('mid:60ItHLz5WEA'),
      );
      if (yt case final u?) {
        await step('youtube fetch', () => head(u));
        await step('youtube just_audio', () => play(u));
      }
      await step('youtube search', () async {
        final r = await Streaming.youtubeSearch('Нету чувств');
        if (r.isEmpty) return 'nothing';
        final got = await Streaming.resolve(r.first);
        return '${r.first.title} → ${got.info.provider} ${got.url.split('?').first}';
      });
    });
  });
}
