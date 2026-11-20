import CoreMedia
import Foundation
import Testing
@testable import Mochi

// MARK: - Fakes

/// Records what the model asks of it; never captures anything.
@MainActor
final class FakeRecorderEngine: ScreenRecorderEngine {
    var onInterruption: ((RecordingInterruption) -> Void)?
    var started: [(request: RecordingRequest, url: URL)] = []
    var paused = 0
    var resumed = 0
    var finished = 0
    var cancelled = 0
    var startError: Error?
    var finishError: Error?
    var windowList: [WindowChoice] = []

    func start(_ request: RecordingRequest, finalURL url: URL) async throws {
        started.append((request, url))
        if let startError { throw startError }
    }

    func pause() { paused += 1 }
    func resume() { resumed += 1 }

    func finish() async throws -> URL {
        finished += 1
        if let finishError { throw finishError }
        return started.last?.url ?? URL(fileURLWithPath: "/nowhere.mp4")
    }

    func cancel() async { cancelled += 1 }

    func windows() async throws -> [WindowChoice] { windowList }
}

/// Permissions as the test sets them. A request grants what `grants` says.
@MainActor
final class FakeRecorderPermissions: RecorderPermissionChecking {
    var states: [RecorderPermission: PermissionState] = [.screen: .granted, .microphone: .granted, .camera: .granted]
    var grants: [RecorderPermission: Bool] = [:]
    var requested: [RecorderPermission] = []

    func state(of permission: RecorderPermission) -> PermissionState {
        states[permission] ?? .undetermined
    }

    func request(_ permission: RecorderPermission) async -> Bool {
        requested.append(permission)
        let granted = grants[permission] ?? false
        states[permission] = granted ? .granted : .denied
        return granted
    }
}

/// A recorder wired to fakes: a test clock, a temp folder, plenty of disk,
/// and a countdown that doesn't wait.
@MainActor
final class RecorderHarness {
    let scratch = ScratchDefaults()
    let engine = FakeRecorderEngine()
    let permissions = FakeRecorderPermissions()
    let clock = TestClock()
    let folder: URL
    var free: Int64? = 50_000_000_000
    var sleeps: [Duration] = []
    var finishedResults: [RecordingResult] = []
    /// Every distinct phase in order.
    var phases: [RecorderPhase] = []
    let recorder: RecorderModel

    init(waits: Bool = false) throws {
        folder = try makeTemporaryDirectory()
        let settings = RecorderSettings(defaults: scratch.defaults)
        var harness: RecorderHarness?
        recorder = RecorderModel(
            settings: settings,
            engine: engine,
            permissions: permissions,
            folder: { [folder] in folder },
            now: { harness?.clock.now ?? Date() },
            freeSpace: { _ in harness?.free },
            sleep: { duration in
                harness?.sleeps.append(duration)
                if waits { try await Task.sleep(for: .seconds(30)) }
            },
            diskCheckInterval: 0
        )
        harness = self
        recorder.defaultDisplay = { 7 }
        recorder.onChange = { [weak self] in
            guard let self else { return }
            if phases.last != recorder.phase { phases.append(recorder.phase) }
        }
        recorder.onFinished = { [weak self] in self?.finishedResults.append($0) }
    }

    func tearDown() {
        scratch.tearDown()
        removeTemporaryDirectory(folder)
    }

    /// Opens setup and starts; waits until the recording runs (or settles).
    @discardableResult
    func startRecording() async -> Bool {
        recorder.openSetup()
        recorder.begin()
        return await waitUntil { self.recorder.phase == .recording }
    }
}

// MARK: - State machine

@Suite("Recorder state machine")
@MainActor
final class RecorderStateMachineTests {
    let h: RecorderHarness

    init() throws {
        h = try RecorderHarness()
        h.recorder.settings.microphoneOn = false
    }

    isolated deinit { h.tearDown() }

