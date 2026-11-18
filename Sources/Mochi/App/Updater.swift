import AppKit
import Sparkle

/// Automatic updates through Sparkle.
///
/// The feed (`SUFeedURL`) and the public signing key (`SUPublicEDKey`) are in
/// Info.plist. Every download is checked against that key before it is
/// installed. Sparkle checks once a day, after asking the user the first time.
///
/// `MOCHI_FEED_URL` overrides the feed, for trying an update against a local
/// appcast before publishing one.
@MainActor
final class Updater: NSObject, SPUUpdaterDelegate {
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil
    )

    /// Off for builds without a feed or key (a plain `swift run`), where
    /// Sparkle could only report an error.
    var isAvailable: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        return info["SUFeedURL"] != nil && info["SUPublicEDKey"] != nil
    }

    func start() {
        guard isAvailable else { return }
        controller.startUpdater()
    }

    /// For the "Check for Updates…" menu item.
    @objc func checkForUpdates(_ sender: Any?) {
        controller.checkForUpdates(sender)
    }

    func canCheck() -> Bool {
        isAvailable && controller.updater.canCheckForUpdates
    }

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment["MOCHI_FEED_URL"]
    }
}
