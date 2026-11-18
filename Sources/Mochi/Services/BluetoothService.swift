import Foundation
import IOBluetooth

/// Audio-device connect/disconnect events (AirPods, headphones, speakers) through IOBluetooth.
///
/// Note: the first call to `start()` triggers the system Bluetooth permission prompt (needs
/// `NSBluetoothAlwaysUsageDescription` in Info.plist). Call it lazily, not at launch.
@MainActor
@Observable
final class BluetoothService {
    struct Device: Equatable, Sendable {
        let name: String
        let address: String
        let symbolName: String
    }

    /// The most recent connection event (for display); nil until something happens.
    private(set) var lastDevice: Device?
    private(set) var connectedAudio: [Device] = []

    @ObservationIgnored var onConnect: ((Device) -> Void)?
    @ObservationIgnored var onDisconnect: ((Device) -> Void)?

    @ObservationIgnored private var observer: Observer?
    @ObservationIgnored private var connectNote: IOBluetoothUserNotification?
    @ObservationIgnored private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]

    func start() {
        guard observer == nil else { return }
        let obs = Observer(owner: self)
        observer = obs
        connectNote = IOBluetoothDevice.register(forConnectNotifications: obs,
                                                 selector: #selector(Observer.connected(_:device:)))
        // Track already-connected audio devices silently so we can notice their disconnects.
        for case let device as IOBluetoothDevice in IOBluetoothDevice.pairedDevices() ?? [] where device.isConnected() {
            if Self.isAudio(device) { adopt(device, notify: false) }
        }
    }

    func stop() {
        connectNote?.unregister()
        connectNote = nil
        for note in disconnectNotes.values { note.unregister() }
        disconnectNotes = [:]
        observer = nil
        connectedAudio = []
    }

    // MARK: Events

    fileprivate func deviceConnected(_ device: IOBluetoothDevice) {
        guard Self.isAudio(device) else { return }
        adopt(device, notify: true)
    }

    fileprivate func deviceDisconnected(_ device: IOBluetoothDevice) {
        let info = Self.describe(device)
        disconnectNotes.removeValue(forKey: info.address)?.unregister()
        connectedAudio.removeAll { $0.address == info.address }
        lastDevice = info
        onDisconnect?(info)
    }

    private func adopt(_ device: IOBluetoothDevice, notify: Bool) {
        let info = Self.describe(device)
        guard !connectedAudio.contains(where: { $0.address == info.address }) else { return }
        connectedAudio.append(info)
        if let obs = observer, disconnectNotes[info.address] == nil {
            disconnectNotes[info.address] = device.register(forDisconnectNotification: obs,
                                                            selector: #selector(Observer.disconnected(_:device:)))
        }
        if notify {
            lastDevice = info
            onConnect?(info)
        }
    }

    // MARK: Classification

    private static func isAudio(_ device: IOBluetoothDevice) -> Bool {
        // Major class 0x04 = Audio/Video (headsets, headphones, speakers, car audio).
        device.deviceClassMajor == 0x04
    }

    private static func describe(_ device: IOBluetoothDevice) -> Device {
        let name = device.name ?? device.nameOrAddress ?? "Bluetooth"
        return Device(name: name, address: device.addressString ?? name, symbolName: symbol(for: name, minor: device.deviceClassMinor))
    }

    /// A fitting SF Symbol from the device name, falling back to its Bluetooth minor class.
    nonisolated static func symbol(for name: String, minor: BluetoothDeviceClassMinor = 0) -> String {
        let n = name.lowercased()
        // Whole words only for the short keywords, so "Oscar's Headphones" isn't a car.
        let words = Set(n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") || n.contains("powerbeats") { return "beats.headphones" }
        if n.contains("homepod") { return "homepod.fill" }
        if words.contains("car") || words.contains("auto") || n.contains("carplay") { return "car.fill" }
        if n.contains("speaker") || n.contains("boom") || n.contains("soundcore") || n.contains("jbl") { return "hifispeaker.fill" }
        switch minor {
        case 0x01, 0x02: return "headphones"          // wearable headset, hands-free
        case 0x05: return "hifispeaker.fill"
        case 0x06: return "headphones"
        case 0x08: return "car.fill"
        default: return "headphones"
        }
    }

    // IOBluetooth uses target/selector callbacks, which need an NSObject.
    @MainActor private final class Observer: NSObject {
        weak var owner: BluetoothService?
        init(owner: BluetoothService) { self.owner = owner }

        @objc func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
            owner?.deviceConnected(device)
        }
        @objc func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
            owner?.deviceDisconnected(device)
        }
    }
}
