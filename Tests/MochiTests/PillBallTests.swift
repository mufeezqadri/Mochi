import AppKit
import Foundation
import Testing
@testable import Mochi

// MARK: - Fakes

/// Timers the test fires by hand: `advance` moves time and runs whatever is due.
@MainActor
final class ManualTimers {
    private(set) var now: TimeInterval = 0
    private var pending: [(id: Int, at: TimeInterval, action: @MainActor () -> Void)] = []
    private var nextID = 0

    /// How many timers are waiting.
    var count: Int { pending.count }

    func schedule(_ after: TimeInterval, _ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        nextID += 1
        let id = nextID
        pending.append((id, now + after, action))
        return { [weak self] in self?.pending.removeAll { $0.id == id } }
    }

    func advance(_ seconds: TimeInterval) {
        now += seconds
        while let due = pending.filter({ $0.at <= now }).min(by: { $0.at < $1.at }) {
            pending.removeAll { $0.id == due.id }
            due.action()
        }
    }
}

/// A value closures can share and change.
@MainActor
final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

// MARK: - Idle rules

@Suite("Idle collapse")
@MainActor
struct IdleCollapseTests {
    let timers = ManualTimers()

    private func make() -> (IdleCollapse, () -> Int) {
        let collapses = Box(0)
        let idle = IdleCollapse(delay: 25, schedule: timers.schedule) { collapses.value += 1 }
        return (idle, { collapses.value })
    }

    private var quiet: IdleCollapse.Signals { IdleCollapse.Signals(isOpen: true) }

    @Test func theDelayIsAFewTensOfSeconds() {
        #expect((20...30).contains(IdleCollapse.delay))
    }

    @Test func aQuietPillCollapsesAfterTheDelay() {
        let (idle, collapses) = make()
        idle.signals = quiet
        timers.advance(24.9)
        #expect(collapses() == 0)
        timers.advance(0.1)
        #expect(collapses() == 1)
        #expect(!idle.isCounting)
    }

    @Test func nothingCountsWhileThePillIsntOut() {
        let (idle, collapses) = make()
        idle.signals = IdleCollapse.Signals(isOpen: false)
        timers.advance(100)
        #expect(collapses() == 0)
        #expect(timers.count == 0)
    }

    @Test func typingHoldsItOpenAndClearingStartsTheWaitAgain() {
        let (idle, collapses) = make()
        idle.signals = quiet
        timers.advance(20)
        idle.signals.hasDraft = true
        timers.advance(100)
        #expect(collapses() == 0)
        idle.signals.hasDraft = false
        timers.advance(24)
        #expect(collapses() == 0)
        timers.advance(1)
        #expect(collapses() == 1)
    }

    @Test func hoveringHoldsItOpen() {
        let (idle, collapses) = make()
        idle.signals = quiet
        idle.signals.hovering = true
        timers.advance(100)
        #expect(collapses() == 0)
        idle.signals.hovering = false
        timers.advance(25)
        #expect(collapses() == 1)
    }

    @Test func aFreshAnswerGetsTheWholeDelayAfterItFinishes() {
        let (idle, collapses) = make()
        idle.signals = quiet
        timers.advance(10)
        idle.signals.isBusy = true
        timers.advance(60)
        #expect(collapses() == 0)
        idle.signals.isBusy = false
        timers.advance(24)
        #expect(collapses() == 0)
        timers.advance(1)
        #expect(collapses() == 1)
    }

    @Test func settingsAndDraggingHoldItOpen() {
        let (idle, collapses) = make()
        idle.signals = IdleCollapse.Signals(isOpen: true, settingsOpen: true)
        timers.advance(100)
        idle.signals = IdleCollapse.Signals(isOpen: true, dragging: true)
        timers.advance(100)
        #expect(collapses() == 0)
    }

    @Test func somethingHappeningStartsTheWaitAgain() {
        let (idle, collapses) = make()
        idle.signals = quiet
        timers.advance(20)
        idle.nudge()
        timers.advance(20)
        #expect(collapses() == 0)
        timers.advance(5)
        #expect(collapses() == 1)
    }

    @Test func aNudgeWhileBusyDoesNothing() {
        let (idle, _) = make()
        idle.signals = IdleCollapse.Signals(isOpen: true, isBusy: true)
        idle.nudge()
        #expect(!idle.isCounting)
        #expect(timers.count == 0)
    }

