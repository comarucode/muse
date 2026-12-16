import 'package:flutter_test/flutter_test.dart';
import 'package:muse/sound.dart';

void main() {
  test('presets shape the part of the range they promise', () {
    // The five bands of a typical phone equalizer.
    const bands = [60.0, 230.0, 910.0, 3600.0, 14000.0];
    expect(bands.map(Tone.flat.gain), everyElement(0));
    expect(Tone.bass.gain(60), greaterThan(Tone.bass.gain(3600)));
    expect(Tone.vocal.gain(3600), greaterThan(Tone.vocal.gain(60)));
    expect(Tone.soft.gain(14000), lessThan(0));
    for (final t in Tone.values) {
      expect(bands.map(t.gain), everyElement(inInclusiveRange(-6, 6)));
    }
  });
}
