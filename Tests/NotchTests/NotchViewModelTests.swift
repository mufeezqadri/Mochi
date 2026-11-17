import AppKit
import Testing
@testable import Notch

typealias Activity = NotchViewModel.Activity

@Suite("NotchViewModel.Activity")
struct ActivityTests {
    static let all: [Activity] = [
        .media, .timer, .trackChange("id"), .charging(80), .lowBattery(10), .timerDone,
        .volume(level: 0.5, muted: false), .device(name: "AirPods", symbol: "airpods", connected: true),
        .download(URL(fileURLWithPath: "/tmp/x.zip")),
    ]

    @Test("Priority order: low battery > timer done > charging > device > download > track > volume > timer > media")
    func priority() {
        let ordered: [Activity] = [
            .lowBattery(5), .timerDone, .charging(50), .device(name: "", symbol: "", connected: true),
            .download(URL(fileURLWithPath: "/x")), .trackChange(""), .volume(level: 0, muted: false), .timer, .media,
        ]
        let priorities = ordered.map(\.priority)
        #expect(priorities == priorities.sorted(by: >))
        #expect(Set(priorities).count == priorities.count)
    }

    @Test("Peek durations", arguments: [
        (Activity.lowBattery(5), 5.0), (.volume(level: 1, muted: false), 1.8), (.charging(1), 3), (.timerDone, 3.5),
        (.trackChange("x"), 2.5), (.download(URL(fileURLWithPath: "/x")), 2.5), (.device(name: "", symbol: "", connected: false), 2.5),
    ])
    func durations(activity: Activity, seconds: Double) {
        #expect(activity.duration == seconds)
    }

    @Test("Only low battery and timer done are urgent")
    func urgent() {
        #expect(Self.all.filter(\.isUrgent).map(\.kindID).sorted() == ["low", "timerDone"])
    }

    @Test("Same kind ignores payload; kind ids are unique")
    func sameKind() {
        #expect(Activity.volume(level: 0.1, muted: false).isSameKind(as: .volume(level: 0.9, muted: true)))
        #expect(Activity.charging(10).isSameKind(as: .charging(90)))
        #expect(Activity.trackChange("a").isSameKind(as: .trackChange("b")))
        #expect(!Activity.media.isSameKind(as: .timer))
        #expect(!Activity.charging(10).isSameKind(as: .lowBattery(10)))
        for a in Self.all {
            #expect(a.isSameKind(as: a))
            for b in Self.all where a.kindID != b.kindID { #expect(!a.isSameKind(as: b)) }
        }
        #expect(Set(Self.all.map(\.kindID)).count == Self.all.count)
    }
}

@Suite("NotchViewModel")
@MainActor
final class NotchViewModelTests {
    let scratch = ScratchDefaults()
    let pasteboard = makePrivatePasteboard()
    let model: NotchViewModel

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
        model.notchSize = CGSize(width: 185, height: 32)
    }

    isolated deinit {
        model.timers.cancelAll()
        pasteboard.releaseGlobally()
        scratch.tearDown()
    }

    // MARK: Activities

    @Test("Idle: no activity")
    func idle() {
        #expect(model.activity == nil)
        #expect(model.ongoingActivity == nil)
    }

    @Test("A running or paused timer is ongoing")
    func timerOngoing() {
        let id = model.timers.start(60)
        #expect(model.ongoingActivity == .timer)
        model.timers.pause(id)
        #expect(model.ongoingActivity == .timer)
        model.timers.cancel(id)
        #expect(model.ongoingActivity == nil)
    }

    @Test("Music is ongoing; a timer outranks it")
    func mediaVersusTimer() {
        model.nowPlaying.backend = .universal
        model.nowPlaying.apply(remoteUpdate(playing: true))
        #expect(model.ongoingActivity == .media)
        model.timers.start(60)
        #expect(model.ongoingActivity == .timer)
        model.nowPlaying.apply(remoteUpdate(playing: false))
        model.timers.cancelAll()
        #expect(model.ongoingActivity == nil) // paused music is quiet
    }

    @Test("A peek takes over, then ebbs back to the ongoing activity")
    func peekExpires() async {
        model.timers.start(60)
        model.pulse(.charging(80), seconds: 0.05)
        #expect(model.activity == .charging(80))
        #expect(await waitUntil { self.model.transientActivity == nil })
        #expect(model.activity == .timer)
    }

    @Test("Peeks use their own duration by default")
    func defaultDuration() async {
        model.pulse(.volume(level: 0.4, muted: false))
        try? await Task.sleep(for: .milliseconds(150))
        #expect(model.transientActivity != nil) // 1.8s hold
    }

    @Test("A lower-priority peek never interrupts a higher one")
    func lowerDoesNotInterrupt() {
        model.pulse(.charging(50))
        model.pulse(.volume(level: 0.2, muted: false))
        #expect(model.transientActivity == .charging(50))
        model.pulse(.trackChange("t"))
        #expect(model.transientActivity == .charging(50))
    }

    @Test("A higher-priority peek interrupts a lower one")
    func higherInterrupts() {
        model.pulse(.volume(level: 0.2, muted: false))
        model.pulse(.lowBattery(9))
        #expect(model.transientActivity == .lowBattery(9))
    }

