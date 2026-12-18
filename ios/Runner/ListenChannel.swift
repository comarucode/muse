import AVFoundation
import Flutter
import UIKit

/// muse/listen: the microphone for «Что играет». Sends 16 kHz mono 16-bit
/// pieces of 1600 samples with their loudness, like the Android build.
final class ListenChannel: NSObject {
  private let channel: FlutterMethodChannel
  private var engine: AVAudioEngine?
  private var converter: AVAudioConverter?
  private var pending: [Int16] = []
  private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
  private let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "muse/listen", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let session = AVAudioSession.sharedInstance()
    switch call.method {
    case "allowed":
      result(session.recordPermission == .granted)
    case "ask":
      switch session.recordPermission {
      case .granted: result("yes")
      case .denied: result("never")
      default:
        session.requestRecordPermission { ok in
          DispatchQueue.main.async { result(ok ? "yes" : "no") }
        }
      }
    case "settings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    case "start":
      result(start())
    case "stop":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() -> String {
    stop()
    let session = AVAudioSession.sharedInstance()
    guard session.recordPermission == .granted else { return "denied" }
    previous = (session.category, session.mode, session.categoryOptions)
    do {
      // Measurement mode turns off the voice processing that eats music.
      try session.setCategory(
        .playAndRecord, mode: .measurement,
        options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
      try session.setActive(true)
    } catch {
      restore()
      return "busy"
    }
    let engine = AVAudioEngine()
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0,
      let converter = AVAudioConverter(from: format, to: target)
    else {
      restore()
      return "busy"
    }
    self.converter = converter
    pending = []
    input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
      self?.convert(buffer)
    }
    do {
      engine.prepare()
      try engine.start()
    } catch {
      input.removeTap(onBus: 0)
      self.converter = nil
      restore()
      return "busy"
    }
    self.engine = engine
    return "ok"
  }

  private func convert(_ buffer: AVAudioPCMBuffer) {
    guard let converter else { return }
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
    var given = false
    var error: NSError?
    _ = converter.convert(to: out, error: &error) { _, status in
      if given {
        status.pointee = .noDataNow
        return nil
      }
      given = true
      status.pointee = .haveData
      return buffer
    }
    guard error == nil, out.frameLength > 0, let data = out.int16ChannelData else { return }
    let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
    DispatchQueue.main.async { [weak self] in self?.feed(samples) }
  }

  private func feed(_ samples: [Int16]) {
    guard engine != nil else { return }
    pending.append(contentsOf: samples)
    while pending.count >= 1600 {
      let piece = Array(pending.prefix(1600))
      pending.removeFirst(1600)
      var sum: Double = 0
      var bytes = Data(count: piece.count * 2)
      bytes.withUnsafeMutableBytes { raw in
        let p = raw.bindMemory(to: Int16.self)
        for (i, s) in piece.enumerated() {
          p[i] = s.littleEndian
          sum += Double(s) * Double(s)
        }
      }
      let level = min(1, (sum / Double(piece.count)).squareRoot() / 6000)
      channel.invokeMethod(
        "heard", arguments: ["pcm": FlutterStandardTypedData(bytes: bytes), "level": level])
    }
  }

  func stop() {
    guard let engine else { return }
    self.engine = nil
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    converter = nil
    pending = []
    restore()
  }

  private func restore() {
    let session = AVAudioSession.sharedInstance()
    if let p = previous {
      try? session.setCategory(p.0, mode: p.1, options: p.2)
    } else {
      try? session.setCategory(.playback, mode: .default)
    }
    previous = nil
  }
}
