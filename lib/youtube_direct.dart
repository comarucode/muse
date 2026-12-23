import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// The direct YouTube audio address without NewPipe: the same visionOS
/// client the Android build asks first (YouTubeStream.kt `quick`), in Dart,
/// for the iPhone. Only `audio/mp4` is taken there: AVPlayer cannot play
/// WebM/Opus.
class YouTubeDirect {
  YouTubeDirect._();

  static const ua =
      'com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS '
      '25_6_0 like Mac OS X; US)';

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..userAgent = ua;
  static final _random = Random.secure();
  static String? _visitor;
  static DateTime _visitorAt = DateTime(2000);

  static Map<String, Object?> _context([String? visitor]) => {
    'client': {
      'clientName': 'VISIONOS',
      'clientVersion': '1.02',
      'clientScreen': 'WATCH',
      'platform': 'MOBILE',
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice14,1',
      'osName': 'visionOS',
      'osVersion': '25.6.0.23O471',
      'hl': 'en-US',
      'gl': 'US',
      'utcOffsetMinutes': 0,
      'visitorData': ?visitor,
    },
    'request': {'internalExperimentFlags': <Object>[], 'useSsl': true},
    'user': {'lockedSafetyMode': false},
  };

  static String _pick(String alphabet, int n) => String.fromCharCodes([
    for (var i = 0; i < n; i++)
      alphabet.codeUnitAt(_random.nextInt(alphabet.length)),
  ]);

  static const _letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

  /// A content playback nonce, as the official clients make it.
  static String nonce() => _pick('$_letters-_', 16);

  static Future<Map<String, dynamic>> _post(String url, Object body) async {
    final req = await _client.postUrl(Uri.parse(url));
    req.headers
      ..set('User-Agent', ua)
      ..set('X-Goog-Api-Format-Version', '2')
      ..contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 15));
    final text = await res
        .timeout(const Duration(seconds: 5))
        .transform(utf8.decoder)
        .join();
    if (res.statusCode != 200) {
      throw HttpException('youtube ${res.statusCode}');
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  static Future<String>? _pendingVisitor;
  static Future<String> _visitorData() => _pendingVisitor ??= _loadVisitor()
      .timeout(const Duration(seconds: 5))
      .whenComplete(() {
        _pendingVisitor = null;
      });

  static Future<String> _loadVisitor() async {
    final v = _visitor;
    if (v != null && DateTime.now().difference(_visitorAt).inHours < 6) {
      return v;
    }
    final got = await _post(
      'https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false',
      {'context': _context()},
    );
    final data = (got['responseContext'] as Map?)?['visitorData'] as String?;
    if (data == null || data.isEmpty) {
      throw const HttpException('youtube: no visitor data');
    }
    _visitor = data;
    _visitorAt = DateTime.now();
    return data;
  }

  /// The address of an `audio/mp4` stream of [videoId]. Like the Android
  /// side, the id may start with `low:` or `mid:` for the quality setting.
  static Future<String> audio(String request) async {
    final low = request.startsWith('low:');
    final videoId = request.replaceFirst(RegExp(r'^(low|mid):'), '');
    final cpn = nonce();
    final answer = await _post(
      'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false'
      '&t=${_pick(_letters, 12)}&id=$videoId',
      {
        'context': _context(await _visitorData()),
        'videoId': videoId,
        'cpn': cpn,
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
    );
    return pickAudio(answer, videoId, cpn, lowest: low);
  }

  /// Reads the player answer; split out for tests.
  static String pickAudio(
    Map<String, dynamic> answer,
    String videoId,
    String cpn, {
    bool lowest = false,
  }) {
    final status = (answer['playabilityStatus'] as Map?)?['status'];
    if (status != 'OK') {
      _visitor = null;
      throw HttpException('youtube: playability $status');
    }
    // YouTube sometimes answers with a different video to unwanted clients.
    if ((answer['videoDetails'] as Map?)?['videoId'] != videoId) {
      throw const HttpException('youtube: answer is for another video');
    }
    final formats =
        ((answer['streamingData'] as Map?)?['adaptiveFormats'] as List? ??
                const [])
            .whereType<Map>()
            .where(
              (f) =>
                  '${f['mimeType'] ?? ''}'.startsWith('audio/mp4') &&
                  '${f['url'] ?? ''}'.isNotEmpty,
            )
            .toList();
    if (formats.isEmpty) {
      throw const HttpException('youtube: no direct audio address');
    }
    int rate(Map f) =>
        ((f['averageBitrate'] ?? f['bitrate'] ?? 0) as num).toInt();
    formats.sort((a, b) => rate(b).compareTo(rate(a)));
    if (lowest) return '${formats.last['url']}&cpn=$cpn';
    return '${formats.first['url']}&cpn=$cpn';
  }
}
