import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/streaming.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android receives original HTTPS audio and retry stays on the same song',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const prefix = 'com.ryanheise.just_audio';
      final loads = <Map>[];
      final rates = <double>[];
      var temporary = false;
      final positions = <dynamic>[];
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.ryanheise.audio_session'),
        (c) async => null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('$prefix.methods'),
        (c) async {
          if (c.method == 'init') {
            final id = c.arguments['id'];
            for (final name in ['events', 'data']) {
              messenger.setMockMethodCallHandler(
                MethodChannel('$prefix.$name.$id'),
                (c) async => null,
              );
            }
            messenger.setMockMethodCallHandler(
              MethodChannel('$prefix.methods.$id'),
              (call) async {
                if (call.method == 'androidEqualizerGetParameters')
                  return {
                    'parameters': {
                      'minDecibels': -10.0,
                      'maxDecibels': 10.0,
                      'bands': [],
                    },
                  };
                if (call.method == 'setSpeed')
                  rates.add(call.arguments['speed'] as double);
                if (call.method == 'load') {
                  loads.add(call.arguments['audioSource'] as Map);
                  positions.add(call.arguments['initialPosition']);
                  if (temporary)
                    throw PlatformException(code: '2002', message: 'timed out');
                  throw PlatformException(code: '2004', message: 'HTTP 403');
                }
                return <String, dynamic>{};
              },
            );
          }
          return <String, dynamic>{};
        },
      );
      final tracks = [
        for (final hls in [false, true])
          Streaming.make(
            'k$hls',
            'T',
            'A',
            '',
            120,
            null,
            'https://example.org/${hls ? 'hls' : 'file'}',
            null,
            hls,
          ),
      ];
      final p = Player(tracks);
      for (final t in tracks) {
        await p.play(t);
        expect(loads, isNotEmpty, reason: p.failure);
        final source = loads.last['children'][0];
        expect(source['uri'], t.endpoint);
        expect(source['headers']['Accept-Encoding'], 'identity');
        expect(source['type'], t.hls ? 'hls' : 'progressive');
        expect(p.failed, true);
        expect(p.playing, false);
        expect(p.loading, false);
        expect(p.current.id, t.id);
      }
      // The failed load deactivates just_audio. The next platform player
      // must receive the speed selected while there is no active decoder.
      p.changeRate(2.0);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(loads.length, 2);
      temporary = true;
      var attempt = p.play(tracks.first, null, const Duration(seconds: 17));
      expect(p.waiting, isTrue);
      await attempt;
      expect(loads.length, 5);
      expect(rates.last, 2.0);
      expect(positions.skip(2), everyElement(17000000));
      expect(p.failed, isTrue);
      expect(p.waiting, isFalse);
      attempt = p.play(tracks.first);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(p.waiting, isTrue);
      p.toggle();
      expect(p.waiting, isFalse);
      await attempt;
      expect(loads.length, 6);
      expect(p.failed, isFalse);
      attempt = p.play(tracks.first);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      temporary = false;
      await p.play(tracks.last);
      await attempt;
      expect(loads.length, 8);
      expect(p.current, tracks.last);
      expect(p.rate, 2.0);
      p.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    },
  );
}
