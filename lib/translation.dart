import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lyrics.dart';
import 'store.dart';

typedef TranslateLines = Future<List<String>> Function(
  Lyrics lyrics,
  String target,
);

class LyricTranslation {
  static const languages = {
    'ru': 'Русский',
    'en': 'English',
    'uk': 'Українська',
    'es': 'Español',
    'de': 'Deutsch',
    'fr': 'Français',
  };
  static final _running = <String, Future<List<String>>>{};
  static final _recent = <String, List<String>>{};
  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6);

  // Key by actual line order: different recordings can have the same title.
  static Future<List<String>> translate(Lyrics lyrics, String target) {
    final text = lyrics.lines.map((l) => l.text.trim()).toList();
    final key = jsonEncode([target, ...text]);
    final hit = _recent[key];
    if (hit != null) return Future.value(hit);
    return _running.putIfAbsent(
      key,
      () => _load(key, text, target).whenComplete(() => _running.remove(key)),
    );
  }

  static Future<List<String>> _load(
    String key,
    List<String> lines,
    String target,
  ) async {
    // Bounded direct-mapped cache. Verify the complete key on a slot collision.
    var slot = 0;
    for (final c in key.codeUnits) {
      slot = (slot * 31 + c) % 64;
    }
    final name = 'translation_v1_$slot';
    final saved = await Store.read(name);
    final cached = saved is Map && saved['key'] == key ? saved['lines'] : null;
    final watch = Stopwatch()..start();
    int requests = 0;
    final result =
        cached is List &&
            cached.length == lines.length &&
            cached.every((e) => e is String)
        ? cached.cast<String>()
        : await batches(lines, (q) {
            if (++requests > 12 || watch.elapsed.inSeconds >= 32)
              throw TimeoutException('Translation unavailable');
            return _request(q, target);
          }).timeout(const Duration(seconds: 32));
    if (_recent.length >= 16) _recent.remove(_recent.keys.first);
    _recent[key] = result;
    if (cached == null)
      unawaited(Store.write(name, {'key': key, 'lines': result}));
    return result;
  }

  static Future<String> _request(String text, String language) async {
    final r = await _client.postUrl(
      Uri.https('translate.googleapis.com', '/translate_a/single'),
    );
    r.headers.set(
      'Content-Type',
      'application/x-www-form-urlencoded; charset=UTF-8',
    );
    r.write(
      Uri(
        queryParameters: {
          'client': 'gtx',
          'sl': 'auto',
          'tl': language,
          'dt': 't',
          'q': text,
        },
      ).query,
    );
    final res = await r.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      await res.listen(null).cancel();
      throw HttpException('Translation HTTP ${res.statusCode}');
    }
    final data = jsonDecode(
      await res
          .transform(utf8.decoder)
          .timeout(const Duration(seconds: 8))
          .join(),
    ) as List;
    return (data.first as List).map((part) => part[0] as String).join();
  }

  static Future<List<String>> batches(
    List<String> lines,
    Future<String> Function(String) send,
  ) async {
    final unique = lines
        .where(
          (s) => s.isNotEmpty && RegExp(r'\p{L}', unicode: true).hasMatch(s),
        )
        .toSet()
        .toList();
    final result = <String, String>{};
    var cursor = 0;
    while (cursor < unique.length) {
      final group = <String>[];
      var size = 0;
      while (cursor < unique.length &&
          size + unique[cursor].length + 1 <= 3000) {
        group.add(unique[cursor++]);
        size += group.last.length + 1;
      }
      if (group.isEmpty) throw const FormatException('Line too long');
      final reply = await send(group.join('\n'));
      final output = const LineSplitter().convert(reply.trim());
      // Never shift timing if a service merges lines. Retry smaller groups.
      if (output.length != group.length ||
          output.any((s) => s.trim().isEmpty)) {
        if (group.length == 1)
          throw const FormatException('Unexpected line count');
        final half = group.length ~/ 2;
        for (final part in [
          group.take(half).toList(),
          group.skip(half).toList(),
        ]) {
          final translated = await batches(part, send);
          result.addAll(Map.fromIterables(part, translated));
        }
      } else {
        for (final (i, s) in group.indexed) {
          final value = output[i].trim();
          result[s] = value.toLowerCase() == s.toLowerCase() ? '' : value;
        }
      }
    }
    return [for (final line in lines) result[line] ?? ''];
  }
}
