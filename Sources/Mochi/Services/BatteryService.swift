import Foundation
import IOKit.ps

/// Internal battery state via IOKit power-source notifications (no permission needed).
@MainActor
@Observable
final class BatteryService {
    private(set) var hasBattery = false
    private(set) var level = 100
    private(set) var isCharging = false
    private(set) var isPluggedIn = false

    @ObservationIgnored var onPluggedIn: (() -> Void)?
    @ObservationIgnored var onLowBattery: (() -> Void)?
    /// Every reading after the first (level or power source may have changed).
    @ObservationIgnored var onChange: (() -> Void)?

    nonisolated static let lowThreshold = 20

    private var runLoopSource: CFRunLoopSource?

    var symbolName: String { Self.symbol(level: level, pluggedIn: isPluggedIn) }

    var isLow: Bool { Self.isLow(level: level, pluggedIn: isPluggedIn) }

    /// SF Symbol for a charge level (0...100); plugged in always shows the bolt.
    nonisolated static func symbol(level: Int, pluggedIn: Bool) -> String {
        if pluggedIn { return "battery.100percent.bolt" }
        switch level {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    nonisolated static func isLow(level: Int, pluggedIn: Bool) -> Bool {
        !pluggedIn && level <= lowThreshold
    }

    /// Which callbacks a power-source change should fire.
    struct Transition: Equatable, Sendable {
        var pluggedIn = false
        var low = false
    }

    /// Pure transition rule: "plugged in" on an unplugged → plugged edge;
    /// "low" when on battery and the level crosses down through the threshold.
    nonisolated static func transition(wasPlugged: Bool, previousLevel: Int, plugged: Bool, level: Int) -> Transition {
        Transition(
            pluggedIn: plugged && !wasPlugged,
            low: !plugged && level <= lowThreshold && previousLevel > lowThreshold
        )
    }

    /// Percentage from IOKit capacities (0 when the maximum is unknown).
    nonisolated static func percent(current: Int, max: Int) -> Int {
        max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : 0
    }

    func start() {
        refresh(notify: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue().refresh(notify: true)
            }
        }, context)?.takeRetainedValue()
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
    }

    private func refresh(notify: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            hasBattery = false
            return
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }

            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let newLevel = Self.percent(current: current, max: max)
            let plugged = desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false

            let wasPlugged = isPluggedIn
            let previousLevel = level

            hasBattery = true
            level = newLevel
            isPluggedIn = plugged
            isCharging = charging

            if notify {
                let change = Self.transition(wasPlugged: wasPlugged, previousLevel: previousLevel, plugged: plugged, level: newLevel)
                if change.pluggedIn { onPluggedIn?() }
                if change.low { onLowBattery?() }
                onChange?()
            }
            return
        }
        hasBattery = false
    }
}
