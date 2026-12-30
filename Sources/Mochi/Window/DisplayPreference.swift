import AppKit

/// Which display the island lives on, persisted across launches.
///
/// Screens are remembered by their CoreGraphics display UUID, which survives
/// reconnects and reboots (unlike `NSScreenNumber`). If the chosen display is
/// unplugged, the island quietly falls back to Automatic until it returns.
enum DisplayPreference: Equatable {
    /// Prefer the built-in display with a notch; otherwise the main screen.
    case automatic
    /// A specific display, by CoreGraphics UUID string.
    case display(String)

    private static let defaultsKey = "notch.displayPreference"

    @MainActor
    static var current: DisplayPreference {
        get { load(from: .standard) }
        set { newValue.save(to: .standard) }
    }

    static func load(from defaults: UserDefaults) -> DisplayPreference {
        guard let id = defaults.string(forKey: defaultsKey), !id.isEmpty else { return .automatic }
        return .display(id)
    }

    func save(to defaults: UserDefaults) {
        switch self {
        case .automatic: defaults.removeObject(forKey: Self.defaultsKey)
        case .display(let id): defaults.set(id, forKey: Self.defaultsKey)
        }
    }

    /// The screen the island should use right now.
    @MainActor
    static func resolvedScreen() -> NSScreen? {
        resolve(current, screens: NSScreen.screens, main: NSScreen.main,
                uuid: { $0.displayUUID }, hasNotch: { $0.safeAreaInsets.top > 0 })
    }

    @MainActor
    static func automaticScreen() -> NSScreen? {
        automatic(screens: NSScreen.screens, main: NSScreen.main, hasNotch: { $0.safeAreaInsets.top > 0 })
    }

    /// Pure resolution: the chosen display if it is connected, else Automatic.
    static func resolve<S>(
        _ preference: DisplayPreference, screens: [S], main: S?,
        uuid: (S) -> String?, hasNotch: (S) -> Bool
    ) -> S? {
        if case .display(let id) = preference, let screen = screens.first(where: { uuid($0) == id }) {
            return screen
        }
        return automatic(screens: screens, main: main, hasNotch: hasNotch)
    }

    /// Automatic: the first screen with a notch, else the main screen, else any.
    /// An empty display set resolves to nil even when a stale `main` is handed
    /// in: during wake or clamshell transitions the screens can be momentarily
    /// gone, and placing the island on a disconnected display would strand it
    /// there until the next notification.
    static func automatic<S>(screens: [S], main: S?, hasNotch: (S) -> Bool) -> S? {
        guard !screens.isEmpty else { return nil }
        return screens.first(where: hasNotch) ?? main ?? screens.first
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Stable identifier for this display (survives reconnects).
    var displayUUID: String? {
        guard let id = displayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    var isBuiltIn: Bool {
        guard let id = displayID else { return false }
        return CGDisplayIsBuiltin(id) != 0
    }

    /// This screen's frame in CoreGraphics global coordinates (top-left origin
    /// at the primary display), as used by `CGWindowListCopyWindowInfo`.
    @MainActor
    var cgFrame: CGRect {
        Self.cgFrame(of: frame, primaryHeight: NSScreen.screens.first?.frame.height ?? frame.height)
    }

    /// Flips an AppKit (bottom-left origin) frame into CoreGraphics global
    /// coordinates (top-left origin at the primary display).
    nonisolated static func cgFrame(of frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
