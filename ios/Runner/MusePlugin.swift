import Flutter
import UIKit

/// Everything Muse asks of the phone on iOS, behind the same channels the
/// Android build answers: muse/share, muse/accounts, muse/listen,
/// muse/output, muse/shortcut, muse/open.
final class MusePlugin: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  static let recognizeType = "dev.muse.muse.RECOGNIZE"

  private static var shared: MusePlugin?

  private weak var registrar: FlutterPluginRegistrar?
  private var share: ShareChannel?
  private var accounts: AccountsChannel?
  private var listen: ListenChannel?
  private var output: OutputChannel?
  private var net: NetChannel?
  private var shortcut: FlutterMethodChannel?
  private var opener: FlutterMethodChannel?

  /// «Что играет» asked from the home screen before Dart was listening.
  private var recognizePending = false
  /// A playlist file another app handed over, read and waiting for Dart.
  private var opened: Any?

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = MusePlugin()
    plugin.registrar = registrar
    shared = plugin
    let messenger = registrar.messenger()
    let host = { [weak registrar] () -> UIViewController? in
      MusePlugin.top(registrar?.viewController)
    }
    plugin.share = ShareChannel(messenger: messenger, host: host)
    plugin.accounts = AccountsChannel(messenger: messenger, host: host)
    plugin.listen = ListenChannel(messenger: messenger)
    plugin.output = OutputChannel(messenger: messenger, host: host)
    plugin.net = NetChannel(messenger: messenger)

    let shortcut = FlutterMethodChannel(name: "muse/shortcut", binaryMessenger: messenger)
    shortcut.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin else { return result(false) }
      if call.method == "pending" {
        let was = plugin.recognizePending
        plugin.recognizePending = false
        result(was)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    plugin.shortcut = shortcut

    let opener = FlutterMethodChannel(name: "muse/open", binaryMessenger: messenger)
    opener.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin else { return result(nil) }
      if call.method == "pending" {
        let got = plugin.opened
        plugin.opened = nil
        result(got)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    plugin.opener = opener

    DeviceStatus.shared.start()
    registrar.addApplicationDelegate(plugin)
    registrar.addSceneDelegate(plugin)
  }

  // MARK: - Scenes

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let options = connectionOptions else { return false }
    if let item = options.shortcutItem, item.type == MusePlugin.recognizeType {
      recognizePending = true
    }
    if let url = options.urlContexts.first?.url { take(url) }
    return false
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    guard let url = URLContexts.first?.url else { return false }
    take(url)
    return true
  }

  func windowScene(
    _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    guard shortcutItem.type == MusePlugin.recognizeType else { return false }
    recognize()
    completionHandler(true)
    return true
  }

  // MARK: - Application (older launches without scenes)

  func application(
    _ application: UIApplication, open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    take(url)
    return true
  }

  func application(
    _ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    guard shortcutItem.type == MusePlugin.recognizeType else { return false }
    recognize()
    completionHandler(true)
    return true
  }

  private func recognize() {
    recognizePending = true
    shortcut?.invokeMethod("recognize", arguments: nil)
  }

  /// muse://recognize from the widget, or a playlist file from Files,
  /// Telegram, Mail…
  private func take(_ url: URL) {
    if url.scheme == "muse" {
      if url.host == "recognize" { recognize() }
      // A widget button on iOS 15–16: the command comes through Muse itself.
      if url.host == "deck", let key = url.pathComponents.last, ["p", "b", "n", "l", "s", "r"].contains(key),
        let dir = AccountsChannel.deckDir
      {
        let stamp = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        try? Data().write(to: dir.appendingPathComponent("cmd\(stamp)\(key)"))
      }
      return
    }
    guard url.isFileURL else { return }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let got = PlaylistFiles.read(url)
      DispatchQueue.main.async {
        self?.opened = got
        self?.opener?.invokeMethod("ready", arguments: nil)
      }
    }
  }

  // MARK: - Helpers

  static func top(_ base: UIViewController?) -> UIViewController? {
    var root = base
    if root == nil {
      root = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.windows.first(where: { $0.isKeyWindow }) }
        .first?.rootViewController
    }
    while let shown = root?.presentedViewController, !shown.isBeingDismissed {
      root = shown
    }
    return root
  }
}

/// Reading a playlist file handed to Muse: the same answers Android gives.
enum PlaylistFiles {
  static let limit = 16 * 1024 * 1024

  static func read(_ url: URL) -> Any {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var data: Data?
    var failed = false
    let coordinator = NSFileCoordinator()
    var error: NSError?
    coordinator.coordinate(readingItemAt: url, options: [], error: &error) { real in
      if let size = (try? real.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > limit {
        failed = true
        return
      }
      data = try? Data(contentsOf: real)
    }
    if failed { return "big" }
    guard let data else { return "error" }
    if data.count > limit { return "big" }
    // Files from the inbox are copies made for Muse: tidy them away.
    if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
    guard let text = String(data: data, encoding: .utf8) else { return "error" }
    return ["text": text]
  }
}
