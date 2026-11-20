import SwiftUI

/// The way into the AI pill from the notch: click to type a question.
/// Small shows the glyph and the shortcut; Wide looks like a field; Tall
/// stacks the glyph and shortcut over the invitation; Large is the field
/// over what it can do with the newest copied text (Summarize, Explain,
/// Translate, Fix Grammar), each opening the pill with that request.
struct AskAIWidget: View {
    let size: WidgetSize
    let accent: Accent
    /// The shortcut, as text ("⌥Space").
    let shortcut: String
    var editing = false
    /// Large: the newest copied text the suggestions act on (see `suggestion(in:)`).
    var clip: ClipboardStore.Item? = nil
    let onAsk: () -> Void
    /// Large: a suggestion was chosen for `clip`'s text.
    var onAction: (ClipboardAIAction, String) -> Void = { _, _ in }

    @State private var hovering = false

    /// What Large offers, in the clipboard menu's order.
    static let suggestedActions = ClipboardAIAction.menuActions

    /// The clip Large's suggestions act on: the newest one that offers them
    /// (copied text; not links, images or files).
    static func suggestion(in items: [ClipboardStore.Item]) -> ClipboardStore.Item? {
        items.first { ClipboardAIAction.isOffered(for: $0.kind) }
    }

    var body: some View {
        if size == .large {
            large
        } else {
            Button(action: onAsk) {
                Group {
                    switch size {
                    case .wide: wide
                    case .tall: tall
                    default: small
                    }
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
    }

    private var glyph: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(accent.accentText)
            .symbolEffect(.bounce, value: hovering)
    }

    private var shortcutChip: some View {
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
            shortcutChip
        }
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Image(systemName: "sparkles")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent.accentText)
                    .symbolEffect(.bounce, value: hovering)
                Spacer(minLength: 4)
                shortcutChip
            }
            Spacer(minLength: 6)
            Text("Ask AI")
                .font(Theme.title)
                .lineLimit(1)
            Text("Ask anything, or hold to talk.")
                .font(Theme.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }

    // MARK: Large

    private var large: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onAsk) {
                wide
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule(style: .continuous).fill(hovering && !editing ? accent.hover : accent.raised))
                    .overlay(Capsule(style: .continuous).strokeBorder(accent.hairline, lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle(scale: 0.98))
            .onHover { hovering = $0 }
            .help("Ask AI (tap \(shortcut) to type, hold to talk)")
            .accessibilityLabel("Ask AI")

            Group {
                if let clip {
                    (Text("Copied  ").foregroundStyle(Theme.textTertiary)
                        + Text(clip.text.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(Theme.textSecondary))
                } else {
                    Text("Copy some text, then pick what to do with it.")
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .font(Theme.caption)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 3)

            Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                GridRow {
                    suggestion(Self.suggestedActions[0])
                    suggestion(Self.suggestedActions[1])
                }
                GridRow {
                    suggestion(Self.suggestedActions[2])
                    suggestion(Self.suggestedActions[3])
                }
            }
        }
        .padding(.horizontal, Theme.cardPaddingCompact)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(accent: accent)
        .disabled(editing)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ask AI")
    }

    private func suggestion(_ action: ClipboardAIAction) -> some View {
        let available = clip != nil
        return Button {
            if let clip { onAction(action, clip.text) }
        } label: {
            Label(action.title, systemImage: Self.symbol(for: action))
                .buttonText()
                .foregroundStyle(available ? Theme.textSecondary : Theme.textTertiary)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(SurfaceButtonStyle(accent: accent, padding: EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)))
        .disabled(!available)
        .opacity(available ? 1 : 0.7)
        .help(available ? "\(action.title) the copied text" : "Copy some text first")
        .accessibilityLabel("\(action.title) the copied text")
    }

    private static func symbol(for action: ClipboardAIAction) -> String {
        switch action {
        case .summarize: "text.alignleft"
        case .explain: "lightbulb"
        case .translate: "globe"
        case .fixGrammar: "checkmark.seal"
        case .ask: "sparkles"
        }
    }
}
