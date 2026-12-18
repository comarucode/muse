import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'recognize.dart';

/// Where «Что играет» is.
enum Hearing {
  idle,

  /// Android is asking about the microphone.
  asking,
  listening,
  found,

  /// Heard, but no song Shazam knows: or too quiet.
  nothing,

  /// The microphone is not allowed; [never] when Android stops asking.
  denied,
  never,

  /// Another app holds the microphone.
  busy,

  /// Shazam did not answer at all.
  offline,
}

/// One go at «Что играет»: the microphone, the print, the questions to
/// Shazam at 3, 6, 9 and 12 seconds, and the answer.
class Listening extends ChangeNotifier {
  Listening({MethodChannel? channel, this.lookup = Recognizer.lookup})
    : _channel = channel ?? const MethodChannel('muse/listen') {
    _channel.setMethodCallHandler(_call);
  }

  final MethodChannel _channel;
  final Future<Heard?> Function(SoundPrint) lookup;

  static const marks = [3, 6, 9, 12];
  static const limit = 15;

  Hearing state = Hearing.idle;
  Heard? heard;

  /// The microphone's loudness, 0..1, smoothed.
  double level = 0;

  /// When the music began to be heard: the song's own clock runs from here.
  DateTime? began;
  SoundPrint _print = SoundPrint();
  int _asked = 0, _token = 0;
  bool _waiting = false, _failed = false, _answered = false;

  double get seconds => _print.samples / SoundPrint.rate;

  /// Where in the song the music is now, by Shazam's offset.
  Duration get songNow {
    final h = heard, b = began;
    if (h == null || b == null) return Duration.zero;
    return Duration(milliseconds: (h.offset * 1000).round()) +
        DateTime.now().difference(b);
  }

  Future<void> start() async {
    await stop();
    final token = ++_token;
    _print = SoundPrint();
    _asked = 0;
    _waiting = _failed = _answered = false;
    heard = null;
    level = 0;
    began = null;
    _set(Hearing.asking);
    String? allowed;
    try {
      allowed = await _channel.invokeMethod<String>('ask');
    } catch (_) {
      allowed = 'no';
    }
    if (token != _token) return;
    if (allowed != 'yes') {
      _set(allowed == 'never' ? Hearing.never : Hearing.denied);
      return;
    }
    String? started;
    try {
      started = await _channel.invokeMethod<String>('start');
    } catch (_) {
      started = 'busy';
    }
    if (token != _token) return;
    if (started != 'ok') {
      _set(started == 'denied' ? Hearing.denied : Hearing.busy);
      return;
    }
    began = DateTime.now();
    _set(Hearing.listening);
  }

  /// The system page with the app's permissions.
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod('settings');
    } catch (_) {}
  }

  Future<void> stop() async {
    _token++;
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
    if (state == Hearing.listening || state == Hearing.asking) {
      _set(Hearing.idle);
    }
  }

  Future<Object?> _call(MethodCall call) async {
    if (call.method != 'heard' || state != Hearing.listening) return null;
    final m = call.arguments as Map;
    final pcm = m['pcm'] as Uint8List;
    take(
      Int16List.view(pcm.buffer, pcm.offsetInBytes, pcm.lengthInBytes ~/ 2),
      (m['level'] as num?)?.toDouble() ?? 0,
    );
    return null;
  }

  /// One piece from the microphone.
  @visibleForTesting
  void take(List<int> pcm, double loud) {
    if (state != Hearing.listening) return;
    _print.feed(pcm);
    level = level * .55 + loud * .45;
    final s = seconds;
    if (!_waiting && _asked < marks.length && s >= marks[_asked]) {
      _asked++;
      unawaited(_ask(_token));
    } else if (!_waiting && _asked >= marks.length && s >= limit) {
      _end();
    }
    notifyListeners();
  }

  Future<void> _ask(int token) async {
    // Silence makes no peaks: nothing to ask about yet.
    if (_print.found < 30) return;
    _waiting = true;
    try {
      final h = await lookup(_print);
      if (token != _token) return;
      _answered = true;
      if (h != null) {
        heard = h;
        Recognizer.instance.remember(h);
        await _channel.invokeMethod('stop').catchError((_) => null);
        _set(Hearing.found);
        return;
      }
    } catch (e) {
      debugPrint('muse: shazam: $e');
      _failed = true;
    } finally {
      _waiting = false;
    }
    if (token == _token && _asked >= marks.length && seconds >= limit) _end();
  }

  void _end() {
    if (state != Hearing.listening) return;
    _token++;
    unawaited(_channel.invokeMethod('stop').catchError((_) => null));
    _set(_failed && !_answered ? Hearing.offline : Hearing.nothing);
  }

  void _set(Hearing s) {
    state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _token++;
    unawaited(_channel.invokeMethod('stop').catchError((_) => null));
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
