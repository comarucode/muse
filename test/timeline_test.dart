import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/player.dart';
import 'package:muse/streaming.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'unknown length preserves position until decoder reports duration',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const prefix = 'com.ryanheise.just_audio';
      late String events;
      final seeks = <int>[];
      Future<void> emit(int sec, int? duration) async {
        await messenger.handlePlatformMessage(
          events,
          const StandardMethodCodec().encodeSuccessEnvelope({
            'processingState': 3,
            'updateTime': DateTime.now().millisecondsSinceEpoch,
            'updatePosition': sec * 1000000,
            'bufferedPosition': 50000000,
            'duration': duration == null ? null : duration * 1000000,
            'currentIndex': 0,
          }),
          null,
        );
      }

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

                if (call.method == 'load') {
                  events = '$prefix.events.$id';
                  await emit(0, null);
                  return {'duration': null};
                }
                if (call.method == 'seek')
                  seeks.add(call.arguments['position'] as int);
                return <String, dynamic>{};
              },
            );
          }
          return <String, dynamic>{};
        },
      );

      final t = Streaming.make(
        'yt:a',
        'Море',
        'DAKOOKA',
        '',
        0,
        null,
        'https://example.org/file',
      );
      final p = Player([t]);
      addTearDown(p.dispose);
      await p.play(t);
      expect(p.failed, false, reason: p.failure);
      Future<void> tick(int seconds, int? total) async {
        await emit(seconds, total);
        await Future<void>.delayed(const Duration(milliseconds: 45));
      }

      await tick(19, null);
      expect(p.position.inSeconds, 19);
      expect(p.canSeek, false);
      expect(p.progress, 0);
      p.seek(.5);
      expect(seeks, isEmpty);
      await tick(21, 0);
      expect(p.position.inSeconds, 21);
      await tick(24, 120);
      expect(p.duration.inSeconds, 120);
      expect(p.progress, closeTo(.2, .01));
      p.seek(.5);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(seeks.last, 60000000);
    },
  );
  test('duration can come from artist row text', () {
    expect(
      MusicEntry.rowSeconds({
        'flexColumns': [
          {},
          {
            'musicResponsiveListItemFlexColumnRenderer': {
              'text': {'simpleText': 'Artist • Album • 3:46'},
            },
          },
        ],
      }),
      226,
    );
    expect(MusicEntry.rowSeconds({}), 0);
  });
}