    @Test func onlyOneTimerAtATime() {
        let (idle, collapses) = make()
        idle.signals = quiet
        idle.nudge()
        idle.nudge()
        #expect(timers.count == 1)
        timers.advance(25)
        #expect(collapses() == 1)
    }
}

// MARK: - Flow: pill, ball, notch

@Suite("Pill and ball")
@MainActor
struct PillFlowTests {
    let scratch = ScratchDefaults()
    let timers = ManualTimers()

    private func make(listener: SpeechListener? = nil) -> (PillFlow, ControlledBrain, Recorder) {
        let brain = ControlledBrain()
        let settings = PillSettings(defaults: scratch.defaults, secrets: MemorySecretStore("k"))
        let model = PillModel(settings: settings, appleStatus: { .unsupported }, makeBrain: { kind, _ in
            kind == brain.kind ? brain : nil
        }, listener: listener, handOff: { _, _ in true })
        let flow = PillFlow(model: model, defaults: scratch.defaults, idleDelay: 25, schedule: timers.schedule)
        let recorder = Recorder()
        flow.perform = { [recorder] effect in
            recorder.effects.append(effect)
            // The window arrives in the notch at once.
            if case .close = effect { recorder.closing = true }
        }
        return (flow, brain, recorder)
    }

    @MainActor final class Recorder {
        var effects: [PillFlow.Effect] = []
        var closing = false
    }

    /// Asks a question and lets the whole answer arrive.
    private func converse(_ flow: PillFlow, _ brain: ControlledBrain) async {
        flow.model.ask("Cat names?")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Mochi")
        brain.finish()
        #expect(await waitUntil { flow.model.history.count == 1 && flow.model.phase == .idle })
        // The flow sees model changes a moment later.
        #expect(await waitUntil { flow.idle.isCounting })
    }

    @Test func summoningOpensFromTheNotch() {
        let (flow, _, recorder) = make()
        flow.summon(focus: true)
        #expect(flow.stage == .pill)
        #expect(flow.model.isOpen)
        #expect(recorder.effects == [.open(focus: true)])
        scratch.tearDown()
    }

    @Test func minimizingKeepsTheConversation() async {
        let (flow, brain, recorder) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        flow.model.draft = ""
        flow.minimize()
        #expect(flow.stage == .ball)
        #expect(recorder.effects.last == .minimize)
        #expect(flow.model.isOpen)
        #expect(flow.model.history == [ChatTurn(question: "Cat names?", answer: "Mochi")])
        #expect(flow.model.question == "Cat names?")
        #expect(flow.model.answer == "Mochi")
        scratch.tearDown()
    }

    @Test func closingForgetsTheConversationOnceBackInTheNotch() async {
        let (flow, brain, recorder) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        flow.close()
        #expect(flow.stage == .hidden)
        #expect(recorder.effects.last == .close(fromBall: false))
        flow.finishClose()
        #expect(!flow.model.isOpen)
        #expect(flow.model.history.isEmpty)
        #expect(flow.model.question.isEmpty && flow.model.answer.isEmpty)
        scratch.tearDown()
    }

    @Test func closingTheBallForgetsTheConversationToo() async {
        let (flow, brain, recorder) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        flow.minimize()
        flow.close()
        #expect(flow.stage == .hidden)
        #expect(recorder.effects.last == .close(fromBall: true))
        flow.finishClose()
        #expect(flow.model.history.isEmpty)
        scratch.tearDown()
    }

    @Test func summonedAgainWhileDriftingBackKeepsIt() async {
        let (flow, brain, _) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        flow.close()
        flow.summon(focus: true)
        // The old drift finishes late; it mustn't wipe the reopened pill.
        flow.finishClose()
        #expect(flow.stage == .pill)
        #expect(flow.model.history.count == 1)
        scratch.tearDown()
    }

    @Test func tappingTheBallBringsThePillBackFocused() async {
        let (flow, brain, recorder) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        flow.minimize()
        flow.ballTapped()
        #expect(flow.stage == .pill)
        #expect(recorder.effects.last == .expand(focus: true))
        #expect(flow.model.question == "Cat names?" && flow.model.answer == "Mochi")
        scratch.tearDown()
    }

