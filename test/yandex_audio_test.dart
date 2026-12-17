import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/accounts.dart';
import 'package:muse/store.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final asked = <({String url, Map<String, String> headers})>[];
  late Map<String, String Function(Map<String, String> headers)> answers;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('muse-ya-audio');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Store.channel,
      (call) async => dir.path,
    );
    await Store.write('accounts', {'yandex': 'tok'});
    await Accounts.instance.load();
  });

  setUp(() {
    asked.clear();
    Accounts.send = (url, {headers = const {}, body, contentType = ''}) async {
      asked.add((url: url, headers: headers));
      for (final MapEntry(:key, :value) in answers.entries) {
        if (url.contains(key)) return value(headers);
      }
      throw HttpException('HTTP 404 $url');
    };
  });

  String info(List<Map<String, Object?>> rows) => jsonEncode({'result': rows});
  const xml =
      '<download-info><host>s1.storage.yandex.net</host><path>/rmusic/U2FsdGVk/abc</path>'
      '<ts>0005f</ts><region>-1</region><s>e3b0c4</s></download-info>';
  final sign = md5
      .convert(utf8.encode('XGRlBW9FXlekgbPrRHuSiArmusic/U2FsdGVk/abce3b0c4'))
      .toString();

  test('an aac-only track plays through the aac route', () async {
    answers = {
      '/tracks/42/download-info': (_) => info([
        {
          'codec': 'aac',
          'bitrateInKbps': 64,
          'preview': false,
          'downloadInfoUrl': 'https://dl/he',
        },
        {
          'codec': 'aac',
          'bitrateInKbps': 192,
          'preview': false,
          'downloadInfoUrl': 'https://dl/aac',
        },
        {
          'codec': 'flac',
          'bitrateInKbps': 900,
          'preview': false,
          'downloadInfoUrl': 'https://dl/flac',
        },
      ]),
      'https://dl/aac': (_) => xml,
    };
    final url = await Accounts.instance.yandexUrl('42:7');
    expect(
      url,
      'https://s1.storage.yandex.net/get-aac/$sign/0005f/rmusic/U2FsdGVk/abc',
    );
    // The API is asked with the account's token, the track id alone.
    expect(asked.first.headers['Authorization'], 'OAuth tok');
  });

  test('a refused info address is asked again with the token', () async {
    answers = {
      '/tracks/42/download-info': (_) => info([
        {
          'codec': 'mp3',
          'bitrateInKbps': 320,
          'preview': false,
          'downloadInfoUrl': 'https://dl/mp3',
        },
        {
          'codec': 'mp3',
          'bitrateInKbps': 192,
          'preview': false,
          'downloadInfoUrl': 'https://dl/low',
        },
      ]),
      'https://dl/mp3': (h) => h.containsKey('Authorization')
          ? xml
          : throw const HttpException('HTTP 403'),
    };
    final url = await Accounts.instance.yandexUrl('42');
    expect(url, contains('/get-mp3/$sign/'));
    expect(asked.where((a) => a.url == 'https://dl/mp3'), hasLength(2));
  });

  test('when download-info fails, the signed file info is asked', () async {
    answers = {
      '/tracks/42/download-info': (_) => throw const HttpException('HTTP 403'),
      '/get-file-info': (_) => jsonEncode({
        'result': {
          'downloadInfo': {
            'url': 'https://strm/file.mp3',
            'codec': 'mp3',
            'transport': 'raw',
          },
        },
      }),
    };
    expect(await Accounts.instance.yandexUrl('42'), 'https://strm/file.mp3');
    final q = Uri.parse(asked.last.url).queryParameters;
    expect(q['trackId'], '42');
    expect(q['transports'], 'raw');
    expect(q['sign'], isNot(contains('=')));
    final expected = base64
        .encode(
          Hmac(
            sha256,
            utf8.encode('kzqU4XhfCaY6B6JTHODeq5'),
          ).convert(utf8.encode('${q['ts']}42nqmp3aacraw')).bytes,
        )
        .replaceAll('=', '');
    expect(q['sign'], expected);
    expect(
      asked.last.headers['X-Yandex-Music-Client'],
      startsWith('YandexMusicDesktop'),
    );
    expect(Accounts.instance.yandexProblem, isNull);
  });

  test('without Plus only the preview is offered, and refused', () async {
    answers = {
      '/tracks/42/download-info': (_) => info([
        {
          'codec': 'mp3',
          'bitrateInKbps': 128,
          'preview': true,
          'downloadInfoUrl': 'https://dl/p',
        },
      ]),
    };
    await expectLater(
      Accounts.instance.yandexUrl('42'),
      throwsA(predicate((e) => '$e'.contains('preview'))),
    );
    expect(asked.where((a) => a.url.contains('get-file-info')), isEmpty);
    expect(Accounts.instance.yandexProblem, contains('30 секунд'));
  });

  test(
    'both ways refused: the reason is kept for the sources screen',
    () async {
      answers = {
        '/tracks/42/download-info': (_) =>
            throw const HttpException('HTTP 451'),
        '/get-file-info': (_) => throw const HttpException('HTTP 403'),
      };
      await expectLater(
        Accounts.instance.yandexUrl('42'),
        throwsA(isA<HttpException>()),
      );
      expect(
        Accounts.instance.yandexProblem,
        allOf(contains('451'), contains('403')),
      );
    },
  );
}
