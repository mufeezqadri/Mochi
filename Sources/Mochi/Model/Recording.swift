import CoreGraphics
import Foundation

// Pure types for screen recording: what to record, the phases a recording
// goes through, its clock, file names and video size. No capture happens
// here, so all of it is testable without Screen Recording permission.

/// What the user picked in the setup panel.
enum CaptureMode: String, CaseIterable, Codable, Hashable, Sendable {
    case display, window, area

    var title: String {
        switch self {
        case .display: "Screen"
        case .window: "Window"
        case .area: "Area"
        }
    }

    var symbol: String {
        switch self {
        case .display: "display"
        case .window: "macwindow"
        case .area: "rectangle.dashed"
        }
    }
}

/// A dragged rectangle on one display, in that display's points with the
/// origin at its top-left corner (what `SCStreamConfiguration.sourceRect` takes).
struct CaptureArea: Equatable, Sendable {
    var displayID: CGDirectDisplayID
    var rect: CGRect
}

/// A window the user can pick in the setup panel.
struct WindowChoice: Identifiable, Equatable, Hashable, Sendable {
    var id: CGWindowID
    var appName: String
    var title: String
    var displayID: CGDirectDisplayID?

    /// "Safari — Apple" or just "Finder" when the window has no title.
    var label: String { title.isEmpty ? appName : "\(appName) — \(title)" }

    /// The label cut to `limit` characters (middle ellipsis), so a long
    /// window title can't stretch the menu across the screen.
    func shortLabel(limit: Int = 48) -> String {
        let full = label
        guard full.count > limit, limit > 3 else { return full }
        let head = (limit - 1) * 2 / 3, tail = limit - 1 - head
        return String(full.prefix(head)) + "…" + String(full.suffix(tail))
    }
}

/// The resolved source handed to the engine.
enum CaptureTarget: Equatable, Sendable {
    case display(CGDirectDisplayID)
    case window(CGWindowID)
    case area(CaptureArea)

    /// The display the recording lives on (nil for a window: it may move).
    var displayID: CGDirectDisplayID? {
        switch self {
        case .display(let id): id
        case .window: nil
        case .area(let area): area.displayID
        }
    }
}

/// Everything the engine needs to start.
struct RecordingRequest: Equatable, Sendable {
    var target: CaptureTarget
    /// The microphone's `AVCaptureDevice.uniqueID`, or nil for no microphone.
    var microphoneID: String?
    var systemAudio: Bool
    /// Mochi's own windows that should still be recorded (the camera
    /// bubble). Every other Mochi window is left out.
    var keepWindowIDs: [CGWindowID]
    /// 60 fps: scrolling, cursor moves and animations stay smooth.
    var frameRate = VideoDimensions.frameRate
}

/// A finished recording.
struct RecordingResult: Equatable, Sendable {
    var url: URL
    var duration: TimeInterval
    /// Why it stopped early, if it did (display unplugged, disk full).
    var note: String?
}

/// The permissions recording may need, each asked for on first use.
enum RecorderPermission: String, CaseIterable, Sendable {
    case screen, microphone, camera

    var title: String {
        switch self {
        case .screen: "Screen Recording is off for Mochi"
        case .microphone: "Mochi can't use the microphone"
        case .camera: "Mochi can't use the camera"
        }
    }

    /// Plain words: what to do in System Settings.
    var explanation: String {
        switch self {
        case .screen:
            "Open System Settings › Privacy & Security › Screen & System Audio Recording and turn on Mochi. "
                + "Then quit and reopen Mochi."
        case .microphone:
            "Open System Settings › Privacy & Security › Microphone and turn on Mochi, or record without the microphone."
        case .camera:
            "Open System Settings › Privacy & Security › Camera and turn on Mochi, or record without the camera bubble."
        }
    }

