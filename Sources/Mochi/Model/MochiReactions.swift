import Foundation

/// How Mochi feels in a reaction peek.
enum MochiMood: Equatable, Sendable {
    case celebrating, happy, sleepy

    var face: BallFace.Mood {
        switch self {
        case .celebrating: .delighted
        case .happy: .content
        case .sleepy: .sleepy
        }
    }
}

/// When Mochi reacts: the rules behind the full-charge and good-morning
/// peeks, apart from any UI. The clock and defaults are injected.
@MainActor
final class MochiReactions {
    static let reactionsKey = "notch.mochi.reactions"
    static let lastGreetingKey = "notch.mochi.lastGreeting"
    /// The first hour of the day that counts for a good morning.
    static let morningHour = 5
    /// Below this the next full charge counts as a new cycle.
    static let rearmLevel = 95

    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: Calendar
    private var fullChargeFired = false

    init(defaults: UserDefaults, now: @escaping () -> Date = { .now }, calendar: Calendar = .current) {
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
    }

    /// Feed every battery reading. True once when it reaches 100% on power
    /// in a charge cycle; the cycle ends when it drops below 95% or unplugs.
    func batteryChanged(level: Int, pluggedIn: Bool) -> Bool {
        if !pluggedIn || level < Self.rearmLevel {
            fullChargeFired = false
            return false
        }
        guard level >= 100, !fullChargeFired else { return false }
        fullChargeFired = true
        return true
    }

    /// True the first time it is asked on a calendar day, from 5am on. The
    /// day is remembered, so a relaunch doesn't greet twice.
    func greetingDue() -> Bool {
        let date = now()
        guard calendar.component(.hour, from: date) >= Self.morningHour else { return false }
        let day = Self.dayKey(date, calendar: calendar)
        guard defaults.string(forKey: Self.lastGreetingKey) != day else { return false }
        defaults.set(day, forKey: Self.lastGreetingKey)
        return true
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
