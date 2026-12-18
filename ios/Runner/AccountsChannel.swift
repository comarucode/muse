import Flutter
import UIKit
import WebKit
import WidgetKit

/// muse/accounts: the app's folders and the sign-ins to Yandex, VK and
/// Spotify, done in a web page like on Android.
final class AccountsChannel: NSObject {
  static let desktopUA =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"

  private let channel: FlutterMethodChannel
  private let host: () -> UIViewController?
  private var login: LoginController?
  private var refresher: SpotifyRefresh?

  init(messenger: FlutterBinaryMessenger, host: @escaping () -> UIViewController?) {
    channel = FlutterMethodChannel(name: "muse/accounts", binaryMessenger: messenger)
    self.host = host
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
  }

  /// Muse's own data: Application Support, never shown in Files and kept
  /// in backups.
  static var filesDir: URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent("muse", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  /// The folder shared with the home screen widgets.
  static var deckDir: URL? {
    let group = Bundle.main.object(forInfoDictionaryKey: "MuseAppGroup") as? String ?? "group.dev.muse.muse"
    guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
      return nil
    }
    let dir = root.appendingPathComponent("deck", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "filesDir":
      result(AccountsChannel.filesDir.path)
    case "deckDir":
      result(AccountsChannel.deckDir?.path)
    case "deckActive":
      // Which Muse widgets sit on the home screen, by design number.
      if #available(iOS 14.0, *) {
        WidgetCenter.shared.getCurrentConfigurations { got in
          let kinds = (try? got.get())?.map(\.kind) ?? []
          let found = kinds.compactMap { kind -> Int? in
            guard kind.hasPrefix("MuseDeck") else { return nil }
            return Int(kind.dropFirst("MuseDeck".count))
          }
          DispatchQueue.main.async { result(Array(Set(found)).sorted()) }
        }
      } else {
        result([Int]())
      }
    case "deckReload":
      if #available(iOS 14.0, *) { WidgetCenter.shared.reloadAllTimelines() }
      result(nil)
    case "login":
      guard let provider = call.arguments as? String, let top = host() else { return result(nil) }
      login?.finish(nil)
      let controller = LoginController(provider: provider) { [weak self] got in
        self?.login = nil
        result(got)
      }
      login = controller
      let nav = UINavigationController(rootViewController: controller)
      nav.modalPresentationStyle = .pageSheet
      nav.presentationController?.delegate = controller
      top.present(nav, animated: true)
    case "spotifyToken":
      refresher?.end(nil)
      let r = SpotifyRefresh { [weak self] got in
        self?.refresher = nil
        result(got)
      }
      refresher = r
      r.start(in: host()?.view)
    case "logout":
      AccountsChannel.clearCookies(call.arguments as? String ?? "") { result(nil) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Removes only the provider's own cookies and site data.
  static func clearCookies(_ provider: String, done: @escaping () -> Void) {
    let roots: [String]
    switch provider {
    case "spotify": roots = ["spotify.com"]
    case "vk": roots = ["vk.com", "vk.ru"]
    default: roots = ["yandex.ru", "yandex.com"]
    }
    let store = WKWebsiteDataStore.default()
    store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
      let mine = records.filter { r in roots.contains { r.displayName == $0 || r.displayName.hasSuffix("." + $0) } }
      store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: mine) {
        let cookies = store.httpCookieStore
        cookies.getAllCookies { all in
          let gone = all.filter { c in
            let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
            return roots.contains { d == $0 || d.hasSuffix("." + $0) }
          }
          let group = DispatchGroup()
          for c in gone {
            group.enter()
            cookies.delete(c) { group.leave() }
          }
          group.notify(queue: .main) { done() }
        }
      }
    }
  }
}

