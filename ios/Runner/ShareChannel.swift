import AVFoundation
import Flutter
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// muse/share: files in and out, sharing, the app icon, links.
final class ShareChannel: NSObject {
  private let channel: FlutterMethodChannel
  private let host: () -> UIViewController?
  private let importer: AudioImporter
  private var picking: DocumentPick?
  private var photo: PhotoPick?

  static let icons = ["classic", "inverse", "neon", "ocean", "matrix", "sunset", "gold", "paper"]

  init(messenger: FlutterBinaryMessenger, host: @escaping () -> UIViewController?) {
    channel = FlutterMethodChannel(name: "muse/share", binaryMessenger: messenger)
    self.host = host
    importer = AudioImporter()
    super.init()
    importer.progress = { [weak self] done, total, percent in
      self?.channel.invokeMethod("importProgress", arguments: [done, total, percent])
    }
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "text":
      present(items: [call.arguments as? String ?? ""]) { _ in result(nil) }

    case "artistLink":
      if let url = call.arguments as? String,
        url.hasPrefix("https://open.spotify.com/") || url.hasPrefix("https://music.youtube.com/")
      {
        open(url)
      }
      result(nil)
    case "comaruChannel":
      open("https://t.me/comarulovecode")
      result(nil)
    case "rxPlaya":
      open("https://github.com/rx-playa-team/rx-playa")
      result(nil)
    case "linerRepo":
      open("https://github.com/tryliner/desktop")
      result(nil)

    case "ambientOn", "ambientOff":
      UIApplication.shared.isIdleTimerDisabled = call.method == "ambientOn"
      result(nil)

    case "rhythm":
      // iOS lets no app hear another's sound: Dart falls back on its own beat.
      result(0)

    case "appIconCurrent":
      let name = UIApplication.shared.alternateIconName ?? "AppIcon-classic"
      result(name.hasPrefix("AppIcon-") ? String(name.dropFirst("AppIcon-".count)) : "classic")
    case "appIcon":
      guard let want = call.arguments as? String, ShareChannel.icons.contains(want) else {
        return result(FlutterError(code: "icon", message: "unknown", details: nil))
      }
      guard UIApplication.shared.supportsAlternateIcons else {
        return result(FlutterError(code: "icon", message: "unsupported", details: nil))
      }
      UIApplication.shared.setAlternateIconName(want == "classic" ? nil : "AppIcon-\(want)") { error in
        DispatchQueue.main.async {
          if let error {
            result(FlutterError(code: "icon", message: error.localizedDescription, details: nil))
          } else {
            result(want)
          }
        }
      }

    case "playlistShare":
      guard let args = call.arguments as? [String: Any], let name = args["name"] as? String,
        let text = args["text"] as? String,
        let file = ShareChannel.write(name: name, text: text)
      else { return result(false) }
      present(items: [file]) { done in result(done) }
    case "playlistSave":
      guard let args = call.arguments as? [String: Any], let name = args["name"] as? String,
        let text = args["text"] as? String,
        let file = ShareChannel.write(name: name, text: text),
        let top = host()
      else { return result("error") }
      let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
      let pick = DocumentPick { [weak self] urls in
        self?.picking = nil
        // Android answers with the place's name; the file's name is enough here.
        result(urls?.first?.lastPathComponent)
      }
      picking = pick
      picker.delegate = pick
      top.present(picker, animated: true)
    case "playlistFile":
      var types: [UTType] = [.json, .data]
      if let muse = UTType("dev.muse.playlist") { types.insert(muse, at: 0) }
      if let dotify = UTType("fun.dotify.playlist") { types.insert(dotify, at: 1) }
      pickDocuments(types, many: false) { urls in
        guard let url = urls?.first else { return result(nil) }
        DispatchQueue.global(qos: .userInitiated).async {
          let got = PlaylistFiles.read(url)
          DispatchQueue.main.async { result(got) }
        }
      }

    case "wavePhoto":
      pickPhoto(video: false) { [weak self] provider in
        guard let provider else { return result(nil) }
        self?.loadImage(provider, result)
      }

    case "importAudio":
      guard let args = call.arguments as? [String: Any], let dir = args["dir"] as? String else {
        return result("error")
      }
      let video = args["video"] as? Bool ?? false
      let folder = URL(fileURLWithPath: dir, isDirectory: true)
      if video {
        // Videos live in Photos on an iPhone, but sometimes in Files.
        guard let top = host() else { return result(nil) }
        let ask = UIAlertController(title: "Звук из видео", message: nil, preferredStyle: .actionSheet)
        ask.overrideUserInterfaceStyle = .dark
        ask.addAction(UIAlertAction(title: "Из «Фото»", style: .default) { [weak self] _ in
          self?.pickPhoto(video: true) { provider in
            guard let self, let provider else { return result(nil) }
            self.importer.run([.photo(provider)], into: folder, video: true, done: result)
          }
        })
        ask.addAction(UIAlertAction(title: "Из «Файлов»", style: .default) { [weak self] _ in
          self?.pickDocuments([.movie, .audiovisualContent], many: true) { urls in
            guard let self, let urls, !urls.isEmpty else { return result(nil) }
            let sources: [AudioImporter.Source] = urls.map { .file($0) }
            self.importer.run(sources, into: folder, video: true, done: result)
          }
        })
        ask.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in result(nil) })
        if let pop = ask.popoverPresentationController {
          pop.sourceView = top.view
          pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
        }
        top.present(ask, animated: true)
      } else {
        pickDocuments([.audio, .mp3, .mpeg4Audio, .wav, .aiff], many: true) { [weak self] urls in
          guard let self, let urls, !urls.isEmpty else { return result(nil) }
          let sources: [AudioImporter.Source] = urls.map { .file($0) }
          self.importer.run(sources, into: folder, video: false, done: result)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Pieces

  private func open(_ link: String) {
    guard let url = URL(string: link) else { return }
    UIApplication.shared.open(url)
  }

  /// The share sheet; true when something was actually sent.
  private func present(items: [Any], done: @escaping (Bool) -> Void) {
    guard let top = host() else { return done(false) }
    let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
    sheet.completionWithItemsHandler = { _, completed, _, _ in done(completed) }
    if let pop = sheet.popoverPresentationController {
      pop.sourceView = top.view
      pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
    }
    top.present(sheet, animated: true)
  }

  /// A playlist file in the shared folder of the cache, named as the user sees it.
  static func write(name: String, text: String) -> URL? {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shared", isDirectory: true)
    try? FileManager.default.removeItem(at: folder)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let safe = name.replacingOccurrences(of: "/", with: "-")
      let file = folder.appendingPathComponent(safe.isEmpty ? "Плейлист.muse" : safe)
      try Data(text.utf8).write(to: file, options: .atomic)
      return file
    } catch {
      return nil
    }
  }

  private func pickDocuments(_ types: [UTType], many: Bool, done: @escaping ([URL]?) -> Void) {
    guard let top = host() else { return done(nil) }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.allowsMultipleSelection = many
    let pick = DocumentPick { [weak self] urls in
      self?.picking = nil
      done(urls)
    }
    picking = pick
    picker.delegate = pick
    top.present(picker, animated: true)
  }

  private func pickPhoto(video: Bool, done: @escaping (NSItemProvider?) -> Void) {
    guard let top = host() else { return done(nil) }
    var config = PHPickerConfiguration()
    config.filter = video ? .videos : .images
    config.selectionLimit = 1
    config.preferredAssetRepresentationMode = .current
    let picker = PHPickerViewController(configuration: config)
    let pick = PhotoPick { [weak self] provider in
      self?.photo = nil
      done(provider)
    }
    photo = pick
    picker.delegate = pick
    top.present(picker, animated: true)
  }

  private func loadImage(_ provider: NSItemProvider, _ result: @escaping FlutterResult) {
    provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
      var answer: String = "error"
      if let url {
        let out = FileManager.default.temporaryDirectory
          .appendingPathComponent("wave-\(UUID().uuidString).img")
        if (try? FileManager.default.copyItem(at: url, to: out)) != nil { answer = out.path }
      }
      DispatchQueue.main.async { result(answer) }
    }
  }
}

