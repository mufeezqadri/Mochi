import SwiftUI

/// The Shelf and the Clipboard in one tile. Wide, Tall and Large have room
/// for one, so a small Files | Clipboard switch picks which shows (a file
/// drag to the notch picks Files; see `NotchViewModel.shelfClipboardPane`):
/// two icons beside the strip on Wide, above the list on Tall, the named
/// switch on Large. Extra Large and Full show both side by side, so nothing
/// needs switching.
struct ShelfClipboardWidget: View {
    let model: NotchViewModel
    let size: WidgetSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch size {
        case .wide:
            HStack(spacing: 6) {
                PaneSwitch(model: model, iconsOnly: true, vertical: true)
                strip(vertical: false)
            }
        case .tall:
            VStack(spacing: 6) {
                PaneSwitch(model: model, iconsOnly: true)
                strip(vertical: true)
            }
        case .large, .small:
            single
        case .extraLarge, .full:
            HStack(spacing: Theme.grid) {
                ShelfView(model: model, compact: true)
                    .frame(maxWidth: .infinity)
                ClipboardView(store: model.clipboard, accent: model.accent, showsHero: false, compact: true,
                              requestKeyboard: { model.requestKeyboard?() })
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// The chosen pane as a strip (Wide) or a list (Tall).
    private func strip(vertical: Bool) -> some View {
        let pane = model.shelfClipboardPane
        return ZStack {
            switch pane {
            case .files:
                ShelfStrip(model: model, vertical: vertical)
                    .transition(.liquid(reduceMotion: reduceMotion))
            case .clipboard:
                ClipboardStrip(store: model.clipboard, accent: model.accent, vertical: vertical)
                    .transition(.liquid(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidAnimation(Theme.Motion.gentle, value: pane)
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
/// that flows between them. The Files side counts parked files. `iconsOnly`
/// drops the titles (they become tooltips) for Wide and Tall; `vertical`
/// stacks the two for Wide.
private struct PaneSwitch: View {
    let model: NotchViewModel
    var iconsOnly = false
    var vertical = false
    @Namespace private var wash

    var body: some View {
        let accent = model.accent
        let current = model.shelfClipboardPane
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        // Stacked, the pieces are near-square: soft squares read better
        // than capsules standing on end.
        let inner = vertical ? AnyShape(RoundedRectangle(cornerRadius: 9, style: .continuous)) : AnyShape(Capsule(style: .continuous))
        let outer = vertical ? AnyShape(RoundedRectangle(cornerRadius: 11, style: .continuous)) : AnyShape(Capsule(style: .continuous))
        layout {
            ForEach(ShelfClipboardPane.allCases, id: \.self) { pane in
                let selected = pane == current
                Button {
                    Theme.Motion.animate(Theme.Motion.gentle) { model.shelfClipboardPane = pane }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: pane.symbol)
                            .font(.system(size: Theme.buttonIconSize, weight: .semibold))
                        if !iconsOnly {
                            Text(pane.title)
                        }
                        if pane == .files, !model.shelf.items.isEmpty, !(iconsOnly && vertical) {
                            Text("\(model.shelf.items.count)")
                                .foregroundStyle(selected ? accent.accentText.opacity(0.75) : Theme.textTertiary)
                                .contentTransition(.numericText())
                        }
                    }
                    .buttonText()
                    .foregroundStyle(selected ? accent.accentText : Theme.textSecondary)
                    .padding(.horizontal, iconsOnly ? 7 : 9)
                    .frame(minWidth: iconsOnly ? 26 : nil)
                    .frame(height: iconsOnly && vertical ? 23 : 20)
                    .background {
                        if selected {
                            inner
                                .fill(accent.wash(0.18))
                                .overlay(inner.stroke(accent.hairline, lineWidth: 1).padding(0.5))
                                .matchedGeometryEffect(id: "wash", in: wash)
                        }
                    }
                    .contentShape(inner)
                }
                .buttonStyle(PressableStyle())
                .help(pane.title)
                .accessibilityLabel("Show \(pane.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(outer.fill(accent.card))
        .overlay(outer.stroke(Theme.hairline, lineWidth: 1).padding(0.5))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Shelf & Clipboard")
    }
}
