import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What kind of thing the music comes out of.
enum OutputKind { speaker, wired, usb, bluetooth, hdmi, airplay }

/// One place the phone can play to.
@immutable
class OutputDevice {
  const OutputDevice(this.id, this.type, this.kind, this.name);

  final int id;

  /// Android's AudioDeviceInfo type.
  final int type;
  final OutputKind kind;

  /// For Bluetooth the name the headphones give; for the speaker the phone's.
  final String name;

  /// How the device reads in the list.
  String get title => switch (kind) {
    OutputKind.speaker => 'Этот телефон',
    OutputKind.wired => 'Наушники по проводу',
    OutputKind.usb => name.isEmpty ? 'USB-аудио' : name,
    OutputKind.bluetooth => name.isEmpty ? 'Bluetooth' : name,
    OutputKind.hdmi => name.isEmpty ? 'HDMI' : name,
    OutputKind.airplay => name.isEmpty ? 'AirPlay' : name,
  };

  /// The second line under [title].
  String get detail => switch (kind) {
    OutputKind.speaker => name.isEmpty ? 'Динамик' : 'Динамик · $name',
    OutputKind.wired => 'Разъём 3,5 мм',
    OutputKind.usb => 'USB-C',
    OutputKind.bluetooth => 'Bluetooth',
    OutputKind.hdmi => 'HDMI',
    OutputKind.airplay => 'AirPlay',
  };

  @override
  bool operator ==(Object other) =>
      other is OutputDevice &&
      other.id == id &&
      other.kind == kind &&
      other.name == name;

  @override
  int get hashCode => Object.hash(id, kind, name);
}

/// Where Muse plays right now, and the switch between places. The phone
/// tells about headphones coming and going; the choice goes onto the
/// player's own audio, so the rest of the phone is left as it was.
class AudioOutput extends ChangeNotifier {
  AudioOutput._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') take(call.arguments);
    });
  }

  static final instance = AudioOutput._();
  static const _channel = MethodChannel('muse/output');

  List<OutputDevice> devices = const [];

  /// The device the music goes to; null until the phone has said.
  int? active;

  /// The listener's own pick; null while Android decides.
  int? chosen;

  /// The device being switched to, while the phone answers.
  int? pending;

  /// Android not answering at all: tests, or a phone too old for routing.
  bool unavailable = false;

  OutputDevice? get current => devices.where((d) => d.id == active).firstOrNull;

  /// Reads a list as the phone sends it.
  @visibleForTesting
  void take(Object? raw) {
    if (raw is! Map) return;
    final list = <OutputDevice>[
      for (final r in (raw['devices'] as List? ?? const []).whereType<Map>())
        if (OutputKind.values.asNameMap()[r['kind']] case final kind?)
          OutputDevice(
            (r['id'] as num).toInt(),
            (r['type'] as num?)?.toInt() ?? 0,
            kind,
            '${r['name'] ?? ''}'.trim(),
          ),
    ];
    // The speaker first, then what was plugged in, Bluetooth last: the
    // order people reach for them.
    list.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    var now = (raw['active'] as num?)?.toInt();
    if (now == null && raw['activeType'] is num) {
      final type = (raw['activeType'] as num).toInt();
      now = list.where((d) => d.type == type).firstOrNull?.id;
    }
    final changed =
        !listEquals(list, devices) ||
        now != active ||
        (raw['chosen'] as num?)?.toInt() != chosen ||
        pending != null;
    devices = list;
    active = now ?? (list.length == 1 ? list.first.id : active);
    chosen = (raw['chosen'] as num?)?.toInt();
    pending = null;
    unavailable = false;
    if (changed) notifyListeners();
  }

  Future<void> refresh() async {
    try {
      take(await _channel.invokeMethod<Object?>('list'));
    } catch (_) {
      if (!unavailable) {
        unavailable = true;
        notifyListeners();
      }
    }
  }

  /// Sends the music to [device]; null hands the choice back to Android.
  Future<void> choose(OutputDevice? device) async {
    pending = device?.id;
    if (device != null) active = device.id;
    notifyListeners();
    try {
      take(await _channel.invokeMethod<Object?>('choose', device?.id));
    } catch (_) {
      pending = null;
      await refresh();
    }
  }

  /// The phone's own switcher: casting and speakers Muse cannot see.
  Future<bool> system() async {
    try {
      return await _channel.invokeMethod<bool>('system') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Bluetooth settings, to pair something new.
  Future<void> pair() async {
    try {
      await _channel.invokeMethod<bool>('bluetooth');
    } catch (_) {}
  }
}
