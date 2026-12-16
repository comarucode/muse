import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse/streaming.dart';
import 'package:muse/taste.dart';

void main() {
  test('the wave opens with the chart or the favourites', () {
    t(int n) =>
        Streaming.make('w$n', 'Song $n', 'Band $n', '', 100, null, 'x:$n');
    final chart = [t(1), t(2), t(3)];
    final taste = Taste.instance;
    expect(taste.wave(const [], chart, Random(1)).toSet(), chart.toSet());
    expect(taste.wave([t(9)], chart, Random(1)).single.title, 'Song 9');
  });
}