/// Spotify's web player sends its token in request headers; a page script
/// passes them on, since WebKit does not let the app read requests.
enum SpotifySniff {
  static let script = """
    (function () {
      if (window.__museSniff) return; window.__museSniff = true;
      function tell(name, value) {
        try {
          if (typeof value !== 'string') return;
          var n = String(name).toLowerCase();
          if (n === 'authorization' || n === 'client-token') {
            window.webkit.messageHandlers.museHeaders.postMessage({ name: n, value: value });
          }
        } catch (e) {}
      }
      function look(headers) {
        if (!headers) return;
        try {
          if (typeof Headers !== 'undefined' && headers instanceof Headers) {
            headers.forEach(function (v, k) { tell(k, v); });
          } else if (Array.isArray(headers)) {
            headers.forEach(function (p) { tell(p[0], p[1]); });
          } else {
            Object.keys(headers).forEach(function (k) { tell(k, headers[k]); });
          }
        } catch (e) {}
      }
      var f = window.fetch;
      if (f) {
        window.fetch = function (input, init) {
          try {
            if (init && init.headers) look(init.headers);
            if (input && typeof input === 'object' && input.headers) look(input.headers);
          } catch (e) {}
          return f.apply(this, arguments);
        };
      }
      var set = XMLHttpRequest.prototype.setRequestHeader;
      XMLHttpRequest.prototype.setRequestHeader = function (k, v) {
        tell(k, v);
        return set.apply(this, arguments);
      };
    })();
    """

  /// Collects the bearer and the client token like the Android sniffer:
  /// both seen, or 2.5 s after the first bearer.
  final class Collector {
    private var bearer: String?
    private var client: String?
    private var sent = false
    private let done: ([String: String]) -> Void

    init(_ done: @escaping ([String: String]) -> Void) { self.done = done }

    func see(_ name: String, _ value: String) {
      if sent { return }
      if name == "authorization" {
        let token = value.hasPrefix("Bearer ") ? String(value.dropFirst(7)) : value
        guard token.count > 40, bearer == nil else { return }
        bearer = token
        if client != nil { return send() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.send() }
      } else if name == "client-token", !value.isEmpty {
        client = value
        if bearer != nil { send() }
      }
    }

    private func send() {
      guard !sent, let bearer else { return }
      sent = true
      done(["bearer": bearer, "client": client ?? ""])
    }
  }
}

final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
  weak var target: WKScriptMessageHandler?
  init(_ target: WKScriptMessageHandler) { self.target = target }
  func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
    target?.userContentController(c, didReceive: message)
  }
}

