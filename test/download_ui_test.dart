import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/downloads.dart';
import 'package:muse/data.dart';
import 'package:muse/cover.dart';
import 'package:muse/screens/download_ui.dart';

void main() {
  final d = Downloads.instance;
  final tracks = [
    for (int i = 1; i <= 2; i++)
      Track(
        i,
        'Song $i',
        'Artist',
        'Music',
        60,
        CoverStyle.values.first,
        endpoint: 'https://example.org/$i',
      ),
  ];
  tearDown(() {
    d.saved.clear();
    d.queue.clear();
    d.active = null;
    d.progress = 0;
  });
  testWidgets('playlist keeps a determinate ring through track boundaries', (
    tester,
  ) async {
    d.queue.addEntries(tracks.map((t) => MapEntry(t.id, t)));
    d.active = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: DownloadButton(tracks, batch: true)),
        ),
      ),
    );
    double value() => tester
        .widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        )
        .value!;
    expect(value(), 0);
    final size = tester.getSize(find.byType(DownloadButton));
    d.progress = .8;
    d.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(value(), inExclusiveRange(0, .4));
    await tester.pumpAndSettle();
    expect(value(), closeTo(.4, .001));
    d.queue.remove(1);
    d.saved[1] = tracks.first;
    d.active = 2;
    d.progress = 0;
    d.notifyListeners();
    await tester.pump();
    expect(value(), closeTo(.4, .001));
    await tester.pumpAndSettle();
    expect(value(), closeTo(.5, .001));
    d.queue.clear();
    d.saved[2] = tracks.last;
    d.active = null;
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Скачано'), findsOneWidget);
    expect(tester.getSize(find.byType(DownloadButton)), size);
  });
  testWidgets('remove menu opens above button and cancels without deleting', (
    tester,
  ) async {
    d.saved[1] = tracks.first;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomRight,
            child: DownloadButton([tracks.first]),
          ),
        ),
      ),
    );
    final button = find.byType(DownloadButton);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final cancel = find.text('Отмена');
    final partial = tester.getCenter(cancel);
    await tester.pumpAndSettle();
    expect(tester.getCenter(cancel).dy, lessThan(partial.dy));
    expect(tester.getCenter(cancel).dy, lessThan(tester.getTopLeft(button).dy));
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(cancel, findsNothing);
    expect(d.saved.length, 1);
  });
}
