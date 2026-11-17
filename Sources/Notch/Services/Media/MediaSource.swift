import AppKit

/// The app behind the current media: anything that publishes now-playing
/// info to macOS (Music, Spotify, a browser tab, Podcasts, a video player).
struct MediaSource: Hashable, Sendable, Identifiable {
    /// Bundle id of the process that owns the media session. For web content
    /// this can be a helper (e.g. `com.apple.WebKit.GPU`).
    let bundleID: String
    /// The app the user thinks of when the session belongs to a helper
    /// process (e.g. `com.apple.Safari`). `nil` when `bundleID` is the app.
    let parentBundleID: String?
    /// Human-readable app name ("Safari", "Spotify").
    let name: String

    init(bundleID: String, parentBundleID: String? = nil, name: String? = nil) {
        self.bundleID = bundleID
        self.parentBundleID = parentBundleID == bundleID ? nil : parentBundleID
        self.name = name ?? Self.displayName(for: parentBundleID ?? bundleID)
    }

    var id: String { bundleID }

    /// The bundle id to show, open and take the icon from.
    var appBundleID: String { parentBundleID ?? bundleID }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: appBundleID) }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: appBundleID).isEmpty
    }

    /// App icon, cached per bundle id so views can ask on every render.
    @MainActor var icon: NSImage? {
        if let cached = Self.iconCache[appBundleID] { return cached }
        guard let url = appURL else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        Self.iconCache[appBundleID] = image
        return image
    }

    /// Brings the app forward (launching it if needed).
    @MainActor func open() {
        guard let url = appURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    // MARK: Well-known players

    static let music = MediaSource(bundleID: "com.apple.Music", name: "Music")
    static let spotify = MediaSource(bundleID: "com.spotify.client", name: "Spotify")

    /// Players offered as quick-launch chips when nothing is playing.
    static let launchable: [MediaSource] = [.music, .spotify]

    // MARK: Compatibility with the old `PlayerApp` enum

    static var allCases: [MediaSource] { launchable }
    var scriptName: String { name }
    var rawValue: String { bundleID }

    // MARK: Private

    @MainActor private static var iconCache: [String: NSImage] = [:]

    private static func displayName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let bundle = Bundle(url: url)
            let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            if !name.isEmpty { return name }
        }
        // Unknown app: "com.example.CoolPlayer" → "CoolPlayer".
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }
}

/// Old name, kept so existing call sites keep compiling. Prefer `MediaSource`.
typealias PlayerApp = MediaSource
