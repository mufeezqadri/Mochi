import AppKit

/// Notices when a fullscreen app (or a borderless window covering the whole
/// display) is in front on the island's screen, so the island can step aside.
///
/// Event-driven, never polled: it re-checks only when the active Space changes,
/// an app activates, hides or quits, or the screen layout changes. Each event
/// checks once immediately and once after the Space-switch animation settles.
/// Uses only window *bounds* from `CGWindowListCopyWindowInfo`, which needs no
/// Screen Recording permission.
@MainActor
final class FullscreenWatcher {
    /// Called with the new value whenever `isFullscreen` changes.
    var onChange: ((Bool) -> Void)?
    private(set) var isFullscreen = false

    /// The screen to watch. Set by the controller on every reposition.
    var screen: NSScreen? {
        didSet { if screen !== oldValue { check() } }
    }

    private var observers: [NSObjectProtocol] = []
    private var settleTask: Task<Void, Never>?
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    func start() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in names {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCheck() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck() }
        })
        check()
    }

    func stop() {
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in observers {
            workspace.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        settleTask?.cancel()
        settleTask = nil
    }

    /// Check now, then again once the Space transition has finished animating
    /// (the window list lags the notification by a few hundred milliseconds).
    func scheduleCheck() {
        check()
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            self?.check()
        }
    }

    func check() {
        let value = screen.map(coversScreen) ?? false
        guard value != isFullscreen else { return }
        isFullscreen = value
        onChange?(value)
    }

    /// True when the frontmost normal window on `screen` covers all of it.
    private func coversScreen(_ screen: NSScreen) -> Bool {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return false }
        return Self.covers(screen.cgFrame, windows: list, ownPID: ownPID)
    }

    /// Pure decision: given a front-to-back window list (CGWindowList info
    /// dictionaries) and the screen's CG frame, is it covered by a fullscreen
    /// normal-layer window that isn't ours?
    nonisolated static func covers(_ target: CGRect, windows list: [[String: Any]], ownPID: pid_t) -> Bool {
        // The list is ordered front to back; the first normal-layer window that
        // touches our screen decides.
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? pid_t) != ownPID,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }

            // Ignore slivers and tiny utility windows that float at layer 0.
            guard bounds.width > 64, bounds.height > 64 else { continue }
            let overlap = bounds.intersection(target)
            guard !overlap.isNull, overlap.width > 1, overlap.height > 1 else { continue }
            return bounds.insetBy(dx: 1, dy: 1).contains(target.insetBy(dx: 2, dy: 2))
        }
        return false
    }
}
