import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// On the iPhone every `HttpClient()` in Muse (and in the packages it uses)
/// goes through URLSession, the system's own networking: the same trust
/// store, VPN and proxy handling as Safari on any iOS version. Dart's own
/// TLS stack disagreed with some iOS 15 phones.
class NativeHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => NativeHttpClient();
}

class _Net {
  static const methods = MethodChannel('muse/net');
  static const events = EventChannel('muse/net/events');
  static final _open = <int, _Response>{};
  static StreamSubscription<Object?>? _feed;
  static int _next = 1;

  static int id() => _next++;

  static void listen() {
    _feed ??= events.receiveBroadcastStream().listen((raw) {
      if (raw is! Map) return;
      final id = (raw['id'] as num).toInt();
      final r = _open[id];
      if (r == null) return;
      switch (raw['type']) {
        case 'head':
          r._head(raw);
        case 'data':
          r._data(raw['bytes'] as Uint8List);
        case 'done':
          _open.remove(id);
          r._done();
        case 'error':
          _open.remove(id);
          r._error(
            '${raw['message'] ?? 'network error'}',
            raw['code'] as String?,
          );
      }
    });
  }
}

class NativeHttpClient with _Rest implements HttpClient {
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);
  @override
  String? userAgent;
  @override
  bool autoUncompress = true;
  @override
  int? maxConnectionsPerHost;
  bool _closed = false;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (_closed) throw StateError('HttpClient is closed');
    return _Request(this, method.toUpperCase(), url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  Uri _uri(String host, int port, String path) {
    final q = path.indexOf('?');
    return Uri(
      scheme: port == 443 ? 'https' : 'http',
      host: host,
      port: port,
      path: q < 0 ? path : path.substring(0, q),
      query: q < 0 ? null : path.substring(q + 1),
    );
  }

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => openUrl(method, _uri(host, port, path));
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);

  @override
  void close({bool force = false}) => _closed = true;

  // Certificates are the system's business here.
  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) {}
  @override
  set findProxy(String Function(Uri url)? f) {}
}

class _Request with _Rest implements HttpClientRequest {
  _Request(this._client, this.method, this.uri) {
    if (_client.userAgent case final ua?) headers.set('user-agent', ua);
  }

  final NativeHttpClient _client;
  @override
  final String method;
  @override
  final Uri uri;
  @override
  final HttpHeaders headers = _Headers();
  final _body = BytesBuilder(copy: false);
  final _response = Completer<HttpClientResponse>();
  bool _sent = false;
  int? _id;

  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;
  @override
  bool bufferOutput = true;
  @override
  int contentLength = -1;
  @override
  Encoding encoding = utf8;
  @override
  final List<Cookie> cookies = [];

  @override
  void add(List<int> data) => _body.add(data);
  @override
  void write(Object? object) => _body.add(encoding.encode('$object'));
  @override
  void writeln([Object? object = '']) => write('$object\n');
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));
  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));
  @override
  Future<void> addStream(Stream<List<int>> stream) => stream.forEach(add);
  @override
  Future<void> flush() async {}

  @override
  Future<HttpClientResponse> get done => _response.future;

  @override
  Future<HttpClientResponse> close() {
    if (_sent) return _response.future;
    _sent = true;
    _Net.listen();
    final id = _id = _Net.id();
    final response = _Response(this, _response);
    _Net._open[id] = response;
    final h = <String, String>{};
    headers.forEach((name, values) => h[name] = values.join(', '));
    if (cookies.isNotEmpty) {
      h['cookie'] = cookies.map((c) => '${c.name}=${c.value}').join('; ');
    }
    final body = _body.takeBytes();
    _Net.methods
        .invokeMethod<void>('start', {
          'id': id,
          'method': method,
          'url': uri.toString(),
          'headers': h,
          'body': body.isEmpty ? null : body,
          'timeout':
              (_client.connectionTimeout ?? const Duration(seconds: 60))
                  .inMilliseconds /
              1000,
          'redirects': followRedirects,
        })
        .catchError((Object e) {
          _Net._open.remove(id);
          response._error('$e', null);
        });
    return _response.future;
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    if (_id case final id?) {
      _Net.methods.invokeMethod<void>('cancel', id).catchError((_) {});
      _Net._open.remove(id)?._error('${exception ?? 'aborted'}', 'aborted');
    } else if (!_response.isCompleted) {
      _response.completeError(exception ?? const HttpException('aborted'));
    }
  }

  @override
  HttpConnectionInfo? get connectionInfo => null;
}

