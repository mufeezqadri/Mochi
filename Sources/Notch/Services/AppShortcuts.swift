import AppKit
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
}
