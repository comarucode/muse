import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'store.dart';

/// Ready-made tone settings.
enum Tone {
  flat('Как есть'),
  bass('Больше баса'),
  vocal('Голос вперёд'),
  bright('Ярче'),
  soft('Мягче, на ночь'),
  custom('Мой звук');

  const Tone(this.label);
  final String label;

  /// Decibels to add at a frequency in Hz.
  double gain(double hz) => switch (this) {
    flat || custom => 0,
    bass => hz < 120 ? 6 : (hz < 400 ? 3.5 : 0),
    vocal => hz < 150 ? -2.5 : (hz < 600 ? 0 : (hz < 5000 ? 4 : 0)),
    bright => hz < 1000 ? 0 : (hz < 5000 ? 2 : 5),
    soft => hz < 120 ? -4 : (hz < 3000 ? 0 : -5),
  };
}

/// The phone's own equalizer, applied to what Muse plays.
class Sound extends ChangeNotifier {
  Sound._();
  static final instance = Sound._();

  final equalizer = AndroidEqualizer();

  /// Only Android lets Muse change the sound of what it plays.
  bool get available => Platform.isAndroid;
  Tone tone = Tone.flat;

  static const hz = [60.0, 250.0, 1000.0, 4000.0, 12000.0];
  List<double>? _custom;
  bool get hasCustom => _custom != null;
  Timer? _save;
  Timer? _change;
  double gain(double f) {
    if (tone != Tone.custom || _custom == null) return tone.gain(f);
    if (f <= hz.first) return _custom!.first;
    for (int i = 1; i < hz.length; i++) {
      if (f <= hz[i]) {
        final k = math.log(f / hz[i - 1]) / math.log(hz[i] / hz[i - 1]);
        return _custom![i - 1] * (1 - k) + _custom![i] * k;
      }
    }
    return _custom!.last;
  }

  void adjust(int index, double value) {
    final v = (value.clamp(-6.0, 6.0) * 2).round() / 2;
    if (gain(hz[index]) == v) return;
    if (tone != Tone.custom || _custom == null) _custom = hz.map(gain).toList();
    tone = Tone.custom;
    _custom![index] = v;
    _change ??= Timer(const Duration(milliseconds: 40), () {
      _change = null;
      apply();
    });
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 200), () {
      Store.write('custom_eq', _custom);
      Store.write('tone', tone.name);
    });
    notifyListeners();
  }

  Future<void> load() async {
    final saved = await Store.read('custom_eq');
    if (saved is List &&
        saved.length == 5 &&
        saved.every((x) => x is num && x.isFinite)) {
      _custom = saved
          .cast<num>()
          .map((v) => v.toDouble().clamp(-6.0, 6.0))
          .toList();
    }
    tone = Tone.values.asNameMap()[await Store.read('tone')] ?? Tone.flat;
    if (tone == Tone.custom && !hasCustom) tone = Tone.flat;
  }

  void choose(Tone value) {
    tone = value;
    Store.write('tone', value.name);
    apply();
    notifyListeners();
  }

  /// Sets the bands. They exist only once a track has been loaded.
  Future<void> apply() async {
    // The iPhone's player has no equalizer to set (see Player._createAudio).
    if (!available) return;
    try {
      await equalizer.setEnabled(tone != Tone.flat);
      if (tone == Tone.flat) return;
      final p = await equalizer.parameters.timeout(const Duration(seconds: 5));
      for (final band in p.bands) {
        await band.setGain(
          gain(band.centerFrequency).clamp(p.minDecibels, p.maxDecibels),
        );
      }
    } catch (e) {
      debugPrint('muse: equalizer unavailable: $e');
    }
  }
}