    @Test func fullLifecycle() async throws {
        #expect(h.recorder.phase == .idle)
        #expect(await h.startRecording())
        #expect(h.phases == [.setup, .countdown(3), .countdown(2), .countdown(1), .recording])
        #expect(h.sleeps == [.seconds(1), .seconds(1), .seconds(1)])
        #expect(h.engine.started.count == 1)

        h.clock.advance(10)
        h.recorder.pause()
        #expect(h.recorder.phase == .paused)
        #expect(h.engine.paused == 1)
        h.clock.advance(5)
        #expect(h.recorder.elapsed(at: h.clock.now) == 10)
        h.recorder.resume()
        #expect(h.recorder.phase == .recording)
        #expect(h.engine.resumed == 1)
        h.clock.advance(2)
        #expect(h.recorder.elapsed(at: h.clock.now) == 12)

        await h.recorder.stop()
        let url = try #require(h.engine.started.first?.url)
        #expect(h.recorder.phase == .done(RecordingResult(url: url, duration: 12, note: nil)))
        #expect(h.phases.suffix(4) == [.paused, .recording, .finishing, .done(RecordingResult(url: url, duration: 12, note: nil))])
        #expect(h.finishedResults.map(\.url) == [url])
        #expect(url.deletingLastPathComponent() == h.folder)

        h.recorder.dismissResult()
        #expect(h.recorder.phase == .idle)
    }

    @Test func requestCarriesTheChoices() async throws {
        h.recorder.settings.microphoneOn = true
        h.recorder.settings.microphoneID = "mic-1"
        h.recorder.settings.systemAudioOn = false
        h.recorder.settings.cameraOn = true
        h.recorder.keptWindows = { [42] }
        #expect(await h.startRecording())
        let request = try #require(h.engine.started.first?.request)
        #expect(request.target == .display(7))
        #expect(request.microphoneID == "mic-1")
        #expect(!request.systemAudio)
        #expect(request.keepWindowIDs == [42])
        #expect(h.recorder.target == .display(7))
    }

    @Test func defaultMicrophoneAndNoCamera() async throws {
        h.recorder.settings.microphoneOn = true
        h.recorder.keptWindows = { [42] }
        #expect(await h.startRecording())
        let request = try #require(h.engine.started.first?.request)
        #expect(request.microphoneID == "")      // the system's default input
        #expect(request.systemAudio)
        #expect(request.keepWindowIDs.isEmpty)   // no camera, no kept windows
    }

    @Test func microphoneOffRecordsNoMicrophone() async throws {
        #expect(await h.startRecording())
        #expect(h.engine.started.first?.request.microphoneID == nil)
    }