    @Test func aBallTapWithoutABallDoesNothing() {
        let (flow, _, recorder) = make()
        flow.ballTapped()
        #expect(flow.stage == .hidden)
        flow.summon(focus: false)
        flow.ballTapped()
        #expect(recorder.effects == [.open(focus: false)])
        scratch.tearDown()
    }

    @Test func theBallOnlyEverComesFromAnOpenPill() {
        let (flow, _, recorder) = make()
        flow.minimize()
        timers.advance(1000)
        #expect(flow.stage == .hidden)
        #expect(recorder.effects.isEmpty)
        scratch.tearDown()
    }

    @Test func shortcutWhileTheBallShowsOpensFromTheBall() async {
        let (flow, brain, recorder) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        flow.minimize()
        flow.shortcutTapped()
        #expect(flow.stage == .pill)
        #expect(recorder.effects.last == .expand(focus: true))
        #expect(flow.model.history.count == 1)
        scratch.tearDown()
    }

    @Test func holdingTheShortcutOnTheBallOpensItToListen() {
        let listener = FakeListener(access: .granted)
        let (flow, _, recorder) = make(listener: listener)
        flow.summon(focus: true)
        flow.minimize()
        flow.holdBegan()
        #expect(flow.stage == .pill)
        #expect(recorder.effects.last == .expand(focus: false))
        #expect(flow.model.phase == .listening)
        scratch.tearDown()
    }

    @Test func menuAndWidgetOpenFromTheBallToo() {
        let (flow, _, recorder) = make()
        flow.summon(focus: true)
        flow.minimize()
        flow.summon(focus: true)
        #expect(recorder.effects.last == .expand(focus: true))
        scratch.tearDown()
    }

    @Test func shortcutStillOpensClosesAndFocusesThePill() {
        let (flow, _, recorder) = make()
        let hasKeyboard = Box(false)
        flow.pillHasKeyboard = { hasKeyboard.value }
        flow.shortcutTapped()
        #expect(recorder.effects == [.open(focus: true)])
        // Out but without the keyboard: take it.
        flow.shortcutTapped()
        #expect(recorder.effects.last == .focusField)
        // Empty and focused: put it away.
        hasKeyboard.value = true
        flow.shortcutTapped()
        #expect(recorder.effects.last == .close(fromBall: false))
        #expect(flow.stage == .hidden)
        scratch.tearDown()
    }

    @Test func idlePillTucksIntoTheBallAndKeepsTheConversation() async {
        let (flow, brain, recorder) = make()
        flow.summon(focus: true)
        await converse(flow, brain)
        timers.advance(24)
        #expect(flow.stage == .pill)
        timers.advance(1)
        #expect(flow.stage == .ball)
        #expect(recorder.effects.last == .minimize)
        #expect(flow.model.history.count == 1)
        scratch.tearDown()
    }

    @Test func neverCollapsesWhileAnAnswerStreams() async {
        let (flow, brain, _) = make()
        flow.summon(focus: true)
        flow.model.ask("Long one")
        #expect(await waitUntil { brain.calls.count == 1 })
        brain.send("Part")
        #expect(await waitUntil { flow.model.phase == .answering })
        timers.advance(100)
        #expect(flow.stage == .pill)
        brain.finish()
        #expect(await waitUntil { flow.model.phase == .idle && flow.idle.isCounting })
        // The fresh answer gets the whole delay to be read.
        timers.advance(24)
        #expect(flow.stage == .pill)
        timers.advance(1)
        #expect(flow.stage == .ball)
        scratch.tearDown()
    }

    @Test func neverCollapsesWhileTyping() async {
        let (flow, _, _) = make()
        flow.summon(focus: true)
        flow.model.draft = "what's a"
        #expect(await waitUntil { !flow.idle.isCounting })
        timers.advance(100)
        #expect(flow.stage == .pill)
        flow.model.draft = ""
        #expect(await waitUntil { flow.idle.isCounting })
        timers.advance(25)
        #expect(flow.stage == .ball)
        scratch.tearDown()
    }

