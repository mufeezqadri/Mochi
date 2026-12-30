import Foundation
import Testing
@testable import Mochi

@Suite("Clock second city")
@MainActor
struct ClockSettingsTests {
    @Test("The second city persists and clears")
    func persists() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }

        let settings = ClockSettings(defaults: scratch.defaults)
        #expect(settings.secondaryTimeZone == nil)

        settings.setSecondary("America/New_York")
        #expect(settings.secondaryID == "America/New_York")
        #expect(settings.secondaryTimeZone == TimeZone(identifier: "America/New_York"))

        let reloaded = ClockSettings(defaults: scratch.defaults)
        #expect(reloaded.secondaryID == "America/New_York")

        reloaded.setSecondary(nil)
        #expect(reloaded.secondaryTimeZone == nil)
        #expect(scratch.defaults.object(forKey: ClockSettings.secondaryKey) == nil)
    }

    @Test("An unknown zone identifier is dropped instead of stored")
    func unknownZone() {
        let scratch = ScratchDefaults()
        defer { scratch.tearDown() }

        let settings = ClockSettings(defaults: scratch.defaults)
        settings.setSecondary("Not/AZone")
        #expect(settings.secondaryTimeZone == nil)
        #expect(scratch.defaults.object(forKey: ClockSettings.secondaryKey) == nil)
    }

    @Test("City labels read naturally")
    func labels() {
        #expect(ClockSettings.cityLabel(for: TimeZone(identifier: "America/New_York")!) == "New York")
        #expect(ClockSettings.cityLabel(for: TimeZone(identifier: "Asia/Kolkata")!) == "Kolkata")
        #expect(ClockSettings.cityLabel(for: TimeZone(identifier: "UTC")!) == "UTC")
    }

    @Test("The second city formats the same instant in its own zone")
    func formatting() {
        // 2026-01-01 00:00 UTC is still New Year's Eve in New York.
        let instant = Date(timeIntervalSince1970: 1_767_225_600)
        let newYork = TimeZone(identifier: "America/New_York")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let posix = Locale(identifier: "en_US_POSIX")
        // en_US_POSIX puts a narrow no-break space before AM/PM.
        func time(_ zone: TimeZone) -> String {
            ClockWidget.secondaryTime(instant, in: zone, locale: posix)
                .replacingOccurrences(of: "\u{202F}", with: " ")
        }
        #expect(time(TimeZone(identifier: "UTC")!) == "12:00 AM")
        #expect(time(newYork) == "7:00 PM")
        #expect(time(tokyo) == "9:00 AM")
    }
}