    @Test func chosenDisplayWins() async throws {
        h.recorder.openSetup()
        h.recorder.displayID = 3
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .recording })
        #expect(h.engine.started.first?.request.target == .display(3))
    }

    @Test func cancelClosesSetup() {
        h.recorder.openSetup()
        #expect(h.recorder.phase == .setup)
        h.recorder.cancel()
        #expect(h.recorder.phase == .idle)
        #expect(h.engine.started.isEmpty)
    }

    @Test func pauseAndResumeOnlyWhereTheyMakeSense() async {
        h.recorder.pause()
        h.recorder.resume()
        #expect(h.engine.paused == 0 && h.engine.resumed == 0)
        #expect(await h.startRecording())
        h.recorder.resume()
        #expect(h.engine.resumed == 0)
        h.recorder.togglePause()
        #expect(h.recorder.phase == .paused)
        h.recorder.pause()
        #expect(h.engine.paused == 1)
        h.recorder.togglePause()
        #expect(h.recorder.phase == .recording)
    }

    @Test func setupDoesNotOpenWhileRecording() async {
        #expect(await h.startRecording())
        h.recorder.openSetup()
        #expect(h.recorder.phase == .recording)
    }

    @Test func discardThrowsTheRecordingAway() async {
        #expect(await h.startRecording())
        await h.recorder.discard()
        #expect(h.recorder.phase == .idle)
        #expect(h.engine.cancelled == 1)
        #expect(h.engine.finished == 0)
        #expect(h.finishedResults.isEmpty)
    }

    @Test func pausedRecordingStopsToo() async {
        #expect(await h.startRecording())
        h.clock.advance(3)
        h.recorder.pause()
        h.clock.advance(60)
        await h.recorder.stop()
        guard case .done(let result) = h.recorder.phase else {
            Issue.record("expected done, got \(h.recorder.phase)")
            return
        }
        #expect(result.duration == 3)
    }

    @Test func notEnoughSpaceFailsBeforeTheCountdown() async {
        h.free = 100_000_000
        h.recorder.openSetup()
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .failed(.notEnoughSpace(available: 100_000_000)) })
        #expect(h.sleeps.isEmpty)
        #expect(h.engine.started.isEmpty)
    }

    @Test func engineStartFailure() async {
        h.engine.startError = RecordingFailure.sourceUnavailable
        h.recorder.openSetup()
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .failed(.sourceUnavailable) })
        h.recorder.openSetup()
        #expect(h.recorder.phase == .setup)      // Try Again
    }

    @Test func finishFailure() async {
        #expect(await h.startRecording())
        h.engine.finishError = RecordingFailure.nothingRecorded
        await h.recorder.stop()
        #expect(h.recorder.phase == .failed(.nothingRecorded))
        #expect(h.finishedResults.isEmpty)
    }

    @Test func diskFullErrorsMapToNotEnoughSpace() {
        let posix = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        #expect(RecorderModel.failure(from: posix) == .notEnoughSpace(available: 0))
        let cocoa = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        #expect(RecorderModel.failure(from: cocoa) == .notEnoughSpace(available: 0))
        let other = NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "Boom"])
        #expect(RecorderModel.failure(from: other) == .captureFailed("Boom"))
    }

    // MARK: Interruptions

    @Test func lostDisplayKeepsWhatWasRecorded() async {
        #expect(await h.startRecording())
        h.clock.advance(4)
        h.engine.onInterruption?(.sourceLost)
        #expect(await waitUntil { if case .done = self.h.recorder.phase { true } else { false } })
        guard case .done(let result) = h.recorder.phase else { return }
        #expect(result.note == RecordingInterruption.sourceLost.note)
        #expect(result.duration == 4)
        #expect(h.engine.finished == 1)
    }

    @Test func lowDiskStopsAndSaves() async {
        #expect(await h.startRecording())
        h.recorder.checkDiskSpace()
        #expect(h.recorder.phase == .recording)
        h.free = 50_000_000
        h.recorder.checkDiskSpace()
        #expect(await waitUntil { if case .done = self.h.recorder.phase { true } else { false } })
        guard case .done(let result) = h.recorder.phase else { return }
        #expect(result.note == RecordingInterruption.diskFull.note)
    }

    @Test func interruptionWhileIdleIsIgnored() {
        h.recorder.interrupted(.sourceLost)
        h.recorder.checkDiskSpace()
        #expect(h.recorder.phase == .idle)
        #expect(h.engine.finished == 0)
    }

    // MARK: Shortcut

    @Test func shortcutWalksThePhases() async {
        h.recorder.shortcutPressed()
        #expect(h.recorder.phase == .setup)
        h.recorder.shortcutPressed()      // Start
        #expect(await waitUntil { self.h.recorder.phase == .recording })
        h.recorder.shortcutPressed()      // Stop
        #expect(await waitUntil { if case .done = self.h.recorder.phase { true } else { false } })
        h.recorder.shortcutPressed()      // A new one
        #expect(h.recorder.phase == .setup)
    }

    // MARK: Sources

    @Test func windowModeNeedsAWindow() async {
        let window = WindowChoice(id: 99, appName: "Safari", title: "Apple", displayID: 1)
        h.engine.windowList = [window]
        h.recorder.openSetup()
        h.recorder.setMode(.window)
        #expect(await waitUntil { self.h.recorder.windows == [window] })
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.message != nil })
        #expect(h.recorder.phase == .setup)
        #expect(h.engine.started.isEmpty)

        h.recorder.chooseWindow(window)
        #expect(h.recorder.message == nil)
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .recording })
        #expect(h.engine.started.first?.request.target == .window(99))
    }

    @Test func windowListAsksForScreenRecording() async {
        h.permissions.states[.screen] = .denied
        h.recorder.openSetup()
        h.recorder.setMode(.window)
        #expect(await waitUntil { self.h.recorder.help == .screen })
        #expect(h.recorder.windows.isEmpty)
    }

    @Test func areaModeAsksForAnArea() async {
        let area = CaptureArea(displayID: 2, rect: CGRect(x: 10, y: 20, width: 300, height: 200))
        var offered: [CGDirectDisplayID?] = []
        var answer: CaptureArea?
        h.recorder.chooseArea = { id in
            offered.append(id)
            return answer
        }
        h.recorder.settings.mode = .area
        h.recorder.openSetup()
        h.recorder.begin()
        #expect(await waitUntil { offered.count == 1 })
        #expect(await waitUntil { !self.h.recorder.isChoosingArea })
        #expect(h.recorder.phase == .setup)     // Esc: back to setup
        #expect(h.sleeps.isEmpty)

        answer = area
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .recording })
        #expect(h.engine.started.first?.request.target == .area(area))
        #expect(h.recorder.target?.displayID == 2)
    }

    // MARK: Permissions

    @Test func refusedScreenRecordingExplains() async {
        h.permissions.states[.screen] = .denied
        h.recorder.openSetup()
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.help == .screen })
        #expect(h.recorder.phase == .setup)
        #expect(h.engine.started.isEmpty)
        #expect(h.permissions.requested.isEmpty)      // denied: no prompt, just help
    }

    @Test func firstStartAsksForScreenRecording() async {
        h.permissions.states[.screen] = .undetermined
        h.permissions.grants[.screen] = true
        #expect(await h.startRecording())
        #expect(h.permissions.requested == [.screen])
    }

    @Test func microphoneIsAskedForOnlyWhenOn() async {
        h.permissions.states[.microphone] = .undetermined
        #expect(await h.startRecording())
        #expect(h.permissions.requested.isEmpty)
    }

    @Test func refusedMicrophoneExplains() async {
        h.recorder.settings.microphoneOn = true
        h.permissions.states[.microphone] = .undetermined
        h.permissions.grants[.microphone] = false
        h.recorder.openSetup()
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.help == .microphone })
        #expect(h.recorder.phase == .setup)
        #expect(h.permissions.requested == [.microphone])
    }

    @Test func turningTheMicrophoneOnAsksRightAway() async {
        h.permissions.states[.microphone] = .undetermined
        h.permissions.grants[.microphone] = true
        h.recorder.openSetup()
        h.recorder.setMicrophone(true)
        #expect(await waitUntil { self.h.permissions.requested == [.microphone] })
        #expect(h.recorder.help == nil)
        h.recorder.setMicrophone(false)
        #expect(!h.recorder.settings.microphoneOn)
    }

    @Test func refusedCameraExplainsAndHidesTheBubble() async {
        h.permissions.states[.camera] = .denied
        h.recorder.openSetup()
        h.recorder.setCamera(true)
        #expect(await waitUntil { self.h.recorder.help == .camera })
        #expect(!h.recorder.showsCamera)
        h.recorder.setCamera(false)
        #expect(h.recorder.help == nil)
    }

    @Test func cameraBubbleShowsFromSetupThroughRecording() async {
        h.recorder.settings.cameraOn = true
        #expect(!h.recorder.showsCamera)          // idle
        h.recorder.openSetup()
        #expect(h.recorder.showsCamera)
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .recording })
        #expect(h.recorder.showsCamera)
        await h.recorder.stop()
        #expect(!h.recorder.showsCamera)          // done
    }
}

