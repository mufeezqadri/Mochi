import AppKit

/// One change to a now-playing field coming from the adapter stream.
enum MediaPatch<Value: Sendable>: Sendable {
    /// Not mentioned in this update: keep the previous value.
    case keep
    /// The value went away.
    case clear
    case set(Value)

    var isKeep: Bool {
        if case .keep = self { return true }
        return false
    }

    func applied(to current: Value?) -> Value? {
        switch self {
        case .keep: current
        case .clear: nil
        case .set(let value): value
        }
    }
}

/// A decoded line of the adapter's `stream` output.
struct MediaRemoteUpdate: Sendable {
    var bundleID: MediaPatch<String>
    var parentBundleID: MediaPatch<String>
    var title: MediaPatch<String>
    var artist: MediaPatch<String>
    var album: MediaPatch<String>
    var playing: MediaPatch<Bool>
    var duration: MediaPatch<Double>
    var elapsed: MediaPatch<Double>
    var timestamp: MediaPatch<Date>
    var playbackRate: MediaPatch<Double>
    var artwork: MediaPatch<Data>

    /// Parses one JSON line: `{"type":"data","diff":Bool,"payload":{…}}`.
    /// In a diff, absent keys are unchanged and `null` keys are removed.
    /// In a full payload, absent keys are gone.
    static func parse(_ line: Data) -> MediaRemoteUpdate? {
        guard let root = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              root["type"] as? String == "data",
              let payload = root["payload"] as? [String: Any]
        else { return nil }
        let isDiff = root["diff"] as? Bool ?? false

        func patch<T: Sendable>(_ key: String, _ convert: (Any) -> T?) -> MediaPatch<T> {
            guard let raw = payload[key] else { return isDiff ? .keep : .clear }
            if raw is NSNull { return .clear }
            return convert(raw).map { .set($0) } ?? .clear
        }
        let string: (Any) -> String? = { $0 as? String }
        let seconds: (Any) -> Double? = { ($0 as? NSNumber).map { $0.doubleValue / 1_000_000 } }

        return MediaRemoteUpdate(
            bundleID: patch("bundleIdentifier", string),
            parentBundleID: patch("parentApplicationBundleIdentifier", string),
            title: patch("title", string),
            artist: patch("artist", string),
            album: patch("album", string),
            playing: patch("playing") { ($0 as? NSNumber)?.boolValue },
            duration: patch("durationMicros", seconds),
            elapsed: patch("elapsedTimeMicros", seconds),
            timestamp: patch("timestampEpochMicros") { seconds($0).map(Date.init(timeIntervalSince1970:)) },
            playbackRate: patch("playbackRate") { ($0 as? NSNumber)?.doubleValue },
            artwork: patch("artworkData") {
                ($0 as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
            }
        )
    }
}

/// Runs ungive/mediaremote-adapter as a long-lived helper
/// (`/usr/bin/perl mediaremote-adapter.pl MediaRemoteAdapter.framework stream`)
/// and forwards its real-time updates. Purely event-driven: the helper sleeps
/// until the system reports a change, so nothing polls.
@MainActor
final class MediaRemoteAdapter {
    /// MediaRemote command ids understood by the adapter's `send`.
    enum Command: Int {
        case play = 0, pause = 1, togglePlayPause = 2, stop = 3, nextTrack = 4, previousTrack = 5
    }

    struct Location {
        var script: URL
        var framework: URL
    }

    /// Finds the bundled adapter, or `nil` when the app was built without it.
    /// `NOTCH_MEDIAREMOTE_ADAPTER_DIR` (a folder holding both the script and
    /// the framework) overrides the lookup for development runs.
    static func locate() -> Location? {
        let files = FileManager.default
        var candidates: [Location] = []
        if let dir = ProcessInfo.processInfo.environment["NOTCH_MEDIAREMOTE_ADAPTER_DIR"] {
            let base = URL(fileURLWithPath: dir, isDirectory: true)
            candidates.append(Location(
                script: base.appendingPathComponent("mediaremote-adapter.pl"),
                framework: base.appendingPathComponent("MediaRemoteAdapter.framework")
            ))
        }
        if let resources = Bundle.main.resourceURL, let frameworks = Bundle.main.privateFrameworksURL {
            candidates.append(Location(
                script: resources.appendingPathComponent("mediaremote-adapter/mediaremote-adapter.pl"),
                framework: frameworks.appendingPathComponent("MediaRemoteAdapter.framework")
            ))
        }
        return candidates.first {
            files.fileExists(atPath: $0.script.path)
                && files.fileExists(atPath: $0.framework.appendingPathComponent("MediaRemoteAdapter").path)
                && files.isExecutableFile(atPath: perlPath)
        }
    }