final class DocumentPick: NSObject, UIDocumentPickerDelegate {
  private var done: (([URL]?) -> Void)?
  init(_ done: @escaping ([URL]?) -> Void) { self.done = done }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    done?(urls)
    done = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    done?(nil)
    done = nil
  }
}

final class PhotoPick: NSObject, PHPickerViewControllerDelegate {
  private var done: ((NSItemProvider?) -> Void)?
  init(_ done: @escaping (NSItemProvider?) -> Void) { self.done = done }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    done?(results.first?.itemProvider)
    done = nil
  }
}

/// Copies the chosen files next to Muse's own and reads their tags; for a
/// video only the sound is kept. Answers like the Android build does.
final class AudioImporter {
  enum Source {
    case file(URL)
    case photo(NSItemProvider)
  }

  static let limit: Int64 = 1 << 30

  var progress: ((Int, Int, Int) -> Void)?
  private let queue = DispatchQueue(label: "MuseImport", qos: .userInitiated)

  func run(_ sources: [Source], into folder: URL, video: Bool, done: @escaping FlutterResult) {
    queue.async { [weak self] in
      guard let self else { return }
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var out: [[String: Any]] = []
      for (i, source) in sources.enumerated() {
        let tick: (Int) -> Void = { percent in
          DispatchQueue.main.async { self.progress?(i, sources.count, percent) }
        }
        out.append(self.read(source, folder: folder, video: video, tick: tick))
        DispatchQueue.main.async { self.progress?(i + 1, sources.count, 0) }
      }
      DispatchQueue.main.async { done(out) }
    }
  }