/// The sign-in page, as a sheet over Muse.
final class LoginController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler,
  UIAdaptivePresentationControllerDelegate
{
  private let provider: String
  private var done: (([String: String]?) -> Void)?
  private var web: WKWebView!
  private var onPlayer = false
  private lazy var collector = SpotifySniff.Collector { [weak self] got in self?.finish(got) }

  init(provider: String, done: @escaping ([String: String]?) -> Void) {
    self.provider = provider
    self.done = done
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  private var start: String {
    switch provider {
    case "vk":
      return
        "https://oauth.vk.com/authorize?client_id=2685278&scope=audio,offline&redirect_uri=https%3A%2F%2Foauth.vk.com%2Fblank.html&display=mobile&response_type=token&revoke=1"
    case "spotify":
      return "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"
    default:
      return "https://oauth.yandex.ru/authorize?response_type=token&client_id=23cabbbdc6cd418abb4b39c32c41195d"
    }
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    overrideUserInterfaceStyle = .dark
    title = provider == "vk" ? "VK" : provider == "spotify" ? "Spotify" : "Яндекс"
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .close, target: self, action: #selector(close))
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    if provider == "spotify" {
      config.userContentController.addUserScript(
        WKUserScript(source: SpotifySniff.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
      config.userContentController.add(WeakScriptHandler(self), name: "museHeaders")
    }
    web = WKWebView(frame: view.bounds, configuration: config)
    web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    web.navigationDelegate = self
    web.isOpaque = false
    web.backgroundColor = .black
    view.addSubview(web)
    web.load(URLRequest(url: URL(string: start)!))
  }

  @objc private func close() { finish(nil) }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    finish(nil)
  }

  func finish(_ got: [String: String]?) {
    guard let done else { return }
    self.done = nil
    web?.configuration.userContentController.removeScriptMessageHandler(forName: "museHeaders")
    web?.stopLoading()
    if presentingViewController != nil || navigationController?.presentingViewController != nil {
      (navigationController ?? self).dismiss(animated: true)
    }
    done(got)
  }

  func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let m = message.body as? [String: Any], let name = m["name"] as? String,
      let value = m["value"] as? String
    else { return }
    collector.see(name, value)
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    if let url = action.request.url, inspect(url) { return decisionHandler(.cancel) }
    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if let url = webView.url { _ = inspect(url) }
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    if let url = webView.url { _ = inspect(url) }
  }

  /// True when the page gave what we came for.
  private func inspect(_ url: URL) -> Bool {
    guard done != nil, url.scheme == "https", let host = url.host else { return false }
    let params = LoginController.fragment(url)
    switch provider {
    case "spotify":
      if !onPlayer && host == "open.spotify.com" {
        web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
          guard let self, !self.onPlayer,
            cookies.contains(where: { $0.name == "sp_dc" && $0.domain.hasSuffix("spotify.com") })
          else { return }
          // Signed in. The desktop web player makes the calls the token is read from.
          self.onPlayer = true
          self.web.customUserAgent = AccountsChannel.desktopUA
          self.web.load(URLRequest(url: URL(string: "https://open.spotify.com/")!))
        }
      }
      return false
    case "vk":
      guard host == "oauth.vk.com", url.path == "/blank.html" else { return false }
      if let token = params["access_token"], !token.isEmpty {
        finish(["token": token, "user": params["user_id"] ?? ""])
        return true
      }
      if params["error"] != nil {
        finish(["error": params["error_description"] ?? params["error"] ?? ""])
        return true
      }
      return false
    default:
      guard ["oauth.yandex.ru", "oauth.yandex.com", "music.yandex.ru"].contains(host) else { return false }
      if let token = params["access_token"], !token.isEmpty {
        finish(["token": token])
        return true
      }
      return false
    }
  }

  static func fragment(_ url: URL) -> [String: String] {
    guard let f = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment else {
      return [:]
    }
    var out: [String: String] = [:]
    for pair in f.split(separator: "&") {
      let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
      let key = kv[0]
      let value = kv.count > 1 ? (kv[1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? kv[1]) : ""
      out[key] = value
    }
    return out
  }
}

/// Loads the web player out of sight for a fresh Spotify token.
final class SpotifyRefresh: NSObject, WKScriptMessageHandler {
  private var done: (([String: String]?) -> Void)?
  private var web: WKWebView?
  private lazy var collector = SpotifySniff.Collector { [weak self] got in self?.end(got) }

  init(_ done: @escaping ([String: String]?) -> Void) { self.done = done }

  func start(in parent: UIView?) {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .default()
    config.userContentController.addUserScript(
      WKUserScript(source: SpotifySniff.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    config.userContentController.add(WeakScriptHandler(self), name: "museHeaders")
    let view = WKWebView(frame: CGRect(x: -2000, y: 0, width: 1280, height: 800), configuration: config)
    view.customUserAgent = AccountsChannel.desktopUA
    view.isHidden = true
    // Off screen but in a window, so the page's timers keep running.
    parent?.addSubview(view)
    web = view
    view.load(URLRequest(url: URL(string: "https://open.spotify.com/")!))
    DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.end(nil) }
  }

  func end(_ got: [String: String]?) {
    guard let done else { return }
    self.done = nil
    web?.configuration.userContentController.removeScriptMessageHandler(forName: "museHeaders")
    web?.stopLoading()
    web?.removeFromSuperview()
    web = nil
    done(got)
  }

  func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let m = message.body as? [String: Any], let name = m["name"] as? String,
      let value = m["value"] as? String
    else { return }
    collector.see(name, value)
  }
}
