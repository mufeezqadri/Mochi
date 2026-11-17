import AppKit
import Observation

/// The app a clip came from: a bundle id when known, and a display name.
struct SourceApp: Codable, Hashable, Sendable {
    var bundleID: String?
    var name: String

    init(bundleID: String?, name: String) {
        self.bundleID = bundleID
        self.name = name
    }

    /// Stable identity for filters: the bundle id, or the name when there is none.
    var key: String { bundleID?.lowercased() ?? "name:" + name.lowercased() }
}

/// A known speech-to-text (dictation) app.
///
/// Bundle ids beyond Handy and VoiceInk are best guesses, so matching is
/// loose: an exact bundle id, a bundle id containing a fragment, or a
/// localized name containing a pattern (or equal to an exact name).
struct SpeechApp: Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    let bundleIDs: [String]
    /// Lowercased fragments looked for inside a bundle id.
    let bundleFragments: [String]
    /// Case-insensitive substrings of the localized app name.
    let namePatterns: [String]
    /// Case-insensitive whole-name matches (for short, common words like "Handy").
    let exactNames: [String]
    /// Custom pasteboard types only this app writes.
    let markerTypes: [String]

    init(id: String, name: String, bundleIDs: [String] = [], bundleFragments: [String] = [],
         namePatterns: [String] = [], exactNames: [String] = [], markerTypes: [String] = []) {
        self.id = id
        self.name = name
        self.bundleIDs = bundleIDs
        self.bundleFragments = bundleFragments
        self.namePatterns = namePatterns
        self.exactNames = exactNames
        self.markerTypes = markerTypes
    }

    func matches(bundleID: String?, name localized: String?) -> Bool {
        if let b = bundleID?.lowercased(), !b.isEmpty {
            if bundleIDs.contains(where: { $0.lowercased() == b }) { return true }
            if bundleFragments.contains(where: { b.contains($0) }) { return true }
        }
        if let n = localized?.trimmingCharacters(in: .whitespaces), !n.isEmpty {
            if exactNames.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { return true }
            if namePatterns.contains(where: { n.range(of: $0, options: .caseInsensitive) != nil }) { return true }
        }
        return false
    }
}

enum SpeechApps {
    static let handy = SpeechApp(id: "handy", name: "Handy", bundleIDs: ["com.pais.handy"], exactNames: ["Handy"])
    static let superwhisper = SpeechApp(
        id: "superwhisper", name: "Superwhisper",
        bundleIDs: ["com.superduper.superwhisper"], bundleFragments: ["superwhisper"],
        namePatterns: ["Superwhisper"]
    )

    /// Order matters: specific apps first, the generic "Whisper" catch-all last.
    static let known: [SpeechApp] = [
        SpeechApp(id: "wispr", name: "Wispr Flow", bundleIDs: ["com.electron.wispr-flow"],
                  bundleFragments: ["wispr"], namePatterns: ["Wispr"]),
        superwhisper,
        SpeechApp(id: "voiceink", name: "VoiceInk", bundleIDs: ["com.prakashjoshipax.VoiceInk"],
                  bundleFragments: ["voiceink"], namePatterns: ["VoiceInk"],
                  markerTypes: ["com.VoiceInk.PasteSession"]),
        SpeechApp(id: "macwhisper", name: "MacWhisper", bundleFragments: ["macwhisper"], namePatterns: ["MacWhisper"]),
        handy,
        SpeechApp(id: "aqua", name: "Aqua Voice", bundleFragments: ["aquavoice", "aqua-voice", "aqua.voice"],
                  namePatterns: ["Aqua Voice", "AquaVoice"], exactNames: ["Aqua"]),
        SpeechApp(id: "willow", name: "Willow Voice", bundleFragments: ["willow"], namePatterns: ["Willow"]),
        SpeechApp(id: "spokenly", name: "Spokenly", bundleFragments: ["spokenly"], namePatterns: ["Spokenly"]),
        SpeechApp(id: "voibe", name: "Voibe", bundleFragments: ["voibe"], namePatterns: ["Voibe"]),
        SpeechApp(id: "whisper", name: "Whisper", bundleFragments: ["whisper"], namePatterns: ["Whisper"]),
    ]

