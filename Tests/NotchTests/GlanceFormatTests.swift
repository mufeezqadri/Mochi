import Foundation
import Testing
@testable import Notch

@Suite("Glance formatting")
struct GlanceFormatTests {
    /// Wednesday 18 November 2026, 15:28 in the current time zone.
    let date = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 15, minute: 28))!

    @Test("Compact date is weekday, day, month in capitals")
    func compactDate() {
        #expect(GlanceWidget.compactDate(date, locale: Locale(identifier: "en_GB")) == "WED 18 NOV")
        #expect(GlanceWidget.compactDate(date, locale: Locale(identifier: "en_US")) == "WED 18 NOV")
    }

    @Test("12-hour clocks split the day period off")
    func twelveHour() {
        let us = Locale(identifier: "en_US")
        #expect(GlanceWidget.clock(date, locale: us) == "3:28")
        #expect(GlanceWidget.dayPeriod(date, locale: us) == "PM")
    }

    @Test("24-hour clocks have no day period")
    func twentyFourHour() {
        let de = Locale(identifier: "de_DE")
        #expect(GlanceWidget.clock(date, locale: de) == "15:28")
        #expect(GlanceWidget.dayPeriod(date, locale: de) == nil)
    }
}
