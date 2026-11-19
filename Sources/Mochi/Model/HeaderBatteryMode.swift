import Foundation

/// When the header shows the battery readout. A full-size battery is only
/// news when it is low or charging, so people who don't want it all the
/// time can keep it for those moments, or hide it.
enum HeaderBatteryMode: String, CaseIterable, Identifiable, Sendable {
    case always, whenLowOrCharging, never

    static let defaultsKey = "notch.header.battery"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .always: "Always"
        case .whenLowOrCharging: "When Low or Charging"
        case .never: "Never"
        }
    }

    /// Whether the badge shows for a battery in this state. "Low" is the
    /// same threshold the low-battery peek uses (`BatteryService.isLow`).
    func isVisible(level: Int, charging: Bool) -> Bool {
        switch self {
        case .always: true
        case .whenLowOrCharging: charging || level <= BatteryService.lowThreshold
        case .never: false
        }
    }

    /// The stored choice, or `.always` for nothing or something unknown.
    static func load(from defaults: UserDefaults) -> HeaderBatteryMode {
        defaults.string(forKey: defaultsKey).flatMap(HeaderBatteryMode.init(rawValue:)) ?? .always
    }
}