  private func read(_ source: Source, folder: URL, video: Bool, tick: @escaping (Int) -> Void) -> [String: Any] {
    var m: [String: Any] = [:]
    let stem = UUID().uuidString
    // 1. A local copy to read from.
    var local: URL?
    var name = "audio"
    switch source {
    case .file(let url):
      name = url.lastPathComponent
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
      if Int64(size) > AudioImporter.limit {
        return ["name": name, "error": "big"]
      }
      let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension.lowercased()
      let copy = folder.appendingPathComponent("\(stem).\(ext)")
      do {
        try FileManager.default.copyItem(at: url, to: copy)
        local = copy
      } catch {
        return ["name": name, "error": "read"]
      }
    case .photo(let provider):
      let wait = DispatchSemaphore(value: 0)
      provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
        if let url {
          name = url.lastPathComponent
          let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()
          let copy = folder.appendingPathComponent("\(stem)-src.\(ext)")
          if (try? FileManager.default.copyItem(at: url, to: copy)) != nil { local = copy }
        }
        wait.signal()
      }
      wait.wait()
      if let local, let size = (try? local.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
        Int64(size) > AudioImporter.limit
      {
        try? FileManager.default.removeItem(at: local)
        return ["name": name, "error": "big"]
      }
    }
    m["name"] = name
    guard var file = local else {
      m["error"] = "read"
      return m
    }
    let asset = AVURLAsset(url: file)
    let audioTracks = asset.tracks(withMediaType: .audio)
    let isVideo = !asset.tracks(withMediaType: .video).isEmpty
    if audioTracks.isEmpty {
      try? FileManager.default.removeItem(at: file)
      m["error"] = isVideo || video ? "silent" : "notAudio"
      return m
    }
    // 2. A video keeps only its sound, as AAC in .m4a.
    if isVideo || video {
      let target = folder.appendingPathComponent("\(stem).m4a")
      guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
        try? FileManager.default.removeItem(at: file)
        m["error"] = "read"
        return m
      }
      export.outputURL = target
      export.outputFileType = .m4a
      let wait = DispatchSemaphore(value: 0)
      let timer = DispatchSource.makeTimerSource(queue: .global())
      timer.schedule(deadline: .now(), repeating: .milliseconds(250))
      timer.setEventHandler { tick(Int(min(99, max(0, export.progress * 100)))) }
      timer.resume()
      export.exportAsynchronously { wait.signal() }
      wait.wait()
      timer.cancel()
      try? FileManager.default.removeItem(at: file)
      guard export.status == .completed else {
        try? FileManager.default.removeItem(at: target)
        m["error"] = "read"
        return m
      }
      file = target
      m["video"] = true
      m["converted"] = true
      m["mime"] = "audio/mp4"
    } else {
      m["mime"] = AudioImporter.mime(file.pathExtension)
    }
    // 3. The tags.
    let read = AVURLAsset(url: file)
    let seconds = CMTimeGetSeconds(read.duration)
    if seconds.isFinite, seconds > 0 { m["ms"] = Int(seconds * 1000) }
    var items = read.commonMetadata
    for format in read.availableMetadataFormats {
      items.append(contentsOf: read.metadata(forFormat: format))
    }
    func text(_ id: AVMetadataIdentifier) -> String? {
      let v = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first?.stringValue
      return v?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? v : nil
    }
    m["title"] = text(.commonIdentifierTitle) ?? text(.id3MetadataTitleDescription) ?? text(.iTunesMetadataSongName)
    m["artist"] = text(.commonIdentifierArtist) ?? text(.id3MetadataLeadPerformer) ?? text(.iTunesMetadataArtist)
    m["albumArtist"] = text(.iTunesMetadataAlbumArtist) ?? text(.id3MetadataBand)
    m["album"] = text(.commonIdentifierAlbumName) ?? text(.id3MetadataAlbumTitle) ?? text(.iTunesMetadataAlbum)
    m["genre"] = text(.id3MetadataContentType) ?? text(.iTunesMetadataUserGenre) ?? text(.quickTimeMetadataGenre)
    let art =
      AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first?.dataValue
      ?? AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .id3MetadataAttachedPicture).first?.dataValue
      ?? AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .iTunesMetadataCoverArt).first?.dataValue
    if let art, UIImage(data: art) != nil {
      let cover = folder.appendingPathComponent("\(stem)-art.img")
      if (try? art.write(to: cover)) != nil { m["art"] = cover.path }
    }
    m = m.filter { !($0.value is NSNull) }
    m["path"] = file.path
    m["bytes"] = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    return m
  }

  static func mime(_ ext: String) -> String {
    switch ext.lowercased() {
    case "mp3": return "audio/mpeg"
    case "m4a", "aac", "mp4": return "audio/mp4"
    case "wav": return "audio/wav"
    case "aif", "aiff": return "audio/aiff"
    case "flac": return "audio/flac"
    case "ogg", "oga": return "audio/ogg"
    case "opus": return "audio/opus"
    case "caf": return "audio/x-caf"
    default: return "audio/\(ext.lowercased())"
    }
  }
}