/// The countdown really waits, so it can be cancelled midway.
@Suite("Recorder countdown")
@MainActor
final class RecorderCountdownTests {
    let h: RecorderHarness

    init() throws {
        h = try RecorderHarness(waits: true)
        h.recorder.settings.microphoneOn = false
    }

    isolated deinit { h.tearDown() }

    @Test func cancelDuringCountdown() async {
        h.recorder.openSetup()
        h.recorder.begin()
        #expect(await waitUntil { self.h.recorder.phase == .countdown(3) })
        h.recorder.cancel()
        #expect(h.recorder.phase == .idle)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(h.recorder.phase == .idle)
        #expect(h.engine.started.isEmpty)
    }

    @Test func shortcutCancelsTheCountdown() async {
        h.recorder.openSetup()
        h.recorder.shortcutPressed()
        #expect(await waitUntil { self.h.recorder.phase == .countdown(3) })
        h.recorder.shortcutPressed()
        #expect(h.recorder.phase == .idle)
        // A new setup can start again right away.
        h.recorder.openSetup()
        #expect(h.recorder.phase == .setup)
    }
}

// MARK: - Pure pieces

@Suite("Recording clock and time")
struct RecordingClockTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func countsOnlyWhileRunning() {
        var clock = RecordingClock()
        #expect(clock.elapsed(at: t0) == 0)
        clock.start(at: t0)
        #expect(clock.elapsed(at: t0 + 5) == 5)
        clock.pause(at: t0 + 5)
        #expect(clock.elapsed(at: t0 + 100) == 5)
        clock.pause(at: t0 + 200)                 // already paused
        clock.resume(at: t0 + 100)
        clock.resume(at: t0 + 150)                // already running
        #expect(clock.elapsed(at: t0 + 110) == 15)
        clock.start(at: t0 + 300)                 // a new recording starts over
        #expect(clock.elapsed(at: t0 + 301) == 1)
    }

    @Test func neverRunsBackwards() {
        var clock = RecordingClock()
        clock.start(at: t0)
        #expect(clock.elapsed(at: t0 - 10) == 0)
    }

    @Test(arguments: [
        (0.0, "0:00"), (0.99, "0:00"), (5.9, "0:05"), (59.999, "0:59"), (60, "1:00"), (65, "1:05"),
        (605, "10:05"), (3599, "59:59"), (3600, "1:00:00"), (3723, "1:02:03"), (36_000, "10:00:00"),
        (-4, "0:00"), (.infinity, "0:00"), (.nan, "0:00"),
    ])
    func format(seconds: Double, text: String) {
        #expect(RecordingTime.format(seconds) == text)
    }
}

