import AppKit
import Carbon.HIToolbox
import SwiftUI

extension Shortcut {
    /// Carbon modifier mask for AppKit modifier flags.
    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        return mask
    }

    /// The shortcut a key-down describes.
    init(event: NSEvent) {
        self.init(
            keyCode: UInt32(event.keyCode),
            modifiers: Self.carbonModifiers(event.modifierFlags.intersection(.deviceIndependentFlagsMask)),
            keyName: Self.name(forKeyCode: Int(event.keyCode), characters: event.charactersIgnoringModifiers)
        )
    }
}

/// Catches the next key-down in this app while recording.
@MainActor
final class KeyCatcher {
    private var monitor: Any?

    func start(_ handle: @escaping @MainActor (NSEvent) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// Shows the shortcut; click it, then press the new keys (Esc cancels).
struct ShortcutRecorder: View {
    let shortcut: Shortcut
    var accent: Accent
    /// What Reset goes back to.
    var defaultShortcut: Shortcut = .askAI
    /// Applies a new shortcut; returns a problem to show, or nil when it took.
    var apply: (Shortcut) -> String?
    /// Recording started or stopped (the global shortcut pauses meanwhile).
    var onRecording: (Bool) -> Void

    @State private var recording = false
    @State private var problem: String?
    @State private var catcher = KeyCatcher()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    recording ? stop() : start()
                } label: {
                    Text(recording ? "Press the new shortcut…" : shortcut.display)
                        .font(recording ? Theme.caption : .system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(recording ? Theme.base : Theme.text)
                        .frame(minWidth: 96)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: recording))
                if shortcut != defaultShortcut, !recording {
                    Button("Reset") { set(defaultShortcut) }
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .buttonStyle(SurfaceButtonStyle(accent: accent))
                }
            }
            if let problem {
                Text(problem)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        problem = nil
        recording = true
        onRecording(true)
        catcher.start { event in
            if event.keyCode == UInt16(kVK_Escape), event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                stop()
                return
            }
            let candidate = Shortcut(event: event)
            guard candidate.isUsable else {
                problem = "Use ⌘, ⌥ or ⌃ with a key, so ordinary typing isn't caught."
                return
            }
            stop()
            set(candidate)
        }
    }

    private func stop() {
        catcher.stop()
        if recording {
            recording = false
            onRecording(false)
        }
    }

    private func set(_ candidate: Shortcut) {
        problem = apply(candidate)
    }
}
