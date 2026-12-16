import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/motion.dart';
import 'package:muse/streaming.dart';

void main() {
  testWidgets('buffer ring leaves transport controls available', (t) async {
    var taps = 0;
    Widget button(bool busy) => MaterialApp(
      home: Scaffold(
        body: GestureDetector(
          onTap: () => taps++,
          child: PlayPauseIcon(playing: true, waiting: busy),
        ),
      ),
    );
    await t.pumpWidget(button(true));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await t.tap(find.byType(PlayPauseIcon));
    expect(taps, 1);
    await t.pumpWidget(button(false));
    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
  test('lookups share a request until the address is invalidated', () async {
    final t = Streaming.make(
      'sc1',
      'test',
      'demo',
      '',
      180,
      null,
      'https://example.org/media',
    );
    final a = Streaming.resolve(t);
    Streaming.prefetch(t);
    expect(identical(a, Streaming.resolve(t)), true);
    await a;
    Streaming.invalidate(t);
    final b = Streaming.resolve(t);
    expect(identical(a, b), false);
    await b;
  });
}
