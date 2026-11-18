import Foundation
import SwiftUI
import Testing
@testable import Mochi

@Suite("VolumeService (pure logic)")
struct VolumeTests {
    @Test("Speaker glyph per level", arguments: [
        (0.0, false, "speaker.slash.fill"), (0.0005, false, "speaker.slash.fill"), (0.01, false, "speaker.wave.1.fill"),
        (0.33, false, "speaker.wave.1.fill"), (0.34, false, "speaker.wave.2.fill"), (0.66, false, "speaker.wave.2.fill"),
        (0.67, false, "speaker.wave.3.fill"), (1.0, false, "speaker.wave.3.fill"), (0.8, true, "speaker.slash.fill"),
    ] as [(Double, Bool, String)])
    func symbol(level: Double, muted: Bool, expected: String) {
        #expect(VolumeService.symbol(level: level, muted: muted) == expected)
    }

    @Test("The collapsed wing uses the same glyphs as the service")
    @MainActor func wingAgrees() {
        for step in 0...100 {
            let level = Double(step) / 100
            for muted in [false, true] {
                #expect(CollapsedView.volumeSymbol(level: level, muted: muted) == VolumeService.symbol(level: level, muted: muted))
            }
        }
    }

    @Test("Only real changes are reported")
    func changes() {
        #expect(!VolumeService.isChange(from: (0.5, false), to: (0.5, false)))
        #expect(!VolumeService.isChange(from: (0.5, false), to: (0.5004, false)))
        #expect(VolumeService.isChange(from: (0.5, false), to: (0.51, false)))
        #expect(VolumeService.isChange(from: (0.5, false), to: (0.5, true)))
    }

    @Test("A fresh service is silent and reads as muted-looking zero")
    @MainActor func fresh() {
        let v = VolumeService()
        #expect(v.level == 0)
        #expect(v.effectiveLevel == 0)
        #expect(v.symbolName == "speaker.slash.fill")
        v.stop() // not started: a no-op
    }
}

@Suite("BluetoothService (pure logic)")
struct BluetoothTests {
    @Test("Device names map to fitting symbols", arguments: [
        ("Zee's AirPods Pro", "airpodspro"), ("AirPods Max", "airpodsmax"), ("AirPods", "airpods"),
        ("Beats Studio Buds", "beats.headphones"), ("Powerbeats Pro", "beats.headphones"),
        ("Living Room HomePod", "homepod.fill"), ("My Car", "car.fill"), ("CarPlay", "car.fill"),
        ("VW Auto", "car.fill"), ("JBL Flip 6", "hifispeaker.fill"), ("UE BOOM 3", "hifispeaker.fill"),
        ("Soundcore Motion", "hifispeaker.fill"), ("Kitchen Speaker", "hifispeaker.fill"),
        ("WH-1000XM5", "headphones"),
    ])
    func byName(name: String, symbol: String) {
        #expect(BluetoothService.symbol(for: name) == symbol)
    }

    @Test("Short keywords match whole words only", arguments: [
        "Oscar's Headphones", "Scarlett Solo", "Autumn Buds", "Ricardo's Earbuds",
    ])
    func wholeWords(name: String) {
        #expect(BluetoothService.symbol(for: name) == "headphones")
    }

    @Test("Unknown names fall back to the minor class", arguments: [
        (UInt32(0x01), "headphones"), (0x02, "headphones"), (0x05, "hifispeaker.fill"),
        (0x06, "headphones"), (0x08, "car.fill"), (0x3F, "headphones"),
    ] as [(UInt32, String)])
    func byMinorClass(minor: UInt32, symbol: String) {
        #expect(BluetoothService.symbol(for: "Device 1234", minor: minor) == symbol)
    }

    @Test("A name hint beats the minor class")
    func nameBeatsClass() {
        #expect(BluetoothService.symbol(for: "AirPods", minor: 0x08) == "airpods")
    }
}

@Suite("BatteryService (pure logic)")
struct BatteryTests {
    @Test("Symbol thresholds", arguments: [
        (0, "battery.0percent"), (12, "battery.0percent"), (13, "battery.25percent"), (37, "battery.25percent"),
        (38, "battery.50percent"), (62, "battery.50percent"), (63, "battery.75percent"), (87, "battery.75percent"),
        (88, "battery.100percent"), (100, "battery.100percent"),
    ])
    func symbol(level: Int, expected: String) {
        #expect(BatteryService.symbol(level: level, pluggedIn: false) == expected)
    }

    @Test("Plugged in always shows the bolt")
    func bolt() {
        for level in [0, 5, 50, 100] {
            #expect(BatteryService.symbol(level: level, pluggedIn: true) == "battery.100percent.bolt")
        }
    }

    @Test("Low means on battery at or below the threshold")
    func low() {
        #expect(BatteryService.lowThreshold == 20)
        #expect(BatteryService.isLow(level: 20, pluggedIn: false))
        #expect(BatteryService.isLow(level: 3, pluggedIn: false))
        #expect(!BatteryService.isLow(level: 21, pluggedIn: false))
        #expect(!BatteryService.isLow(level: 5, pluggedIn: true))
    }