    @Test func neverCollapsesUnderThePointerOrWithSettingsOrWhileDragged() {
        let (flow, _, _) = make()
        flow.summon(focus: true)
        flow.hovering = true
        timers.advance(100)
        flow.hovering = false
        flow.settingsOpen = true
        timers.advance(100)
        flow.settingsOpen = false
        flow.dragging = true
        timers.advance(100)
        #expect(flow.stage == .pill)
        flow.dragging = false
        timers.advance(25)
        #expect(flow.stage == .ball)
        scratch.tearDown()
    }

    @Test func pointerStillOverThePillWhenTheTimeComesWaitsAgain() {
        let (flow, _, _) = make()
        let over = Box(true)
        flow.pointerOverPill = { over.value }
        flow.summon(focus: true)
        timers.advance(25)
        #expect(flow.stage == .pill)
        over.value = false
        timers.advance(25)
        #expect(flow.stage == .ball)
        scratch.tearDown()
    }

    @Test func theBallDoesntCountDown() {
        let (flow, _, _) = make()
        flow.summon(focus: true)
        flow.minimize()
        #expect(!flow.idle.isCounting)
        flow.close()
        #expect(!flow.idle.isCounting)
        scratch.tearDown()
    }

    // MARK: Placement

    @Test func theBallAndThePillShareOneRememberedSpot() {
        let (flow, _, _) = make()
        flow.moved(to: CGPoint(x: 900, y: 500), display: "D1")
        #expect(PillPlacementStore.load(from: scratch.defaults) == PillPlacement(display: "D1", point: CGPoint(x: 900, y: 500)))
        let screens = [PillPlacementStore.Screen(id: "D1", visible: CGRect(x: 0, y: 0, width: 1440, height: 875))]
        let pill = flow.spot(screens: screens, fallback: .zero,
                             size: CGSize(width: PillMetrics.width, height: PillMetrics.restingHeight))
        let ball = flow.spot(screens: screens, fallback: .zero, size: BallMetrics.size)
        #expect(pill == CGPoint(x: 900, y: 500))
        #expect(ball == pill)
        scratch.tearDown()
    }

    @Test func debugPlacementIsNotSaved() {
        let (flow, _, _) = make()
        flow.persistsPlacement = false
        flow.moved(to: CGPoint(x: 900, y: 500), display: "D1")
        #expect(PillPlacementStore.load(from: scratch.defaults) == nil)
        scratch.tearDown()
    }

    @Test func aBallInTheCornerFitsButThePillMovesInToFit() {
        let (flow, _, _) = make()
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        // Low in the corner: room for the ball, not for the pill below it.
        flow.moved(to: CGPoint(x: 1420, y: 44), display: "D1")
        let screens = [PillPlacementStore.Screen(id: "D1", visible: visible)]
        let ball = flow.spot(screens: screens, fallback: .zero, size: BallMetrics.size)
        let pill = flow.spot(screens: screens, fallback: .zero,
                             size: CGSize(width: PillMetrics.width, height: PillMetrics.restingHeight))
        #expect(ball == CGPoint(x: 1420, y: 44))
        #expect(pill.x == 1440 - PillMetrics.width / 2)
        #expect(pill.y == PillMetrics.restingHeight)
        scratch.tearDown()
    }
}

// MARK: - Ball geometry and face

@Suite("Ball geometry")
@MainActor
struct BallGeometryTests {
    @Test func isASmallRoundBall() {
        #expect((36...44).contains(BallMetrics.diameter))
        #expect(BallMetrics.size.width == BallMetrics.diameter)
    }

    @Test func hangsFromTheSharedSpotLikeThePill() {
        let anchor = CGPoint(x: 500, y: 700)
        let frame = BallMetrics.windowFrame(anchor: anchor)
        let center = BallMetrics.center(anchor: anchor)
        #expect(center == CGPoint(x: 500, y: 700 - BallMetrics.diameter / 2))
        #expect(frame.midX == center.x)
        #expect(frame.midY == center.y)
        #expect(frame.width >= BallMetrics.diameter + 2 * 16)
        #expect(BallMetrics.anchor(center: center) == anchor)
        // Whole points, always the same size (no 89-point windows).
        let odd = BallMetrics.windowFrame(anchor: CGPoint(x: 500.4, y: 700.6))
        #expect(odd.width == BallMetrics.windowSide && odd.origin.x == odd.origin.x.rounded())
    }

