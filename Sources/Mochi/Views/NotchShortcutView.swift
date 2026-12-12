import SwiftUI

/// A small panel for recording the notch's global shortcut. It reuses the
/// same recorder as the AI pill and screen recorder.
struct NotchShortcutView: View {
    var accent: Accent
    let apply: (Shortcut) -> String?
    var onRecording: (Bool) -> Void = { _ in }
    var done: () -> Void = {}

    @State private var current: Shortcut

    init(shortcut: Shortcut, accent: Accent, apply: @escaping (Shortcut) -> String?,
         onRecording: @escaping (Bool) -> Void = { _ in }, done: @escaping () -> Void = {}) {
        self.accent = accent
        self.apply = apply
        self.onRecording = onRecording
        self.done = done
        _current = State(initialValue: shortcut)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Notch Shortcut")
                    .font(Theme.title)
                Spacer()
                Button("Done", action: done)
                    .buttonText()
                    .foregroundStyle(Theme.base)
                    .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
            }
            Text("Click the shortcut, then press the new keys. Esc cancels.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            ShortcutRecorder(
                shortcut: current,
                accent: accent,
                defaultShortcut: .toggleNotch,
                apply: { candidate in
                    let problem = apply(candidate)
                    if problem == nil { current = candidate }
                    return problem
                },
                onRecording: onRecording
            )
        }
        .padding(14)
        .frame(width: 340)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.base)
                .overlay(EdgeHighlight(cornerRadius: 22, intensity: 0.12))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        }
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
    }
}