@Suite("Recording files")
struct RecordingFilesTests {
    /// 2026-11-18 17:04:32 UTC.
    let date = Date(timeIntervalSince1970: 1_795_021_472)
    let utc = TimeZone(identifier: "UTC")!

    @Test func datedName() {
        #expect(RecordingFiles.name(for: date, timeZone: utc) == "Screen Recording 2026-11-18 at 17.04.32.mp4")
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(RecordingFiles.name(for: date, timeZone: tokyo) == "Screen Recording 2026-11-19 at 02.04.32.mp4")
    }

    @Test func folderIsMochiRecordingsInMovies() {
        let movies = URL(fileURLWithPath: "/Users/someone/Movies", isDirectory: true)
        #expect(RecordingFiles.folder(inMovies: movies).path == "/Users/someone/Movies/Mochi Recordings")
        #expect(RecordingFiles.defaultFolder.lastPathComponent == "Mochi Recordings")
        #expect(RecordingFiles.defaultFolder.deletingLastPathComponent().lastPathComponent == "Movies")
    }

    @Test func takenNamesGetANumber() {
        let folder = URL(fileURLWithPath: "/tmp/r", isDirectory: true)
        var taken: Set<String> = []
        func next() -> String {
            let url = RecordingFiles.url(in: folder, date: date, timeZone: utc) { taken.contains($0.lastPathComponent) }
            taken.insert(url.lastPathComponent)
            return url.lastPathComponent
        }
        #expect(next() == "Screen Recording 2026-11-18 at 17.04.32.mp4")
        #expect(next() == "Screen Recording 2026-11-18 at 17.04.32 2.mp4")
        #expect(next() == "Screen Recording 2026-11-18 at 17.04.32 3.mp4")
    }

    @Test func partialFileIsHiddenBesideTheFinalOne() {
        let final = URL(fileURLWithPath: "/tmp/r/Screen Recording 2026-11-18 at 17.04.32.mp4")
        let partial = RecordingFiles.partialURL(for: final)
        #expect(partial.deletingLastPathComponent() == final.deletingLastPathComponent())
        #expect(partial.lastPathComponent == ".Screen Recording 2026-11-18 at 17.04.32.recording.mp4")
    }

    @Test func availableSpaceWalksUpToAnExistingFolder() throws {
        let dir = try makeTemporaryDirectory()
        defer { removeTemporaryDirectory(dir) }
        let missing = dir.appendingPathComponent("not/yet/here", isDirectory: true)
        let free = try #require(RecordingFiles.availableSpace(at: missing))
        #expect(free > 0)
        #expect(RecordingFiles.minimumFreeToStart > RecordingFiles.minimumFreeWhileRecording)
    }
}

@Suite("Video size")
struct VideoDimensionsTests {
    @Test(arguments: [
        (3360.0, 2100.0, 3360, 2100),     // 1680 x 1050 @2x: as is
        (5120.0, 2880.0, 3840, 2160),     // 5K: down to 4K
        (2880.0, 5120.0, 2160, 3840),     // portrait 5K
        (1001.0, 777.0, 1000, 776),       // even sizes for H.264
        (6016.0, 3384.0, 3840, 2160),     // Pro Display XDR
        (4000.0, 4000.0, 2400, 2400),     // short side capped too
        (0.0, 100.0, 2, 2),
    ])
    func fitsH264(width: Double, height: Double, w: Int, h: Int) {
        let size = VideoDimensions.fit(width: width, height: height)
        #expect(size.width == w && size.height == h)
        #expect(size.width % 2 == 0 && size.height % 2 == 0)
        #expect(max(size.width, size.height) <= VideoDimensions.maxLongSide)
    }

    @Test func bitRateIsBounded() {
        #expect(VideoDimensions.bitRate(width: 640, height: 400, frameRate: 30) == 6_000_000)
        #expect(VideoDimensions.bitRate(width: 3360, height: 2100, frameRate: 60) == 29_635_200)
        #expect(VideoDimensions.bitRate(width: 3840, height: 2400, frameRate: 60) == 38_707_200)
        #expect(VideoDimensions.bitRate(width: 7680, height: 4320, frameRate: 60) == 45_000_000)
    }

