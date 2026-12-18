import Foundation
import Network

/// Writes filesDir/device.json the way DownloadDevice.java does on Android:
/// Wi-Fi or not, online or not, and the free space, for the download queue.
final class DeviceStatus {
  static let shared = DeviceStatus()
  private let monitor = NWPathMonitor()
  private let queue = DispatchQueue(label: "MuseDevice")

  func start() {
    monitor.pathUpdateHandler = { [weak self] path in self?.write(path) }
    monitor.start(queue: queue)
  }

  private func write(_ path: NWPath) {
    let dir = AccountsChannel.filesDir
    let free =
      (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
      .volumeAvailableCapacityForImportantUsage ?? 0
    let data: [String: Any] = [
      "wifi": path.status == .satisfied && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
        && !path.isExpensive,
      "connected": path.status == .satisfied,
      "phone": free,
    ]
    guard let json = try? JSONSerialization.data(withJSONObject: data) else { return }
    let temp = dir.appendingPathComponent("device.json.tmp")
    let file = dir.appendingPathComponent("device.json")
    do {
      try json.write(to: temp, options: .atomic)
      _ = try? FileManager.default.removeItem(at: file)
      try FileManager.default.moveItem(at: temp, to: file)
    } catch {}
  }
}