    private static let perlPath = "/usr/bin/perl"
    private static let maxRestarts = 2

    private let location: Location
    private var stream: Process?
    private var restarts = 0
    private var stopped = true
    private var signalSource: DispatchSourceSignal?
    private var terminateObserver: NSObjectProtocol?

    /// Called on the main actor for every update, in order.
    var onUpdate: ((MediaRemoteUpdate) -> Void)?
    /// Called once when the helper cannot be (re)started. The adapter is
    /// stopped by then; the owner should fall back to another source.
    var onFailure: (() -> Void)?

    init(location: Location) {
        self.location = location
    }

    var isRunning: Bool { stream?.isRunning ?? false }

    func start() {
        guard stopped else { return }
        stopped = false
        installQuitHooks()
        launchStream()
    }

    /// Terminates the helper. Safe to call more than once.
    func stop() {
        stopped = true
        if let stream {
            (stream.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
            if stream.isRunning { stream.terminate() }
        }
        stream = nil
        if let signalSource {
            signalSource.cancel()
            signal(SIGTERM, SIG_DFL)
        }
        signalSource = nil
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
        terminateObserver = nil
    }

    // MARK: Controls (short-lived helper invocations)

    func send(_ command: Command) {
        run(["send", String(command.rawValue)])
    }

    func seek(to seconds: Double) {
        run(["seek", String(Int64((max(seconds, 0) * 1_000_000).rounded()))])
    }

    // MARK: Helper process

    private func arguments(_ command: [String]) -> [String] {
        [location.script.path, location.framework.path] + command
    }

    private func run(_ command: [String]) {
        guard !stopped else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.perlPath)
        process.arguments = arguments(command)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    private func launchStream() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.perlPath)
        // Diffing stays on, so artwork is only sent when it changes. The
        // debounce merges the burst of small updates around a track change.
        process.arguments = arguments(["stream", "--debounce=80", "--micros"])
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        let lines = LineSplitter()
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { // end of file
                handle.readabilityHandler = nil
                return
            }
            // Decode off the main thread: artwork lines can be large.
            let updates = lines.append(chunk).compactMap(MediaRemoteUpdate.parse)
            guard !updates.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.stream === process else { return }
                    for update in updates { self.onUpdate?(update) }
                }
            }
        }

        process.terminationHandler = { [weak self] finished in
            let fatal = finished.terminationReason == .exit && finished.terminationStatus != 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.stream === finished else { return }
                    self.streamEnded(fatal: fatal)
                }
            }
        }

        do {
            try process.run()
            stream = process
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            fail()
        }
    }

    private func streamEnded(fatal: Bool) {
        stream = nil
        guard !stopped else { return }
        // A non-zero exit means the adapter itself gave up (for example a
        // macOS update closed the door). Upstream says not to re-invoke it.
        // A signal or a clean exit is worth a couple of retries.
        if fatal || restarts >= Self.maxRestarts {
            fail()
        } else {
            restarts += 1
            launchStream()
        }
    }

    private func fail() {
        stop()
        onFailure?()
    }

    // MARK: Cleanup on quit

    /// The helper must not outlive Mochi. `willTerminate` covers a normal
    /// quit; the SIGTERM source covers `pkill`/logout, where AppKit would
    /// otherwise die without notifying anyone. (If Mochi is killed outright,
    /// the helper exits by itself on its next write to the closed pipe.)
    private func installQuitHooks() {
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }

        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.stop()
                NSApplication.shared.terminate(nil)
            }
        }
        source.resume()
        signalSource = source
    }
}

/// Splits a byte stream into newline-terminated lines. Only ever touched from
/// the pipe's serial read callback.
final class LineSplitter: @unchecked Sendable {
    private var buffer = Data()
    private static let limit = 64 * 1024 * 1024

    func append(_ chunk: Data) -> [Data] {
        buffer.append(chunk)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            if !line.isEmpty { lines.append(Data(line)) }
            buffer.removeSubrange(buffer.startIndex...newline)
        }
        if buffer.count > Self.limit { buffer.removeAll() } // runaway line; drop it
        return lines
    }
}
