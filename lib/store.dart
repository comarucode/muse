import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Small JSON files in the app's private storage.
class Store {
  static const channel = MethodChannel('muse/accounts');
  static String? _dir;

  static Future<File> _file(String name) async {
    _dir ??= await channel.invokeMethod<String>('filesDir');
    return File('$_dir/$name.json');
  }

  static Future<Object?> read(String name) async {
    File? f;
    try {
      f = await _file(name);
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } on FormatException catch (e) {
      // Set the damaged file aside, so the next write does not destroy what
      // could still be recovered from it.
      debugPrint('muse: $name is damaged: $e');
      try {
        await f?.rename('${f.path}.bad');
      } catch (_) {}
      return null;
    } catch (e) {
      debugPrint('muse: cannot read $name: $e');
      return null;
    }
  }

  static Future<void> _last = Future.value();

  /// Writes are queued, and go through a temporary file so that a killed app
  /// never leaves half a document behind.
  static Future<void> write(String name, Object? value) {
    final text = jsonEncode(value);
    return _last = _last.then((_) async {
      try {
        final f = await _file(name);
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        await tmp.rename(f.path);
      } catch (e) {
        debugPrint('muse: cannot write $name: $e');
      }
    });
  }
}
