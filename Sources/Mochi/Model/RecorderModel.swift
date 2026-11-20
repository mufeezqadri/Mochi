import CoreGraphics
import Foundation
import Observation

/// Captures the screen into a movie file. The app uses `ScreenCaptureEngine`
/// (ScreenCaptureKit + AVAssetWriter); tests use a fake.
@MainActor
protocol ScreenRecorderEngine: AnyObject {
    /// Called on the main actor when something ends the recording early.
    var onInterruption: ((RecordingInterruption) -> Void)? { get set }
    /// Starts capturing into a file that will end up at `url`.
    func start(_ request: RecordingRequest, finalURL url: URL) async throws
    func pause()
    func resume()
    /// Stops and writes the movie; returns where it ended up.
    func finish() async throws -> URL
    /// Stops and throws the file away.
    func cancel() async
    /// Windows that can be recorded (needs Screen Recording permission).
    func windows() async throws -> [WindowChoice]
}

enum PermissionState: Sendable {
    case granted, denied, undetermined
}

@MainActor
protocol RecorderPermissionChecking: AnyObject {
    func state(of permission: RecorderPermission) -> PermissionState
    /// Shows the system prompt (first time only); true when granted.
    func request(_ permission: RecorderPermission) async -> Bool
}

/// The recorder's state machine and intents. Views and the window
/// controller read `phase`; nothing here touches AppKit or capture APIs
/// directly, so every path runs in tests with a fake engine.
@MainActor
@Observable
final class RecorderModel {
    private(set) var phase: RecorderPhase = .idle {
        didSet {
            if phase != oldValue { changed() }
            if phase == .recording, oldValue != .recording, oldValue != .paused { onStarted?() }
        }
    }
    let settings: RecorderSettings
    /// A permission that was refused: the setup panel explains how to turn it on.
    private(set) var help: RecorderPermission? {
        didSet { if help != oldValue { changed() } }
    }
    /// Something to fix before starting ("Pick a window to record").
    private(set) var message: String?
    /// The display to record; nil means the one under the pointer.
    var displayID: CGDirectDisplayID?
    /// The window to record in window mode.
    var window: WindowChoice?
    private(set) var windows: [WindowChoice] = []
    private(set) var isLoadingWindows = false
    /// True while the area picker is on screen (the setup panel steps aside).
    private(set) var isChoosingArea = false {
        didSet { if isChoosingArea != oldValue { changed() } }
    }
    private(set) var clock = RecordingClock()
    /// What the current (or last) recording captures, known from the countdown on.
    private(set) var target: CaptureTarget?
    /// What the current (or last) recording was asked to capture.
    private(set) var request: RecordingRequest?

    // MARK: Seams

    @ObservationIgnored private let engine: ScreenRecorderEngine
    @ObservationIgnored private let permissions: RecorderPermissionChecking
    @ObservationIgnored private let folder: () -> URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let freeSpace: (URL) -> Int64?
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    @ObservationIgnored private let diskCheckInterval: TimeInterval
    /// The display used when none was picked (the app: the one under the pointer).
    @ObservationIgnored var defaultDisplay: () -> CGDirectDisplayID? = { CGMainDisplayID() }
    /// Lets the user drag out an area; nil when cancelled.
    @ObservationIgnored var chooseArea: ((CGDirectDisplayID?) async -> CaptureArea?)?
    /// Mochi's windows that belong in the recording (the camera bubble).
    @ObservationIgnored var keptWindows: () -> [CGWindowID] = { [] }
    /// A recording was saved.
    @ObservationIgnored var onFinished: ((RecordingResult) -> Void)?
    /// Anything the window controller shows changed.
    @ObservationIgnored var onChange: (() -> Void)?
    /// A recording began capturing (not a resume after a pause).
    @ObservationIgnored var onStarted: (() -> Void)?

    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var diskTimer: Timer?

    static let countdownFrom = 3

    init(
        settings: RecorderSettings,
        engine: ScreenRecorderEngine,
        permissions: RecorderPermissionChecking,
        folder: @escaping () -> URL = { RecordingFiles.defaultFolder },
        now: @escaping () -> Date = Date.init,
        freeSpace: @escaping (URL) -> Int64? = RecordingFiles.availableSpace(at:),
        sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        diskCheckInterval: TimeInterval = 5
    ) {
        self.settings = settings
        self.engine = engine
        self.permissions = permissions
        self.folder = folder
        self.now = now
        self.freeSpace = freeSpace
        self.sleep = sleep
        self.diskCheckInterval = diskCheckInterval
        engine.onInterruption = { [weak self] in self?.interrupted($0) }
    }

