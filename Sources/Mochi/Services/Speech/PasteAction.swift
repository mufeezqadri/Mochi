import AppKit
import ApplicationServices

/// Posts ⌘V into the app the user was working in.
///
/// Needs Accessibility. Access is checked silently every time; the system
/// prompt is shown only once, on the first Paste the user asks for.
@MainActor
enum PasteAction {
    static let promptedKey = "speech.paste.promptedAccessibility"

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// True when ⌘V can be posted. On the first refusal it asks for access.
    static func ensureTrusted(defaults: UserDefaults) -> Bool {
        if AXIsProcessTrusted() { return true }
        if !defaults.bool(forKey: promptedKey) {
            defaults.set(true, forKey: promptedKey)
            // The literal value of `kAXTrustedCheckOptionPrompt` (the global is
            // not concurrency-safe to reference under Swift 6).
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        return false
    }

    /// Brings `target` forward if needed, then posts ⌘V once focus has settled.
    /// The panel never takes key focus, so usually the target is already in front.
    static func sendCommandV(to target: NSRunningApplication?) {
        var delay = 0.08
        if let target, !target.isActive, !target.isTerminated {
            target.activate()
            delay = 0.22
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            postCommandV()
        }
    }

    private static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9 // kVK_ANSI_V
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
