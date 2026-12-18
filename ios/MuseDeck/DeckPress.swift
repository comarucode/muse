import AppIntents
import Foundation

/// A widget button: play/pause, back, next, like, shuffle, repeat. Built
/// into Muse as well, so iOS can run it inside the playing app.
@available(iOS 17.0, *)
struct DeckPress: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Кнопка Muse"
  static let isDiscoverable: Bool = false

  @Parameter(title: "Кнопка")
  var key: String

  init() {}

  init(key: String) {
    self.key = key
  }

  func perform() async throws -> some IntentResult {
    guard ["p", "b", "n", "l", "s", "r"].contains(key) else { return .result() }
    let group = Bundle.main.object(forInfoDictionaryKey: "MuseAppGroup") as? String ?? "group.dev.muse.muse"
    guard
      let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
        .appendingPathComponent("deck", isDirectory: true)
    else { return .result() }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let stamp = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
    try? Data().write(to: dir.appendingPathComponent("cmd\(stamp)\(key)"))
    return .result()
  }
}