    // MARK: Derived

    func elapsed(at date: Date) -> TimeInterval { clock.elapsed(at: date) }

    /// The camera bubble belongs on screen: set up through recording, with
    /// the camera on and allowed.
    var showsCamera: Bool {
        guard settings.cameraOn, permissions.state(of: .camera) == .granted else { return false }
        switch phase {
        // Through .finishing too: the stream is still running until it ends.
        case .setup, .countdown, .recording, .paused, .finishing: return true
        default: return false
        }
    }

    // MARK: Setup

    /// Opens the setup panel (record widget, menu, shortcut).
    func openSetup() {
        switch phase {
        case .idle, .done, .failed: break
        default: return
        }
        help = nil
        message = nil
        target = nil
        move(to: .setup)
        if settings.mode == .window { Task { await loadWindows() } }
    }

    /// Closes the setup panel or stops the countdown.
    func cancel() {
        switch phase {
        case .setup, .countdown:
            startTask?.cancel()
            startTask = nil
            move(to: .idle)
        default:
            break
        }
    }

    func setMode(_ mode: CaptureMode) {
        settings.mode = mode
        message = nil
        if mode == .window { Task { await loadWindows() } }
        changed()
    }

    func chooseWindow(_ choice: WindowChoice?) {
        window = choice
        message = nil
    }

    /// Turning the microphone on asks for it right away (in context), and
    /// explains if it was refused.
    func setMicrophone(_ on: Bool) {
        settings.microphoneOn = on
        if help == .microphone { help = nil }
        guard on else { return }
        Task {
            if await !ensure(.microphone) { help = .microphone }
        }
    }

    func setSystemAudio(_ on: Bool) {
        settings.systemAudioOn = on
    }

    /// The camera bubble appears as soon as it is allowed, so it can be
    /// placed before recording starts.
    func setCamera(_ on: Bool) {
        settings.cameraOn = on
        if help == .camera { help = nil }
        changed()
        guard on else { return }
        Task {
            if await ensure(.camera) {
                changed()
            } else {
                help = .camera
            }
        }
    }

    /// Lists the windows for the window picker (asks for Screen Recording first).
    func loadWindows() async {
        guard !isLoadingWindows else { return }
        guard await ensure(.screen) else {
            help = .screen
            return
        }
        isLoadingWindows = true
        defer { isLoadingWindows = false }
        do {
            windows = try await engine.windows()
            if let window, !windows.contains(where: { $0.id == window.id }) { self.window = nil }
        } catch {
            windows = []
        }
    }

    // MARK: Start

    /// Start: permissions, the source, free space, then 3-2-1 and recording.
    func begin() {
        guard phase == .setup, startTask == nil, !isChoosingArea else { return }
        startTask = Task { [weak self] in
            await self?.run()
            self?.startTask = nil
        }
    }

    private func run() async {
        message = nil
        help = nil
        // Each await below can outlive a Cancel (and a reopened setup), so a
        // cancelled run stops at the next step instead of racing the new one.
        guard await ensure(.screen) else { return refuse(.screen) }
        guard !Task.isCancelled else { return }
        if settings.microphoneOn, await !ensure(.microphone) { return refuse(.microphone) }
        guard !Task.isCancelled else { return }
        if settings.cameraOn, await !ensure(.camera) { return refuse(.camera) }
        guard !Task.isCancelled, phase == .setup, let target = await resolveTarget(),
              !Task.isCancelled, phase == .setup else { return }
        self.target = target

        let folder = folder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let free = freeSpace(folder), free < RecordingFiles.minimumFreeToStart {
            move(to: .failed(.notEnoughSpace(available: free)))
            return
        }

        for n in stride(from: Self.countdownFrom, through: 1, by: -1) {
            move(to: .countdown(n))
            do { try await sleep(.seconds(1)) } catch { return }
            guard phase == .countdown(n) else { return }
        }

        let request = RecordingRequest(
            target: target,
            microphoneID: settings.microphoneOn ? (settings.microphoneID ?? "") : nil,
            systemAudio: settings.systemAudioOn,
            keepWindowIDs: settings.cameraOn ? keptWindows() : []
        )
        self.request = request
        let url = RecordingFiles.url(in: folder, date: now())
        do {
            try await engine.start(request, finalURL: url)
        } catch {
            if phase == .countdown(1) { move(to: .failed(Self.failure(from: error))) }
            return
        }
        // Cancelled while the capture was starting up.
        guard phase == .countdown(1) else {
            await engine.cancel()
            return
        }
        clock.start(at: now())
        move(to: .recording)
        startDiskWatch()
    }