    @Test func recordsAtSixtyFPS() {
        #expect(VideoDimensions.frameRate == 60)
        #expect(RecordingRequest(target: .display(0), microphoneID: nil, systemAudio: false, keepWindowIDs: []).frameRate == 60)
    }
}

@Suite("Pause timeline")
struct PauseTimelineTests {
    func t(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }

    @Test func pausesAreCutOut() {
        var timeline = PauseTimeline()
        #expect(timeline.map(t(100)) == t(100))
        timeline.pause(at: t(110))
        #expect(timeline.isPaused)
        #expect(timeline.map(t(111)) == nil)          // captured while paused
        #expect(timeline.end(at: t(130)) == t(110))   // stopped while paused
        timeline.resume(at: t(120))
        #expect(timeline.offset == t(10))
        #expect(timeline.map(t(119)) == nil)          // delivered late, captured before resume
        #expect(timeline.map(t(125)) == t(115))
        #expect(timeline.end(at: t(130)) == t(120))
    }

    @Test func pausesAddUp() {
        var timeline = PauseTimeline()
        timeline.pause(at: t(10))
        timeline.pause(at: t(12))                     // already paused
        timeline.resume(at: t(15))
        timeline.resume(at: t(16))                    // not paused
        timeline.pause(at: t(20))
        timeline.resume(at: t(22))
        #expect(timeline.offset == t(7))
        #expect(timeline.map(t(30)) == t(23))
    }
}

@Suite("Recorder settings")
@MainActor
final class RecorderSettingsTests {
    let scratch = ScratchDefaults()

    isolated deinit { scratch.tearDown() }

    @Test func defaults() {
        let settings = RecorderSettings(defaults: scratch.defaults)
        #expect(settings.mode == .display)
        #expect(settings.microphoneOn)
        #expect(settings.microphoneID == nil)
        #expect(settings.systemAudioOn)
        #expect(!settings.cameraOn)
        #expect(settings.cameraID == nil)
        #expect(settings.shortcut == .recordScreen)
    }

    @Test func roundTrip() {
        let settings = RecorderSettings(defaults: scratch.defaults)
        settings.mode = .area
        settings.microphoneOn = false
        settings.microphoneID = "usb-mic"
        settings.systemAudioOn = false
        settings.cameraOn = true
        settings.cameraID = "cam"
        let custom = Shortcut(keyCode: 15, modifiers: Shortcut.recordScreen.modifiers | 256, keyName: "R")
        settings.shortcut = custom

        let again = RecorderSettings(defaults: scratch.defaults)
        #expect(again.mode == .area)
        #expect(!again.microphoneOn)
        #expect(again.microphoneID == "usb-mic")
        #expect(!again.systemAudioOn)
        #expect(again.cameraOn)
        #expect(again.cameraID == "cam")
        #expect(again.shortcut == custom)

        again.microphoneID = nil
        #expect(RecorderSettings(defaults: scratch.defaults).microphoneID == nil)
    }

    @Test func unreadableValuesFallBack() {
        scratch.defaults.set("hologram", forKey: RecorderSettings.Keys.mode)
        scratch.defaults.set(Data("nope".utf8), forKey: RecorderSettings.Keys.shortcut)
        let settings = RecorderSettings(defaults: scratch.defaults)
        #expect(settings.mode == .display)
        #expect(settings.shortcut == .recordScreen)
    }

    /// ⌥⇧R: never the AI pill's ⌥Space or the notch's ⌥⌘N.
    @Test func shortcutDoesNotClash() {
        let record = Shortcut.recordScreen
        #expect(record.display == "⌥⇧R")
        #expect(record.isUsable)
        #expect(!record.sameKeys(as: .askAI))
        #expect(!record.sameKeys(as: .toggleNotch))
        #expect(Shortcut.toggleNotch.sameKeys(as: Shortcut(keyCode: Shortcut.toggleNotch.keyCode,
                                                          modifiers: Shortcut.toggleNotch.modifiers, keyName: "n")))
    }
}

@Suite("Recorder phases and messages")
struct RecorderPhaseTests {
    @Test func flags() {
        let url = URL(fileURLWithPath: "/x.mp4")
        let all: [RecorderPhase] = [.idle, .setup, .countdown(2), .recording, .paused, .finishing,
                                    .done(RecordingResult(url: url, duration: 1)), .failed(.nothingRecorded)]
        #expect(all.filter(\.isCapturing) == [.recording, .paused])
        #expect(all.filter(\.isLive) == [.recording, .paused, .finishing])
        #expect(all.filter(\.isPaused) == [.paused])
    }