    static func match(bundleID: String?, name: String?) -> SpeechApp? {
        known.first { $0.matches(bundleID: bundleID, name: name) }
    }

    /// The app whose private marker type is on the pasteboard, if any.
    static func match(pasteboardTypes types: Set<String>) -> SpeechApp? {
        known.first { app in app.markerTypes.contains { types.contains($0) } }
    }

    static func isSpeechApp(_ source: SourceApp?) -> Bool {
        guard let source else { return false }
        return match(bundleID: source.bundleID, name: source.name) != nil
    }
}

/// A known speech app that is running right now.
struct RunningSpeechApp: Hashable, Sendable {
    let app: SpeechApp
    let source: SourceApp
    let pid: pid_t
}

/// Tracks which known speech apps are running, from NSWorkspace launch and
/// terminate notifications (no polling), and the last app that was frontmost
/// other than Notch itself (where a "Paste" should land).
@MainActor
@Observable
final class SpeechAppMonitor {
    private(set) var running: [RunningSpeechApp] = []
    @ObservationIgnored var onChange: (([RunningSpeechApp]) -> Void)?
    /// The last activated app that is not Notch.
    @ObservationIgnored private(set) var lastExternalApp: NSRunningApplication?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var isAnyRunning: Bool { !running.isEmpty }

    /// Pure classification, so tests need no real processes.
    nonisolated static func classify(_ apps: [(bundleID: String?, name: String?, pid: pid_t)]) -> [RunningSpeechApp] {
        var best: [String: (rank: Int, value: RunningSpeechApp)] = [:]
        var order: [String] = []
        for a in apps {
            guard let app = SpeechApps.match(bundleID: a.bundleID, name: a.name) else { continue }
            let name = (app.id == "whisper" ? a.name : nil) ?? app.name
            let value = RunningSpeechApp(app: app, source: SourceApp(bundleID: a.bundleID, name: name), pid: a.pid)
            // Helpers (".helper", "Renderer") share fragments with the main app:
            // prefer an exact bundle id, then the shortest one.
            let exact = app.bundleIDs.contains { $0.caseInsensitiveCompare(a.bundleID ?? "") == .orderedSame }
            let rank = (exact ? 0 : 1000) + (a.bundleID?.count ?? 999)
            if let current = best[app.id] {
                if rank < current.rank { best[app.id] = (rank, value) }
            } else {
                best[app.id] = (rank, value)
                order.append(app.id)
            }
        }
        return order.compactMap { best[$0]?.value }
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.noteActivated(app) }
        })
        noteActivated(NSWorkspace.shared.frontmostApplication)
        refresh()
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
        observers = []
    }

    func refresh() {
        let apps = NSWorkspace.shared.runningApplications.map { (bundleID: $0.bundleIdentifier, name: $0.localizedName, pid: $0.processIdentifier) }
        let next = Self.classify(apps)
        guard next != running else { return }
        running = next
        onChange?(next)
    }

    private func noteActivated(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        lastExternalApp = app
    }

    /// The frontmost app right now, as a clip source (nil when it is Notch).
    static func frontmostSource() -> SourceApp? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return SourceApp(bundleID: app.bundleIdentifier, name: app.localizedName ?? app.bundleIdentifier ?? "App")
    }

    /// A display name for a bundle id: a running instance, else the installed app's name.
    static func displayName(forBundleID id: String) -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first,
           let name = app.localizedName { return name }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return id.split(separator: ".").last.map(String.init) ?? id
    }
}

/// Small cached app icons for clip chips (looked up once per bundle id).
@MainActor
enum AppIconCache {
    private static var cache: [String: NSImage] = [:]
    private static var misses: Set<String> = []
    private static var pathCache: [String: NSImage] = [:]

    /// Icon for an app bundle at a path (used by App Shortcuts).
    static func icon(forPath path: String) -> NSImage {
        if let hit = pathCache[path] { return hit }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 64, height: 64)
        pathCache[path] = image
        return image
    }

    static func icon(for source: SourceApp?) -> NSImage? {
        guard let id = source?.bundleID, !id.isEmpty else { return nil }
        if let hit = cache[id] { return hit }
        if misses.contains(id) { return nil }
        let url = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        guard let url else { misses.insert(id); return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 32, height: 32)
        cache[id] = image
        return image
    }
}
