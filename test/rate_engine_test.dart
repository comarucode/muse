import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/streaming.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Active player sends all rates without reloading', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const prefix = 'com.ryanheise.just_audio';
    final loads = <Map>[];
    final rates = <double>[];
    final levels = <double>[];
    var started = false;
    final positions = <dynamic>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.audio_session'),
      (c) async => null,
    );
    messenger.setMockMethodCallHandler(const MethodChannel('$prefix.methods'), (
      c,
    ) async {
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
            if (call.method == 'setVolume')
              levels.add(call.arguments['volume'] as double);
            if (call.method == 'setSpeed')
              rates.add(call.arguments['speed'] as double);
            if (call.method == 'load') {
              loads.add(call.arguments['audioSource'] as Map);
              positions.add(call.arguments['initialPosition']);
              await messenger.handlePlatformMessage(
                '$prefix.events.$id',
                const StandardMethodCodec().encodeSuccessEnvelope({
                  'processingState': 3,
                  'updateTime': DateTime.now().millisecondsSinceEpoch,
                  'updatePosition': 0,
                  'bufferedPosition': 120000000,
                  'currentIndex': 0,
                  'duration': 120000000,
                }),
                null,
              );
              return {'duration': 120000000};
            }
            if (call.method == 'play') started = true;
            return <String, dynamic>{};
          },
        );
      }
      return <String, dynamic>{};
    });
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
    final p = Player(tracks)..restoreVolume(.34);
    await p.play(tracks.first).timeout(const Duration(seconds: 4));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(started, true);
    expect(levels.last, .34);
    p.setVolume(.45);
    p.sleep(after: const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(levels.last, inExclusiveRange(0, .45));
    p.holdSleep();
    await Future<void>.delayed(Duration.zero);
    expect(levels.last, .45);
    p.sleep();
    p.muteMusic();
    await Future<void>.delayed(Duration.zero);
    expect(levels.last, 0);
    p.muteMusic();
    await Future<void>.delayed(Duration.zero);
    expect(levels.last, .45);
    expect(levels.every((v) => v <= .45), true);

    for (final r in [.8, 1.0, 1.25, 1.5, 2.0]) {
      p.changeRate(r);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(rates.last, r);
    }
    expect(loads.length, 1);
    expect(p.playing, true);
    p.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
}
