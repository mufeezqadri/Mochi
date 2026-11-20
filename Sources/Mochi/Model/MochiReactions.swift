import Foundation

/// How Mochi feels in a reaction peek.
enum MochiMood: Equatable, Sendable {
    case celebrating, happy, sleepy
    /// A song after a long quiet.
    case curious
    /// Low battery, a call in a minute.
    case worried
    /// A long timer or a screen recording starts.
    case focused
    /// Twenty minutes of music.
    case groovy
    /// A focus streak.
    case proud
    /// The day's first pinned clipping.
    case shy

    var face: BallFace.Mood {
        switch self {
        case .celebrating: .delighted
        case .happy: .content
        case .sleepy: .sleepy
        case .curious: .curious
        case .worried: .worried
        case .focused: .focused
        case .groovy: .groovy
        case .proud: .proud
        case .shy: .shy
        }
    }
}

/// When Mochi reacts: the rules behind its peeks, apart from any UI. The
/// clock, calendar and defaults are injected.
///
/// Every rule says whether its moment has come; the model shows the peek.
/// Across all of them Mochi reacts at most once every ten minutes
/// (`cooldownClear`, `noteReaction`). The worried face on the low-battery
/// and one-minute meeting peeks rides those peeks and is exempt.
@MainActor
final class MochiReactions {
    static let reactionsKey = "notch.mochi.reactions"
    static let lastGreetingKey = "notch.mochi.lastGreeting"
    /// The first hour of the day that counts for a good morning.
    static let morningHour = 5
    /// Below this the next full charge counts as a new cycle.
    static let rearmLevel = 95
    /// The least time between two reactions.
    static let cooldown: TimeInterval = 10 * 60
    /// A reaction held while the panel is open shows if it closes within this.
    static let deferWindow: TimeInterval = 60
    /// Quiet before a new song makes Mochi curious.
    static let curiousQuiet: TimeInterval = 30 * 60
    /// Continuous music before Mochi grooves.
    static let grooveAfter: TimeInterval = 20 * 60
    /// Quiet that ends a listening session (one groove per session).
    static let sessionGap: TimeInterval = 10 * 60
    /// The shortest timer that counts as focus.
    static let focusTimer: TimeInterval = 15 * 60
    /// Consecutive focus days before Mochi is proud.
    static let streakDays = 3
    /// Unplugged at or below this, Mochi is worried.
    static let worriedLevel = 10
    static let focusDaysKey = "notch.mochi.focusDays"
    static let lastPinKey = "notch.mochi.lastPin"

    private let defaults: UserDefaults
    private let now: () -> Date
    private let calendar: Calendar
    private var fullChargeFired = false
    private var worryFired = false
    private var lastReaction: Date?
    private var deferred: (mood: MochiMood, text: String, at: Date)?
    /// When the music last stopped (or the rules began, with nothing playing).
    private var quietSince: Date
    /// When the current run of music began; nil while quiet.
    private var playingSince: Date?
    private var curiousArmed = false
    private var grooveFired = false

    init(defaults: UserDefaults, now: @escaping () -> Date = { .now }, calendar: Calendar = .current) {
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
        quietSince = now()
    }

    // MARK: Cooldown

    /// Ten minutes have passed since the last reaction (or there was none).
    var cooldownClear: Bool {
        guard let lastReaction else { return true }
        return now().timeIntervalSince(lastReaction) >= Self.cooldown
    }

    /// A reaction was shown: the cooldown starts now.
    func noteReaction() { lastReaction = now() }

    /// Holds a reaction that couldn't show yet (the panel is open). The
    /// latest one wins.
    func deferReaction(_ mood: MochiMood, text: String) {
        deferred = (mood, text, now())
    }

    /// The held reaction, once, if it is under a minute old.
    func takeDeferred() -> (mood: MochiMood, text: String)? {
        defer { deferred = nil }
        guard let deferred, now().timeIntervalSince(deferred.at) <= Self.deferWindow else { return nil }
        return (deferred.mood, deferred.text)
    }

    // MARK: Music (curious, groovy)

    /// Feed every play/pause. A run of music starts when playing begins
    /// after quiet; quiet starts when it stops.
    func musicChanged(playing: Bool) {
        let date = now()
        if playing {
            guard playingSince == nil else { return }
            let quiet = date.timeIntervalSince(quietSince)
            curiousArmed = quiet >= Self.curiousQuiet
            if quiet >= Self.sessionGap { grooveFired = false }
            playingSince = date
        } else {
            guard playingSince != nil else { return }
            playingSince = nil
            curiousArmed = false
            quietSince = date
        }
    }

    /// A new song started playing. True for the first song after 30
    /// minutes or more without music; never for the songs after it.
    func songStarted() -> Bool {
        musicChanged(playing: true)
        defer { curiousArmed = false }
        return curiousArmed
    }

    /// True once per listening session, when music has played for 20
    /// minutes without a break. Ask it now and then (the model's tick).
    func grooveDue() -> Bool {
        guard let playingSince, !grooveFired,
              now().timeIntervalSince(playingSince) >= Self.grooveAfter else { return false }
        grooveFired = true
        return true
    }

    /// The curious peek's line: the song's title without its "(Remastered)"
    /// or " - Live" tail, when that is short; otherwise "Ooh, music".
    static func curiousText(title: String?) -> String {
        var name = title ?? ""
        for mark in [" (", " [", " - ", " – ", " — "] {
            if let range = name.range(of: mark) { name = String(name[..<range.lowerBound]) }
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty || name.count > 16 ? "Ooh, music" : name
    }

    // MARK: Focus (focused, proud)

    /// A timer started: long enough to be a focus session?
    func focusTimerStarted(duration: TimeInterval) -> Bool {
        duration >= Self.focusTimer
    }

    /// A timer finished. A focus-length one marks today as a focus day
    /// (remembered under `focusDaysKey`); on the day's first, with this
    /// the third (or later) day in a row, the streak's length.
    func focusCompleted(duration: TimeInterval) -> Int? {
        guard duration >= Self.focusTimer else { return nil }
        let today = now()
        let key = Self.dayKey(today, calendar: calendar)
        var days = defaults.stringArray(forKey: Self.focusDaysKey) ?? []
        guard !days.contains(key) else { return nil }
        days.append(key)
        defaults.set(Array(days.suffix(60)), forKey: Self.focusDaysKey)
        let recorded = Set(days)
        var streak = 0
        var date = today
        while recorded.contains(Self.dayKey(date, calendar: calendar)) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return streak >= Self.streakDays ? streak : nil
    }

    // MARK: Shy

    /// True for the first pinned clipping of each calendar day (remembered).
    func firstPinToday() -> Bool {
        let day = Self.dayKey(now(), calendar: calendar)
        guard defaults.string(forKey: Self.lastPinKey) != day else { return false }
        defaults.set(day, forKey: Self.lastPinKey)
        return true
    }

    // MARK: Worried

    /// Feed every battery reading. True once when it is at or below 10% on
    /// battery; plugging in or climbing back above 10% re-arms it.
    func lowBatteryWorry(level: Int, pluggedIn: Bool) -> Bool {
        if pluggedIn || level > Self.worriedLevel {
            worryFired = false
            return false
        }
        guard !worryFired else { return false }
        worryFired = true
        return true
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