    @Test func permissionHelpPointsAtTheRightPane() {
        #expect(RecorderPermission.screen.settingsURL.absoluteString.hasSuffix("Privacy_ScreenCapture"))
        #expect(RecorderPermission.microphone.settingsURL.absoluteString.hasSuffix("Privacy_Microphone"))
        #expect(RecorderPermission.camera.settingsURL.absoluteString.hasSuffix("Privacy_Camera"))
        for permission in RecorderPermission.allCases {
            #expect(permission.explanation.contains("System Settings"))
            #expect(permission.settingsURL.scheme == "x-apple.systempreferences")
        }
    }

    @Test func messagesArePlain() {
        let failures: [RecordingFailure] = [.notEnoughSpace(available: 123_000_000), .sourceUnavailable,
                                            .nothingRecorded, .captureFailed("Detail.")]
        for failure in failures { #expect(!failure.message.isEmpty) }
        #expect(RecordingFailure.notEnoughSpace(available: 123_000_000).message.contains("123"))
        let notes = [RecordingInterruption.sourceLost, .diskFull, .failed("x")].map(\.note)
        #expect(Set(notes).count == 3)
    }

    @Test func windowLabels() {
        #expect(WindowChoice(id: 1, appName: "Safari", title: "Apple").label == "Safari — Apple")
        #expect(WindowChoice(id: 1, appName: "Finder", title: "").label == "Finder")
    }

    @Test func windowCropIsDisplayLocal() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(WindowCrop.rect(window: CGRect(x: 100, y: 50, width: 800, height: 600), display: main)
                == CGRect(x: 100, y: 50, width: 800, height: 600))
        // A second display to the left (negative origin).
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        #expect(WindowCrop.rect(window: CGRect(x: -1800, y: 40, width: 700, height: 500), display: left)
                == CGRect(x: 120, y: 40, width: 700, height: 500))
    }

    @Test func windowCropClipsToTheDisplay() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(WindowCrop.rect(window: CGRect(x: 1300, y: 900, width: 800, height: 600), display: main)
                == CGRect(x: 1300, y: 900, width: 212, height: 82))
        // Off the display, or a sliver: nothing to record.
        #expect(WindowCrop.rect(window: CGRect(x: 2000, y: 0, width: 400, height: 400), display: main) == nil)
        #expect(WindowCrop.rect(window: CGRect(x: 1500, y: 0, width: 400, height: 400), display: main) == nil)
    }

    @Test @MainActor func bubbleMovesInsideTheTarget() {
        let bubble = CGRect(x: 36, y: 36, width: 176, height: 176)
        let window = CGRect(x: 600, y: 200, width: 800, height: 500)
        #expect(CameraBubble.origin(for: bubble, inside: window, inset: 18) == CGPoint(x: 618, y: 218))
        // Already inside: left where the user put it.
        #expect(CameraBubble.origin(for: CGRect(x: 700, y: 300, width: 176, height: 176), inside: window, inset: 18) == nil)
        // A target smaller than the bubble: its corner, no inset.
        #expect(CameraBubble.origin(for: bubble, inside: CGRect(x: 10, y: 10, width: 100, height: 100), inset: 18)
                == CGPoint(x: 10, y: 10))
    }

    @Test func longWindowLabelsAreShortened() {
        let long = WindowChoice(id: 1, appName: "Terminal", title: String(repeating: "npm exec next dev ", count: 10))
        let short = long.shortLabel(limit: 48)
        #expect(short.count == 48)
        #expect(short.hasPrefix("Terminal — "))
        #expect(short.contains("…"))
        #expect(WindowChoice(id: 1, appName: "Safari", title: "Apple").shortLabel() == "Safari — Apple")
    }
}

// MARK: - Notch and widget

@Suite("Recording in the notch")
@MainActor
final class RecorderNotchTests {
    let h: RecorderHarness
    let pasteboard = makePrivatePasteboard()
    let model: NotchViewModel

    init() throws {
        h = try RecorderHarness()
        h.recorder.settings.microphoneOn = false
        model = NotchViewModel(defaults: h.scratch.defaults, pasteboard: pasteboard, calendarAccess: .denied,
                               recorder: h.recorder)
    }

    isolated deinit {
        pasteboard.releaseGlobally()
        h.tearDown()
    }