    @Test func eyesFollowANearbyPointerALittle() {
        let center = CGPoint(x: 100, y: 100)
        let right = BallMetrics.gaze(from: center, to: CGPoint(x: 180, y: 100))
        #expect(right.dx > 0.9 && abs(right.dy) < 0.01)
        // AppKit's y goes up; the view's goes down.
        let above = BallMetrics.gaze(from: center, to: CGPoint(x: 100, y: 160))
        #expect(above.dy < -0.5)
        let close = BallMetrics.gaze(from: center, to: CGPoint(x: 105, y: 100))
        #expect(close.dx > 0 && close.dx < 0.5)
        let far = BallMetrics.gaze(from: center, to: CGPoint(x: 100 + BallMetrics.noticeRadius + 1, y: 100))
        #expect(far == .zero)
        #expect(BallMetrics.isOver(CGPoint(x: 110, y: 110), center: center))
        #expect(!BallMetrics.isOver(CGPoint(x: 130, y: 100), center: center))
    }

    @Test func faceFollowsWhatsHappening() {
        #expect(BallFace.mood(busy: true, hovering: true) == .thinking)
        #expect(BallFace.mood(busy: false, hovering: true) == .delighted)
        #expect(BallFace.mood(busy: false, hovering: false) == .content)
    }
}

// MARK: - Ball window: tap vs drag

@Suite("Ball clicks")
@MainActor
struct BallPanelTests {
    private func ball() -> PillPanel {
        let panel = PillPanel(takesKeyboard: false)
        panel.setFrame(CGRect(x: 0, y: 0, width: 88, height: 88), display: false)
        panel.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 88, height: 88))
        return panel
    }

    private func send(_ type: NSEvent.EventType, _ point: NSPoint, to panel: NSWindow, flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: flags, timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        )!
        panel.sendEvent(event)
    }

    @Test func neverTakesTheKeyboard() {
        #expect(!ball().canBecomeKey)
        #expect(PillPanel().canBecomeKey)
    }

    @Test func aClickIsATap() {
        let panel = ball()
        var taps = 0
        var drags: [Bool] = []
        panel.onClick = { taps += 1 }
        panel.onDrag = { drags.append($0) }
        send(.leftMouseDown, NSPoint(x: 44, y: 44), to: panel)
        send(.leftMouseDragged, NSPoint(x: 45, y: 45), to: panel)
        send(.leftMouseUp, NSPoint(x: 45, y: 45), to: panel)
        #expect(taps == 1)
        #expect(drags.isEmpty)
    }

    @Test func remembersWhereThePressWentDown() {
        let panel = ball()
        panel.onDrag = { _ in }
        send(.leftMouseDown, NSPoint(x: 40, y: 30), to: panel)
        #expect(panel.pressLocation == panel.convertPoint(toScreen: NSPoint(x: 40, y: 30)))
    }

    @Test func aDragIsNotATap() {
        let panel = ball()
        var taps = 0
        var drags: [Bool] = []
        panel.onClick = { taps += 1 }
        panel.onDrag = { drags.append($0) }
        send(.leftMouseDown, NSPoint(x: 44, y: 44), to: panel)
        send(.leftMouseDragged, NSPoint(x: 60, y: 44), to: panel)
        send(.leftMouseDragged, NSPoint(x: 90, y: 50), to: panel)
        send(.leftMouseUp, NSPoint(x: 90, y: 50), to: panel)
        #expect(taps == 0)
        #expect(drags == [false, false, true])
    }

    @Test func rightClickOrControlClickAsksForTheMenu() {
        let panel = ball()
        var menus = 0
        var taps = 0
        panel.onContextMenu = { _ in menus += 1 }
        panel.onClick = { taps += 1 }
        send(.rightMouseDown, NSPoint(x: 44, y: 44), to: panel)
        send(.leftMouseDown, NSPoint(x: 44, y: 44), to: panel, flags: .control)
        send(.leftMouseUp, NSPoint(x: 44, y: 44), to: panel, flags: .control)
        #expect(menus == 2)
        #expect(taps == 0)
    }

    @Test func thePillItselfHasNoTap() {
        // The pill's own clicks go to its controls; no onClick is set there.
        let panel = PillPanel()
        panel.setFrame(CGRect(x: 0, y: 0, width: 300, height: 120), display: false)
        panel.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 120))
        #expect(panel.onClick == nil)
    }
}