    /// The System Settings pane that holds the switch.
    var settingsURL: URL {
        let anchor = switch self {
        case .screen: "Privacy_ScreenCapture"
        case .microphone: "Privacy_Microphone"
        case .camera: "Privacy_Camera"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

/// Why a recording couldn't start or finish.
enum RecordingFailure: Error, Equatable, Sendable {
    case notEnoughSpace(available: Int64)
    case sourceUnavailable
    case nothingRecorded
    case captureFailed(String)

    var message: String {
        switch self {
        case .notEnoughSpace(let available):
            "Your disk is almost full (\(ByteCountFormatter.string(fromByteCount: available, countStyle: .file)) free). "
                + "Free up some space and try again."
        case .sourceUnavailable:
            "That screen or window isn't available any more. Pick another one."
        case .nothingRecorded:
            "Nothing was recorded. Try again."
        case .captureFailed(let detail):
            "The recording couldn't be saved. \(detail)"
        }
    }
}

/// Something that ended a recording early. The part recorded so far is kept.
enum RecordingInterruption: Equatable, Sendable {
    /// The display was unplugged, the window closed, or capture was stopped from the menu bar.
    case sourceLost
    case diskFull
    case failed(String)

    var note: String {
        switch self {
        case .sourceLost: "The screen or window went away, so the recording stopped there."
        case .diskFull: "Your disk is almost full, so the recording stopped early."
        case .failed(let detail): "The recording stopped early: \(detail)"
        }
    }
}

/// Where a recording is in its life.
///
///     idle → setup → countdown(3, 2, 1) → recording ⇄ paused → finishing → done | failed
///
/// Cancel in setup or countdown goes back to idle; Discard while recording
/// throws the file away and goes back to idle.
enum RecorderPhase: Equatable, Sendable {
    case idle
    case setup
    case countdown(Int)
    case recording
    case paused
    case finishing
    case done(RecordingResult)
    case failed(RecordingFailure)

    /// The capture is running (or paused): the notch shows the live activity.
    var isCapturing: Bool {
        switch self {
        case .recording, .paused: true
        default: false
        }
    }

    /// Recording, paused, or saving: the notch shows the controls.
    var isLive: Bool { isCapturing || self == .finishing }

    var isPaused: Bool { self == .paused }
}

/// Elapsed recording time, not counting pauses.
struct RecordingClock: Equatable, Sendable {
    private(set) var accumulated: TimeInterval = 0
    private(set) var runningSince: Date?

    var isRunning: Bool { runningSince != nil }

    mutating func start(at date: Date) {
        accumulated = 0
        runningSince = date
    }

    mutating func pause(at date: Date) {
        guard let since = runningSince else { return }
        accumulated += max(0, date.timeIntervalSince(since))
        runningSince = nil
    }

    mutating func resume(at date: Date) {
        guard runningSince == nil else { return }
        runningSince = date
    }

    func elapsed(at date: Date) -> TimeInterval {
        accumulated + (runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
}

enum RecordingTime {
    /// "0:07", "12:05", "1:02:03". Rounds down, so the display never runs ahead.
    static func format(_ seconds: TimeInterval) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Where recordings go and what they are called.
enum RecordingFiles {
    static let folderName = "Mochi Recordings"

    /// ~/Movies/Mochi Recordings
    static var defaultFolder: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies", isDirectory: true)
        return folder(inMovies: movies)
    }

    static func folder(inMovies movies: URL) -> URL {
        movies.appendingPathComponent(folderName, isDirectory: true)
    }

    /// "Screen Recording 2026-11-18 at 17.04.32.mp4", like macOS names its own.
    static func name(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screen Recording \(formatter.string(from: date)).mp4"
    }

    /// A free file URL in `folder` for a recording made at `date`: the
    /// dated name, then "… 2.mp4", "… 3.mp4" if it is taken.
    static func url(in folder: URL, date: Date, timeZone: TimeZone = .current,
                    exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        let name = self.name(for: date, timeZone: timeZone)
        let first = folder.appendingPathComponent(name)
        guard exists(first) else { return first }
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let candidate = folder.appendingPathComponent("\(stem) \(n).mp4")
            if !exists(candidate) { return candidate }
            n += 1
        }
    }

    /// The hidden file a recording is written to until it is finished, so a
    /// half-written movie never shows up in Finder.
    static func partialURL(for final: URL) -> URL {
        final.deletingLastPathComponent()
            .appendingPathComponent(".\((final.lastPathComponent as NSString).deletingPathExtension).recording.mp4")
    }

    /// Free space for important data on the volume holding `url`, if known.
    static func availableSpace(at url: URL) -> Int64? {
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
            probe.deleteLastPathComponent()
        }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Below this a recording doesn't start.
    static let minimumFreeToStart: Int64 = 500_000_000
    /// Below this a running recording stops and keeps what it has.
    static let minimumFreeWhileRecording: Int64 = 200_000_000
}

/// Encoded video size and bit rate.
enum VideoDimensions {
    /// H.264 encoders top out around 4K; larger sources are scaled down.
    static let maxLongSide = 3840
    static let maxShortSide = 2400

    /// The pixel size to encode a source of `width` x `height` pixels at:
    /// scaled down (keeping the aspect ratio) to fit H.264, and even.
    static func fit(width: Double, height: Double) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (2, 2) }
        let long = max(width, height), short = min(width, height)
        let scale = min(1, Double(maxLongSide) / long, Double(maxShortSide) / short)
        func even(_ v: Double) -> Int { max(2, Int((v * scale).rounded(.down)) & ~1) }
        return (even(width), even(height))
    }

    /// The recording frame rate.
    static let frameRate = 60

    /// About 0.07 bits per pixel per frame, between 6 and 45 Mbit/s: crisp
    /// text and smooth 60 fps motion (a Retina laptop screen at 60 fps is
    /// about 30 Mbit/s, roughly 220 MB a minute).
    static func bitRate(width: Int, height: Int, frameRate: Int) -> Int {
        let bits = Double(width * height * frameRate) * 0.07
        return Int(min(max(bits, 6_000_000), 45_000_000))
    }
}

/// Where a window sits inside its display's picture, for window recordings
/// that also show the camera bubble.
enum WindowCrop {
    /// Below this the crop is not worth recording.
    static let minimumSide: CGFloat = 16

    /// `window` and `display` are global window-server rects (points, origin
    /// top-left of the main display); the result is display-local, clipped
    /// to the display, or nil when too little of the window is on it.
    static func rect(window: CGRect, display: CGRect) -> CGRect? {
        let local = window.offsetBy(dx: -display.minX, dy: -display.minY)
            .intersection(CGRect(origin: .zero, size: display.size)).integral
        guard !local.isNull, local.width >= minimumSide, local.height >= minimumSide else { return nil }
        return local
    }

    /// The window's current global frame, or nil once it has closed.
    static func frame(of id: CGWindowID) -> CGRect? {
        state(of: id)?.frame
    }

    /// The window's frame and whether it is on screen now (not minimized or
    /// on another Space), or nil once it has closed.
    static func state(of id: CGWindowID) -> (frame: CGRect, onScreen: Bool)? {
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        return (frame, info[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
}
