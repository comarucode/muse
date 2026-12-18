import AVFoundation
import AVKit
import Flutter
import UIKit

/// muse/output: where the sound goes. iOS shows only the current route and
/// keeps the choice to itself, so other places open the system's AirPlay
/// and Bluetooth picker.
final class OutputChannel: NSObject {
  private let channel: FlutterMethodChannel
  private let host: () -> UIViewController?
  private var picker: AVRoutePickerView?

  init(messenger: FlutterBinaryMessenger, host: @escaping () -> UIViewController?) {
    channel = FlutterMethodChannel(name: "muse/output", binaryMessenger: messenger)
    self.host = host
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result) ?? result(nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(changed), name: AVAudioSession.routeChangeNotification, object: nil)
  }

  @objc private func changed() {
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.channel.invokeMethod("changed", arguments: self.state())
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "list":
      result(state())
    case "choose":
      let want = (call.arguments as? NSNumber)?.intValue
      let now = state()
      if want == nil || want == now["active"] as? Int {
        return result(now)
      }
      showPicker()
      result(now)
    case "system", "bluetooth":
      result(showPicker())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// A stable number for a port, the same on every launch.
  private static func id(_ uid: String) -> Int {
    var h: UInt32 = 5381
    for b in uid.utf8 { h = (h &* 33) &+ UInt32(b) }
    return Int(h & 0x3fff_ffff)
  }

  private static func kind(_ type: AVAudioSession.Port) -> String {
    switch type {
    case .builtInSpeaker, .builtInReceiver: return "speaker"
    case .headphones, .lineOut: return "wired"
    case .usbAudio: return "usb"
    case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .carAudio: return "bluetooth"
    case .HDMI: return "hdmi"
    case .airPlay: return "airplay"
    default: return "wired"
    }
  }

  private func state() -> [String: Any] {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    var devices: [[String: Any]] = []
    var active: Int?
    for (i, port) in outputs.enumerated() {
      let id = OutputChannel.id(port.uid)
      let kind = OutputChannel.kind(port.portType)
      let name = kind == "speaker" ? UIDevice.current.model : port.portName
      devices.append(["id": id, "type": i, "kind": kind, "name": name])
      if i == 0 { active = id }
    }
    if !devices.contains(where: { $0["kind"] as? String == "speaker" }) {
      // The phone itself is always somewhere to go back to.
      devices.append([
        "id": OutputChannel.id("Speaker"), "type": 100, "kind": "speaker", "name": UIDevice.current.model,
      ])
    }
    var out: [String: Any] = ["devices": devices]
    if let active { out["active"] = active }
    return out
  }

  /// Opens the system picker by pressing an AirPlay button out of sight.
  @discardableResult
  private func showPicker() -> Bool {
    guard let view = host()?.view else { return false }
    let picker = self.picker ?? AVRoutePickerView(frame: CGRect(x: -100, y: -100, width: 44, height: 44))
    picker.prioritizesVideoDevices = false
    if picker.superview !== view {
      picker.removeFromSuperview()
      picker.alpha = 0.01
      view.addSubview(picker)
    }
    self.picker = picker
    guard let button = picker.subviews.compactMap({ $0 as? UIButton }).first else { return false }
    button.sendActions(for: .touchUpInside)
    return true
  }
}