    private func refuse(_ permission: RecorderPermission) {
        help = permission
    }

    private func resolveTarget() async -> CaptureTarget? {
        switch settings.mode {
        case .display:
            guard let id = displayID ?? defaultDisplay() else {
                message = "There's no screen to record."
                return nil
            }
            return .display(id)
        case .window:
            guard let window else {
                message = "Pick a window to record."
                changed()
                return nil
            }
            return .window(window.id)
        case .area:
            guard let chooseArea else { return nil }
            isChoosingArea = true
            let area = await chooseArea(displayID)
            isChoosingArea = false
            return area.map { .area($0) }
        }
    }

    private func ensure(_ permission: RecorderPermission) async -> Bool {
        switch permissions.state(of: permission) {
        case .granted: true
        case .denied: false
        case .undetermined: await permissions.request(permission)
        }
    }

    // MARK: While recording

    func pause() {
        guard phase == .recording else { return }
        engine.pause()
        clock.pause(at: now())
        move(to: .paused)
    }

    func resume() {
        guard phase == .paused else { return }
        engine.resume()
        clock.resume(at: now())
        move(to: .recording)
    }

    func togglePause() {
        phase == .paused ? resume() : pause()
    }

    /// Stops and saves. `note` says why, when something else stopped it.
    func stop(note: String? = nil) async {
        guard phase.isCapturing else { return }
        stopDiskWatch()
        clock.pause(at: now())
        move(to: .finishing)
        do {
            let url = try await engine.finish()
            let result = RecordingResult(url: url, duration: clock.elapsed(at: now()), note: note)
            move(to: .done(result))
            onFinished?(result)
        } catch {
            move(to: .failed(Self.failure(from: error)))
        }
    }

    /// Throws the recording away.
    func discard() async {
        guard phase.isCapturing else { return }
        stopDiskWatch()
        clock.pause(at: now())
        move(to: .finishing)
        await engine.cancel()
        move(to: .idle)
    }

    /// The finished (or failed) card was closed.
    func dismissResult() {
        switch phase {
        case .done, .failed: move(to: .idle)
        default: break
        }
    }

    /// The global shortcut: opens setup, starts, cancels the countdown, or stops.
    func shortcutPressed() {
        switch phase {
        case .idle, .done, .failed: openSetup()
        case .setup: begin()
        case .countdown: cancel()
        case .recording, .paused: Task { await stop() }
        case .finishing: break
        }
    }

    // MARK: Interruptions and disk space

    func interrupted(_ interruption: RecordingInterruption) {
        guard phase.isCapturing else { return }
        Task { await stop(note: interruption.note) }
    }

    /// Stops (keeping the recording) when the disk is nearly full.
    func checkDiskSpace() {
        guard phase.isCapturing, let free = freeSpace(folder()),
              free < RecordingFiles.minimumFreeWhileRecording else { return }
        interrupted(.diskFull)
    }

    private func startDiskWatch() {
        stopDiskWatch()
        guard diskCheckInterval > 0 else { return }
        let timer = Timer(timeInterval: diskCheckInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDiskSpace() }
        }
        timer.tolerance = diskCheckInterval / 2
        RunLoop.main.add(timer, forMode: .common)
        diskTimer = timer
    }

    private func stopDiskWatch() {
        diskTimer?.invalidate()
        diskTimer = nil
    }

    private func changed() {
        onChange?()
    }

    /// Phase changes flow (the wings swell in, the widget's face swaps).
    private func move(to next: RecorderPhase) {
        Theme.Motion.animate(Theme.Motion.flow) { phase = next }
    }

    static func failure(from error: Error) -> RecordingFailure {
        if let failure = error as? RecordingFailure { return failure }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFileWriteOutOfSpaceError {
            return .notEnoughSpace(available: 0)
        }
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(ENOSPC) {
            return .notEnoughSpace(available: 0)
        }
        return .captureFailed(error.localizedDescription)
    }
}
