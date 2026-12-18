import Flutter
import Foundation

/// muse/net: Muse's HTTP on the iPhone, through URLSession (lib/native_http.dart).
/// Requests come in as 'start'; the answer goes back on muse/net/events as
/// head, data pieces, done or error, each with the request's id.
final class NetChannel: NSObject, FlutterStreamHandler, URLSessionDataDelegate {
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?
  private var session: URLSession!
  private var tasks: [Int: URLSessionTask] = [:]
  private var ids: [Int: Int] = [:]  // task identifier → request id
  private var noRedirect: Set<Int> = []
  private let lock = NSLock()

  init(messenger: FlutterBinaryMessenger) {
    methods = FlutterMethodChannel(name: "muse/net", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "muse/net/events", binaryMessenger: messenger)
    super.init()
    let config = URLSessionConfiguration.default
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.urlCache = nil
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.waitsForConnectivity = false
    config.httpMaximumConnectionsPerHost = 8
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func send(_ event: [String: Any]) {
    DispatchQueue.main.async { [weak self] in self?.sink?(event) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      guard let a = call.arguments as? [String: Any], let id = a["id"] as? Int,
        let link = a["url"] as? String, let url = URL(string: link)
      else { return result(FlutterError(code: "args", message: "bad request", details: nil)) }
      var req = URLRequest(url: url)
      req.httpMethod = a["method"] as? String ?? "GET"
      req.timeoutInterval = a["timeout"] as? Double ?? 60
      req.httpShouldHandleCookies = false
      for (k, v) in a["headers"] as? [String: String] ?? [:] {
        // URLSession sets these itself; the body's gzip is undone for us.
        if ["content-length", "host", "connection"].contains(k.lowercased()) { continue }
        req.setValue(v, forHTTPHeaderField: k)
      }
      if let body = a["body"] as? FlutterStandardTypedData { req.httpBody = body.data }
      let task = session.dataTask(with: req)
      lock.lock()
      tasks[id] = task
      ids[task.taskIdentifier] = id
      if a["redirects"] as? Bool == false { noRedirect.insert(task.taskIdentifier) }
      lock.unlock()
      task.resume()
      result(nil)
    case "cancel":
      if let id = call.arguments as? Int {
        lock.lock()
        let task = tasks.removeValue(forKey: id)
        lock.unlock()
        task?.cancel()
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func id(_ task: URLSessionTask) -> Int? {
    lock.lock()
    defer { lock.unlock() }
    return ids[task.taskIdentifier]
  }

  private func forget(_ task: URLSessionTask) {
    lock.lock()
    if let id = ids.removeValue(forKey: task.taskIdentifier) { tasks.removeValue(forKey: id) }
    noRedirect.remove(task.taskIdentifier)
    lock.unlock()
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    guard let id = id(dataTask) else { return completionHandler(.cancel) }
    let http = response as? HTTPURLResponse
    var headers: [String: String] = [:]
    for (k, v) in http?.allHeaderFields ?? [:] { headers["\(k)"] = "\(v)" }
    send([
      "id": id, "type": "head", "status": http?.statusCode ?? 200,
      "reason": HTTPURLResponse.localizedString(forStatusCode: http?.statusCode ?? 200),
      "headers": headers, "length": response.expectedContentLength,
    ])
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard let id = id(dataTask) else { return }
    send(["id": id, "type": "data", "bytes": FlutterStandardTypedData(bytes: data)])
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    lock.lock()
    let stop = noRedirect.contains(task.taskIdentifier)
    lock.unlock()
    completionHandler(stop ? nil : request)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let id = id(task) else { return }
    forget(task)
    guard let error = error as NSError? else {
      send(["id": id, "type": "done"])
      return
    }
    let code: String
    switch error.code {
    case NSURLErrorTimedOut: code = "timeout"
    case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost,
      NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed:
      code = "offline"
    case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
      NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
      NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected:
      code = "tls"
    case NSURLErrorCancelled: code = "aborted"
    default: code = "http"
    }
    send(["id": id, "type": "error", "code": code, "message": "\(error.localizedDescription) (\(error.code))"])
  }
}
