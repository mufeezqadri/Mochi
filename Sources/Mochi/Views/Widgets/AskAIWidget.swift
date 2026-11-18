import SwiftUI

/// The way into the AI pill from the notch: click to type a question.
/// Small shows the glyph and the shortcut; Wide looks like a field.
struct AskAIWidget: View {
    let size: WidgetSize
    let accent: Accent
    /// The shortcut, as text ("⌥Space").
    let shortcut: String
    var editing = false
    let onAsk: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: onAsk) {
            Group {
                if size == .wide { wide } else { small }
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, Theme.cardPaddingCompact)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .card(highlighted: hovering && !editing, accent: accent)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .disabled(editing)
        .onHover { hovering = $0 }
        .help("Ask AI (tap \(shortcut) to type, hold to talk)")
        .accessibilityLabel("Ask AI")
    }

    private var glyph: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(accent.accentText)
            .symbolEffect(.bounce, value: hovering)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                glyph
                Text("Ask AI")
                    .font(Theme.title)
                    .lineLimit(1)
            }
            Text(shortcut)
                .font(Theme.mono)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
    }

    private var wide: some View {
        HStack(spacing: 10) {
            glyph
            Text("Ask anything…")
                .font(Theme.body)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(shortcut)
                .font(Theme.mono)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(accent.raised))
                .overlay(Capsule().strokeBorder(accent.hairline, lineWidth: 1))
                .lineLimit(1)
                .fixedSize()
        }
    }
}