    @Test("Same kind updates in place and restarts the hold")
    func sameKindUpdates() async {
        model.pulse(.volume(level: 0.2, muted: false), seconds: 0.15)
        try? await Task.sleep(for: .milliseconds(100))
        model.pulse(.volume(level: 0.6, muted: false), seconds: 0.15)
        #expect(model.transientActivity == .volume(level: 0.6, muted: false))
        try? await Task.sleep(for: .milliseconds(100))
        // The first hold would have ended by now; the second keeps it alive.
        #expect(model.transientActivity == .volume(level: 0.6, muted: false))
        #expect(await waitUntil { self.model.transientActivity == nil })
    }

    @Test("Expanded or suppressed: only urgent peeks get through", arguments: [true, false])
    func quietWhenBusy(expanded: Bool) {
        if expanded { model.isExpanded = true } else { model.isSuppressed = true }
        model.pulse(.volume(level: 0.5, muted: false))
        model.pulse(.trackChange("x"))
        model.pulse(.charging(40))
        #expect(model.transientActivity == nil)
        model.pulse(.timerDone)
        #expect(model.transientActivity == .timerDone)
        model.pulse(.lowBattery(4))
        #expect(model.transientActivity == .lowBattery(4))
    }

    // MARK: Sizes

    @Test("Wings breathe per activity")
    func wingWidths() {
        #expect(model.wingWidth == 42)
        #expect(model.wingWidth(for: .media) == 42)
        #expect(model.wingWidth(for: .charging(1)) == 42)
        #expect(model.wingWidth(for: .lowBattery(1)) == 42)
        #expect(model.wingWidth(for: .volume(level: 0, muted: false)) == 50)
        #expect(model.wingWidth(for: .timer) == 58)
        #expect(model.wingWidth(for: .timerDone) == 58)
        #expect(model.wingWidth(for: .trackChange("")) == 92)
        #expect(model.wingWidth(for: .device(name: "", symbol: "", connected: true)) == 92)
        #expect(model.wingWidth(for: .download(URL(fileURLWithPath: "/x"))) == 92)
        // A tall notch widens the base wing past the minimums.
        model.notchSize = CGSize(width: 200, height: 60)
        #expect(model.wingWidth(for: .volume(level: 0, muted: false)) == 70)
    }

    @Test("Collapsed size: notch + two wings + padding; just the notch when idle")
    func collapsedSize() {
        #expect(model.collapsedSize == CGSize(width: 185 + 16, height: 32))
        model.pulse(.trackChange("x"))
        #expect(model.collapsedSize == CGSize(width: 185 + 92 * 2 + 16, height: 32))
        model.pulse(.lowBattery(3))
        #expect(model.collapsedSize == CGSize(width: 185 + 42 * 2 + 16, height: 32))
    }

    @Test("Expanded size and currentSize follow isExpanded")
    func expandedSize() {
        #expect(model.expandedSize == CGSize(width: 660, height: 32 + 152))
        #expect(model.currentSize == model.collapsedSize)
        model.isExpanded = true
        #expect(model.currentSize == model.expandedSize)
    }

    @Test("Corner radii: notch vs floating island")
    func radii() {
        #expect(model.topRadius == 8)
        #expect(model.bottomRadius == 13)
        model.isFloatingIsland = true
        #expect(model.bottomRadius == 16) // capsule: height / 2
        model.isExpanded = true
        #expect(model.bottomRadius == 30)
        #expect(model.topRadius == 20)
        model.isFloatingIsland = false
        #expect(model.bottomRadius == 30)
    }

    @Test("Accent falls back to daylight without artwork")
    func accentFallback() {
        #expect(model.accent == model.daylight)
    }

    // MARK: Tabs

    @Test("Tab order and metadata")
    func tabs() {
        #expect(NotchViewModel.Tab.allCases == [.home, .shelf, .clipboard, .timer])
        #expect(NotchViewModel.Tab.allCases.map(\.title) == ["Home", "Shelf", "Clipboard", "Timer"])
        #expect(Set(NotchViewModel.Tab.allCases.map(\.symbol)).count == 4)
        #expect(NotchViewModel.Tab.allCases.map(\.id) == [0, 1, 2, 3])
    }

    @Test("switchTab cycles forward and wraps")
    func switchForward() {
        var seen: [NotchViewModel.Tab] = []
        for _ in 0..<5 {
            model.switchTab(by: 1)
            seen.append(model.tab)
        }
        #expect(seen == [.shelf, .clipboard, .timer, .home, .shelf])
    }

    @Test("switchTab backwards wraps from home to timer")
    func switchBackward() {
        model.switchTab(by: -1)
        #expect(model.tab == .timer)
        model.switchTab(by: -1)
        #expect(model.tab == .clipboard)
    }

    @Test("select jumps straight to a tab")
    func select() {
        model.select(.clipboard)
        #expect(model.tab == .clipboard)
        model.select(.clipboard)
        #expect(model.tab == .clipboard)
    }

    // MARK: Settings

    @Test("Peek toggles default to volume on, the permission ones off")
    func peekDefaults() {
        #expect(model.volumePeeks)
        #expect(!model.bluetoothPeeks)
        #expect(!model.downloadPeeks)
    }

    @Test("Peek toggles are read from and written to the injected defaults")
    func peekPersistence() {
        model.volumePeeks = false
        #expect(scratch.defaults.object(forKey: "notch.peek.volume") as? Bool == false)
        scratch.defaults.set(true, forKey: "notch.peek.bluetooth")
        scratch.defaults.set(true, forKey: "notch.peek.downloads")
        let reloaded = NotchViewModel(defaults: scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied)
        #expect(!reloaded.volumePeeks)
        #expect(reloaded.bluetoothPeeks)
        #expect(reloaded.downloadPeeks)
    }
}