    @Test("Plugging in fires once, on the edge")
    func plugTransition() {
        #expect(BatteryService.transition(wasPlugged: false, previousLevel: 50, plugged: true, level: 50).pluggedIn)
        #expect(!BatteryService.transition(wasPlugged: true, previousLevel: 50, plugged: true, level: 51).pluggedIn)
        #expect(!BatteryService.transition(wasPlugged: true, previousLevel: 50, plugged: false, level: 50).pluggedIn)
    }

    @Test("Low fires when crossing down through the threshold on battery")
    func lowTransition() {
        typealias T = BatteryService.Transition
        #expect(BatteryService.transition(wasPlugged: false, previousLevel: 21, plugged: false, level: 20) == T(low: true))
        #expect(BatteryService.transition(wasPlugged: false, previousLevel: 25, plugged: false, level: 10) == T(low: true))
        // Already low: no repeat every percent.
        #expect(BatteryService.transition(wasPlugged: false, previousLevel: 20, plugged: false, level: 19) == T())
        // Unplugging when already low doesn't count as crossing.
        #expect(BatteryService.transition(wasPlugged: true, previousLevel: 15, plugged: false, level: 15) == T())
        // Charging through the threshold upwards is silent.
        #expect(BatteryService.transition(wasPlugged: true, previousLevel: 19, plugged: true, level: 21) == T())
        // Plugged in while at 20%: plug only.
        #expect(BatteryService.transition(wasPlugged: false, previousLevel: 21, plugged: true, level: 20) == T(pluggedIn: true))
    }

    @Test("Percent from IOKit capacities", arguments: [
        (50, 100, 50), (4999, 5000, 100), (1, 3, 33), (2, 3, 67), (0, 100, 0), (10, 0, 0),
    ])
    func percent(current: Int, max: Int, expected: Int) {
        #expect(BatteryService.percent(current: current, max: max) == expected)
    }

    @Test("A fresh service reads full and not low")
    @MainActor func fresh() {
        let b = BatteryService()
        #expect(b.level == 100)
        #expect(!b.isLow)
        #expect(b.symbolName == "battery.100percent")
    }
}

@Suite("Calendar event description")
struct CalendarDescriptionTests {
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 3; c.day = day; c.hour = hour; c.minute = minute; c.second = second
        return Calendar.current.date(from: c)!
    }

    static func event(_ start: Date, _ end: Date? = nil) -> CalendarService.UpcomingEvent {
        .init(title: "Standup", start: start, end: end ?? start.addingTimeInterval(1_800), color: .blue)
    }

    static func time(_ date: Date) -> String { date.formatted(.dateTime.hour().minute()) }

    @Test("Started events say until when", arguments: [0, 1, 600] as [Double])
    func now(offset: Double) {
        let now = Self.date(10, 10)
        let e = Self.event(now.addingTimeInterval(-offset), now.addingTimeInterval(900))
        #expect(CalendarService.describe(e, now: now) == "Now · until " + Self.time(e.end))
    }

    @Test("Soon: minutes, never 0", arguments: [
        (30.0, "in 1m"), (59, "in 1m"), (60, "in 1m"), (119, "in 1m"), (120, "in 2m"), (59 * 60, "in 59m"),
    ] as [(Double, String)])
    func minutes(offset: Double, expected: String) {
        let now = Self.date(10, 10)
        let e = Self.event(now.addingTimeInterval(offset))
        #expect(CalendarService.describe(e, now: now) == expected + " · " + Self.time(e.start))
    }

    @Test("Later today: hours and minutes", arguments: [
        (60.0, "in 1h 0m"), (90, "in 1h 30m"), (12 * 60 + 5, "in 12h 5m"),
    ] as [(Double, String)])
    func hours(minutesAhead: Double, expected: String) {
        let now = Self.date(10, 8)
        let e = Self.event(now.addingTimeInterval(minutesAhead * 60))
        #expect(CalendarService.describe(e, now: now) == expected + " · " + Self.time(e.start))
    }

    @Test("Another day says Tomorrow, even if only minutes away")
    func tomorrow() {
        let now = Self.date(10, 23, 50)
        let soon = Self.event(Self.date(11, 0, 10))
        #expect(CalendarService.describe(soon, now: now) == "Tomorrow · " + Self.time(soon.start))
        let morning = Self.event(Self.date(11, 9))
        #expect(CalendarService.describe(morning, now: now) == "Tomorrow · " + Self.time(morning.start))
    }

    @Test("Late tonight stays relative")
    func lateTonight() {
        let now = Self.date(10, 23, 0)
        let e = Self.event(Self.date(10, 23, 45))
        #expect(CalendarService.describe(e, now: now) == "in 45m · " + Self.time(e.start))
    }

    @Test("Without access the service has no event and never opens the store")
    @MainActor func noAccess() {
        let service = CalendarService(access: .denied)
        service.reload()
        #expect(service.nextEvent == nil)
        #expect(service.access == .denied)
    }
}
