import SwiftUI

/// The Shelf and the Clipboard in one tile. Large has room for one, so a
/// small Files | Clipboard switch at the top picks which shows (a file drag
/// to the notch picks Files; see `NotchViewModel.shelfClipboardPane`).
/// Extra Large and Full show both side by side, so nothing needs switching.
struct ShelfClipboardWidget: View {
    let model: NotchViewModel
    let size: WidgetSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if size == .large {
            single
        } else {
            HStack(spacing: Theme.grid) {
                ShelfView(model: model, compact: true)
                    .frame(maxWidth: .infinity)
                ClipboardView(store: model.clipboard, accent: model.accent, showsHero: false, compact: true,
                              requestKeyboard: { model.requestKeyboard?() })
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var single: some View {
        let pane = model.shelfClipboardPane
        return VStack(alignment: .leading, spacing: 6) {
            PaneSwitch(model: model)
            ZStack {
                switch pane {
                case .files:
                    ShelfView(model: model, compact: true)
                        .transition(.liquid(reduceMotion: reduceMotion))
                case .clipboard:
                    ClipboardView(store: model.clipboard, accent: model.accent, showsHero: false, compact: true,
                              requestKeyboard: { model.requestKeyboard?() })
                        .transition(.liquid(reduceMotion: reduceMotion))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .liquidAnimation(Theme.Motion.gentle, value: pane)
    }
}

/// Files | Clipboard: two small capsules, the chosen one lit by a soft wash
/// that flows between them. The Files side counts parked files.
private struct PaneSwitch: View {
    let model: NotchViewModel
    @Namespace private var wash

    var body: some View {
        let accent = model.accent
        let current = model.shelfClipboardPane
        HStack(spacing: 2) {
            ForEach(ShelfClipboardPane.allCases, id: \.self) { pane in
                let selected = pane == current
                Button {
                    Theme.Motion.animate(Theme.Motion.gentle) { model.shelfClipboardPane = pane }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: pane.symbol)
                            .font(.system(size: Theme.buttonIconSize, weight: .semibold))
                        Text(pane.title)
                        if pane == .files, !model.shelf.items.isEmpty {
                            Text("\(model.shelf.items.count)")
                                .foregroundStyle(selected ? accent.accentText.opacity(0.75) : Theme.textTertiary)
                                .contentTransition(.numericText())
                        }
                    }
                    .buttonText()
                    .foregroundStyle(selected ? accent.accentText : Theme.textSecondary)
                    .padding(.horizontal, 9)
                    .frame(height: 20)
                    .background {
                        if selected {
                            Capsule(style: .continuous)
                                .fill(accent.wash(0.18))
                                .overlay(Capsule(style: .continuous).strokeBorder(accent.hairline, lineWidth: 1))
                                .matchedGeometryEffect(id: "wash", in: wash)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Show \(pane.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule(style: .continuous).fill(accent.card))
        .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Shelf & Clipboard")
    }
}