class _Response extends Stream<List<int>>
    with _Rest
    implements HttpClientResponse {
  _Response(this._request, this._ready);

  final _Request _request;
  final Completer<HttpClientResponse> _ready;
  final _stream = StreamController<List<int>>();

  @override
  int statusCode = 0;
  @override
  String reasonPhrase = '';
  @override
  final HttpHeaders headers = _Headers();
  @override
  int contentLength = -1;
  @override
  bool persistentConnection = true;
  @override
  final List<RedirectInfo> redirects = const [];
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  bool get isRedirect => statusCode >= 300 && statusCode < 400;
  @override
  List<Cookie> get cookies => [
    for (final v in headers['set-cookie'] ?? const <String>[])
      try_(() => Cookie.fromSetCookieValue(v)),
  ].whereType<Cookie>().toList();

  static Cookie? try_(Cookie Function() f) {
    try {
      return f();
    } catch (_) {
      return null;
    }
  }

  void _head(Map raw) {
    statusCode = (raw['status'] as num).toInt();
    reasonPhrase = '${raw['reason'] ?? ''}';
    final h = raw['headers'];
    if (h is Map) {
      h.forEach((k, v) {
        final name = '$k'.toLowerCase();
        // URLSession has already unpacked gzip/br: the body is plain.
        if (name == 'content-encoding' || name == 'content-length') return;
        headers.add(name, '$v');
      });
    }
    final length = (raw['length'] as num?)?.toInt() ?? -1;
    final encoded =
        h is Map && h.keys.any((k) => '$k'.toLowerCase() == 'content-encoding');
    contentLength = encoded ? -1 : length;
    if (contentLength >= 0) headers.set('content-length', '$contentLength');
    if (!_ready.isCompleted) _ready.complete(this);
  }

  void _data(Uint8List bytes) => _stream.add(bytes);

  void _done() {
    if (!_ready.isCompleted) _ready.complete(this);
    _stream.close();
  }

  void _error(String message, String? code) {
    final e = code == 'tls'
        ? HandshakeException(message)
        : code == 'timeout'
        ? SocketException('timed out: $message')
        : code == 'offline'
        ? SocketException(message)
        : HttpException(message, uri: _request.uri);
    if (!_ready.isCompleted) {
      _ready.completeError(e);
    } else {
      _stream.addError(e);
    }
    _stream.close();
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _stream.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) => throw UnsupportedError('redirects are followed by the system');

  @override
  Future<Socket> detachSocket() =>
      throw UnsupportedError('no socket behind URLSession');

  @override
  X509Certificate? get certificate => null;
  @override
  HttpConnectionInfo? get connectionInfo => null;
}

class _Headers with _Rest implements HttpHeaders {
  final _map = <String, List<String>>{};

  @override
  List<String>? operator [](String name) => _map[name.toLowerCase()];
  @override
  String? value(String name) {
    final v = _map[name.toLowerCase()];
    if (v == null || v.isEmpty) return null;
    return v.join(', ');
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) =>
      (_map[name.toLowerCase()] ??= []).add('$value');
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      _map[name.toLowerCase()] = ['$value'];
  @override
  void remove(String name, Object value) =>
      _map[name.toLowerCase()]?.remove('$value');
  @override
  void removeAll(String name) => _map.remove(name.toLowerCase());
  @override
  void clear() => _map.clear();
  @override
  void forEach(void Function(String name, List<String> values) action) =>
      _map.forEach(action);
  @override
  void noFolding(String name) {}

  @override
  ContentType? get contentType {
    final v = value('content-type');
    return v == null ? null : ContentType.parse(v);
  }

  @override
  set contentType(ContentType? t) =>
      t == null ? removeAll('content-type') : set('content-type', '$t');

  @override
  int get contentLength => int.tryParse(value('content-length') ?? '') ?? -1;
  @override
  set contentLength(int n) =>
      n < 0 ? removeAll('content-length') : set('content-length', '$n');

  @override
  String? get host => value('host');
  @override
  set host(String? h) => h == null ? removeAll('host') : set('host', h);
  @override
  bool chunkedTransferEncoding = false;
  @override
  bool persistentConnection = true;
}

/// Members Muse never touches answer with a clear error instead of silence.
mixin _Rest {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'native http: ${invocation.memberName} is not supported',
  );
}
