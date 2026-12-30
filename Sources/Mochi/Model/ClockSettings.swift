import Foundation
import Observation

/// The Clock widget's choices, remembered between launches. Today that is an
/// optional second city (a world-clock time beside the local one).
@MainActor
@Observable
final class ClockSettings {
    static let secondaryKey = "notch.clock.secondaryTimeZone"

    /// Cities offered in the inspector, as time-zone identifiers.
    static let presets = [
        "UTC",
        "America/New_York",
        "America/Chicago",
        "America/Denver",
        "America/Los_Angeles",
        "Europe/London",
        "Europe/Paris",
        "Asia/Dubai",
        "Asia/Kolkata",
        "Asia/Singapore",
        "Asia/Tokyo",
        "Australia/Sydney",
    ]

    /// The chosen zone's identifier, or nil for local time only.
    private(set) var secondaryID: String?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        secondaryID = defaults.string(forKey: Self.secondaryKey)
            .flatMap { TimeZone(identifier: $0) == nil ? nil : $0 }
    }

    var secondaryTimeZone: TimeZone? {
        secondaryID.flatMap(TimeZone.init(identifier:))
    }

    /// Shows the second city time, or hides it for nil. An identifier the
    /// system doesn't know clears the choice rather than showing a wrong time.
    func setSecondary(_ id: String?) {
        guard let id, TimeZone(identifier: id) != nil else {
            secondaryID = nil
            defaults.removeObject(forKey: Self.secondaryKey)
            return
        }
        secondaryID = id
        defaults.set(id, forKey: Self.secondaryKey)
    }

    /// "New York" for America/New_York, "UTC" for UTC.
    static func cityLabel(for zone: TimeZone) -> String {
        let id = zone.identifier
        if id == "UTC" || id == "Etc/UTC" || id == "GMT" { return "UTC" }
        let city = id.split(separator: "/").last.map(String.init) ?? id
        return city.replacingOccurrences(of: "_", with: " ")
    }
}