    @Test func recordingIsTheLiveActivity() async {
        #expect(model.ongoingActivity == nil)
        _ = model.timers.start(60)
        defer { model.timers.cancelAll() }
        #expect(model.ongoingActivity == .timer)
        #expect(await h.startRecording())
        #expect(model.ongoingActivity == .recording)     // outranks the timer
        h.recorder.pause()
        #expect(model.ongoingActivity == .recording)
        await h.recorder.stop()
        #expect(model.ongoingActivity == .timer)
    }

    @Test func wingsFitTheTime() {
        #expect(model.wingWidth(for: .recording) == 62)
        #expect(model.collapsedSize.width == model.notchSize.width + 16)
    }

    @Test func activityIdentity() {
        #expect(Activity.recording.kindID == "recording")
        #expect(Activity.recording.isSameKind(as: .recording))
        #expect(!Activity.recording.isSameKind(as: .timer))
        #expect(!Activity.recording.isUrgent)
        #expect(Activity.recording.priority > Activity.timer.priority)
        #expect(Activity.recording.priority < Activity.volume(level: 0, muted: false).priority)
    }

    @Test func widgetFaceFollowsThePhase() {
        let url = URL(fileURLWithPath: "/x.mp4")
        #expect(RecordWidget.state(for: .idle, elapsed: 0) == .ready(preparing: false))
        #expect(RecordWidget.state(for: .setup, elapsed: 0) == .ready(preparing: true))
        #expect(RecordWidget.state(for: .countdown(1), elapsed: 0) == .ready(preparing: true))
        #expect(RecordWidget.state(for: .recording, elapsed: 9) == .live(elapsed: 9, paused: false))
        #expect(RecordWidget.state(for: .paused, elapsed: 9) == .live(elapsed: 9, paused: true))
        #expect(RecordWidget.state(for: .finishing, elapsed: 9) == .saving)
        #expect(RecordWidget.state(for: .done(RecordingResult(url: url, duration: 1)), elapsed: 0) == .ready(preparing: false))
    }

    @Test func headerLeavesRoomForTheControls() {
        let normal = HeaderMetrics.available(panelWidth: 660, notchWidth: 185, contentInset: 12, island: true)
        let recording = HeaderMetrics.available(panelWidth: 660, notchWidth: 185, contentInset: 12, island: true,
                                                reserve: RecordingControls.reserve)
        #expect(recording == normal - (RecordingControls.reserve - HeaderMetrics.batteryReserve))
        // Six pages still fit beside the controls.
        let fit = HeaderMetrics.fit(pageCount: 6, selectedTitleWidth: 53, available: recording)
        #expect(HeaderMetrics.width(pageCount: 6, padding: fit.tabPadding, titleWidth: fit.titleMaxWidth.map { min($0, 53) } ?? 53) <= recording)
    }
}

@Suite("Record widget in the gallery")
@MainActor
final class RecordWidgetGalleryTests {
    let scratch = ScratchDefaults()
    let store: LayoutStore
    let editor: CustomizeModel

    init() {
        PageLayout.separateFeatures.save(to: scratch.defaults)
        store = LayoutStore(defaults: scratch.defaults)
        editor = CustomizeModel(store: store)
    }

    isolated deinit { scratch.tearDown() }

    @Test func kind() {
        let kind = WidgetKind.record
        #expect(kind.title == "Record")
        #expect(kind.symbol == "record.circle")
        #expect(!kind.blurb.isEmpty)
        #expect(kind.sizes == [.small, .wide, .tall])
        #expect(kind.isAvailable)
        #expect(!kind.isSingleton)
        #expect(WidgetKind(rawValue: "record") == .record)
    }

    @Test func galleryOffersRecord() {
        #expect(editor.galleryKinds.contains(.record))
        let kinds = editor.galleryKinds
        #expect(kinds.firstIndex(of: .timer)! < kinds.firstIndex(of: .record)!)
    }

    @Test func addsAtBothSizes() throws {
        editor.addWidgetPage()
        editor.add(kind: .record, size: .small)
        editor.add(kind: .record, size: .wide)
        let page = try #require(editor.page)
        #expect(page.widgets.map(\.kind) == [.record, .record])
        #expect(page.widgets.map(\.size) == [.small, .wide])
        #expect(editor.message == nil)
    }

    @Test func survivesSaving() throws {
        editor.addWidgetPage()
        editor.add(kind: .record, size: .wide)
        let again = LayoutStore(defaults: scratch.defaults)
        #expect(again.layout.pages.contains { $0.widgets.contains { $0.kind == .record && $0.size == .wide } })
    }
}
