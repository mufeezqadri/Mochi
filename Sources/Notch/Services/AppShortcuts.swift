import AppKit
import Observation
import Foundation

/// Resolving, launching and reading icons for the apps in an App Shortcuts widget.
enum AppShortcuts {
    /// The bundle ID wins so a moved app is still found; the stored path is the fallback.
    static func resolve(
        _ app: AppRef,
        urlForBundleID: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) },
        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        if let id = app.bundleID, !id.isEmpty, let url = urlForBundleID(id) { return url }
        return exists(app.path) ? URL(fileURLWithPath: app.path) : nil
    }

    static func makeRef(for url: URL) -> AppRef? {
        guard url.pathExtension.lowercased() == "app", let bundle = Bundle(url: url) else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return AppRef(bundleID: bundle.bundleIdentifier, path: url.path, name: name)
    }

    @MainActor
    static func open(_ app: AppRef) {
        guard let url = resolve(app) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The app's icon, or nil if it can't be found. Cached per resolved path.
    @MainActor
    static func icon(for app: AppRef) -> NSImage? {
        guard let url = resolve(app) else { return nil }
        return AppIconCache.icon(forPath: url.path)
    }

    // MARK: Suggestions

    /// Folders searched for installed apps (top level only).
    static let applicationFolders: [URL] = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
    ]

    /// The `.app` bundles directly inside `folders`, one per bundle ID (the
    /// first folder wins), sorted by name. Safe off the main thread.
    nonisolated static func installedApps(in folders: [URL] = applicationFolders) -> [AppRef] {
        var seen = Set<String>()
        var result: [AppRef] = []
        for folder in folders {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )) ?? []
            for url in urls where url.pathExtension.lowercased() == "app" {
                guard let ref = makeRef(for: url) else { continue }
                guard seen.insert(ref.bundleID ?? ref.path).inserted else { continue }
                result.append(ref)
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Apps with a Dock presence that are running now, in launch order,
    /// excluding Notch itself.
    @MainActor
    static func runningApps() -> [AppRef] {
        let own = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, app.bundleIdentifier != own,
                  let url = app.bundleURL else { return nil }
            return makeRef(for: url)
        }
    }

    /// Suggestions for an App Shortcuts widget: running apps first, then the
    /// installed ones, without repeats and without `excluding`.
    static func suggestions(running: [AppRef], installed: [AppRef], excluding: [AppRef]) -> [AppRef] {
        var seen = Set(excluding.map { $0.bundleID ?? $0.path })
        var result: [AppRef] = []
        for app in running + installed where seen.insert(app.bundleID ?? app.path).inserted {
            result.append(app)
        }
        return result
    }
}

/// The installed apps, scanned once off the main thread when first asked for.
@MainActor
@Observable
final class InstalledApps {
    static let shared = InstalledApps()
    private(set) var apps: [AppRef] = []
    @ObservationIgnored private var loading = false

    func load() {
        guard !loading else { return }
        loading = true
        Task.detached(priority: .utility) {
            let found = AppShortcuts.installedApps()
            await MainActor.run { InstalledApps.shared.apps = found }
        }
    }
}
