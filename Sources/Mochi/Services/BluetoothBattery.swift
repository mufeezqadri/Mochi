import Foundation
import IOBluetooth

/// Battery levels of a Bluetooth audio device, in percent. Unknown levels are
/// nil: the system reports 0 for "not known yet", so 0 and anything outside
/// 1...100 are dropped.
struct BluetoothBattery: Equatable, Sendable {
    var left: Int?
    var right: Int?
    var `case`: Int?
    var single: Int?

    init(left: Int? = nil, right: Int? = nil, case: Int? = nil, single: Int? = nil) {
        self.left = Self.valid(left)
        self.right = Self.valid(right)
        self.case = Self.valid(`case`)
        self.single = Self.valid(single)
    }

    private static func valid(_ value: Int?) -> Int? {
        guard let value, (1...100).contains(value) else { return nil }
        return value
    }

    /// Nothing worth showing: the case alone is not the headphones' charge.
    var isEmpty: Bool { left == nil && right == nil && single == nil }

    /// The weakest bud, or the single battery.
    var lowest: Int? {
        let buds = [left, right].compactMap { $0 }
        return buds.min() ?? single
    }

    /// "L 80% · R 75%", "80%" when the buds are within 5 points, "85%" for a single battery.
    var summaryText: String? {
        switch (left, right) {
        case let (l?, r?):
            return abs(l - r) <= 5 ? "\(min(l, r))%" : "L \(l)% · R \(r)%"
        case let (l?, nil):
            return "L \(l)%"
        case let (nil, r?):
            return "R \(r)%"
        case (nil, nil):
            return single.map { "\($0)%" }
        }
    }

    /// Reads a `system_profiler SPBluetoothDataType -json` document for the
    /// connected device with this name or address.
    static func parse(systemProfiler data: Data, name: String, address: String?) -> BluetoothBattery? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        func normalized(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let wantedAddress = address.map(normalized)
        for section in sections {
            for entry in section["device_connected"] as? [[String: Any]] ?? [] {
                for (deviceName, value) in entry {
                    guard let fields = value as? [String: Any] else { continue }
                    let sameAddress = wantedAddress != nil
                        && (fields["device_address"] as? String).map(normalized) == wantedAddress
                    guard sameAddress || deviceName == name else { continue }
                    func level(_ key: String) -> Int? {
                        (fields[key] as? String).flatMap { Int($0.filter(\.isNumber)) } ?? (fields[key] as? Int)
                    }
                    let battery = BluetoothBattery(left: level("device_batteryLevelLeft"),
                                                   right: level("device_batteryLevelRight"),
                                                   case: level("device_batteryLevelCase"),
                                                   single: level("device_batteryLevelMain"))
                    return battery.isEmpty && battery.case == nil ? nil : battery
                }
            }
        }
        return nil
    }
}

/// A connected device and its last battery reading.
struct DeviceBattery: Equatable, Sendable, Identifiable {
    var name: String
    var address: String
    var symbolName: String
    var battery: BluetoothBattery

    var id: String { address }

    /// One level for a small label: the weakest bud, or the single battery.
    var levelText: String? { battery.lowest.map { "\($0)%" } }
}

/// Reads a connected device's battery. Never blocks the caller; failure is nil.
protocol BluetoothBatteryReading: Sendable {
    /// `allowSlow` permits the expensive `system_profiler` fallback (once per connection).
    func read(name: String, address: String, allowSlow: Bool) async -> BluetoothBattery?
}

/// Tries, in order: the private battery keys on `IOBluetoothDevice`, the
/// IORegistry's `BatteryPercent` (HID devices), then `system_profiler`.
struct LiveBluetoothBatteryReader: BluetoothBatteryReading {
    func read(name: String, address: String, allowSlow: Bool) async -> BluetoothBattery? {
        await Task.detached(priority: .utility) {
            if let found = Self.fromIOBluetooth(address: address), !found.isEmpty { return found }
            if let found = Self.fromRegistry(name: name), !found.isEmpty { return found }
            guard allowSlow, let data = Self.systemProfilerJSON(timeout: 3) else { return nil }
            return BluetoothBattery.parse(systemProfiler: data, name: name, address: address)
        }.value
    }

    private static func fromIOBluetooth(address: String) -> BluetoothBattery? {
        guard let device = IOBluetoothDevice(addressString: address), device.isConnected() else { return nil }
        func value(_ key: String) -> Int? {
            guard device.responds(to: NSSelectorFromString(key)) else { return nil }
            return (device.value(forKey: key) as? NSNumber)?.intValue
        }
        let combined = value("batteryPercentCombined")
        return BluetoothBattery(left: value("batteryPercentLeft"), right: value("batteryPercentRight"),
                                case: value("batteryPercentCase"),
                                single: value("batteryPercentSingle") ?? combined)
    }

    private static func fromRegistry(name: String) -> BluetoothBattery? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var props: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = props?.takeRetainedValue() as? [String: Any],
                  (dict["Product"] as? String) == name,
                  let percent = dict["BatteryPercent"] as? Int else { continue }
            return BluetoothBattery(single: percent)
        }
        return nil
    }

    /// The profiler's JSON, or nil when it fails or takes longer than `timeout` seconds.
    private static func systemProfilerJSON(timeout: Double) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        return process.terminationStatus == 0 ? data : nil
    }
}
