import SwiftUI

struct ShelfView: View {
    let model: NotchViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shelf: ShelfStore { model.shelf }

    var body: some View {
        Group {
            if shelf.items.isEmpty {
                dropHint
                    .flowIn(index: 1)
                    .transition(.liquid(reduceMotion: reduceMotion))
            } else {
                HStack(spacing: Theme.spacing) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(shelf.items) { item in
                                ShelfTile(item: item, shelf: shelf, accent: model.accent)
                                    .transition(reduceMotion ? .opacity : .liquid(blur: 6, scale: 0.85, anchor: .center, offsetY: 0))
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card(highlighted: model.isDropTargeted, accent: model.accent)
                    .overlay(alignment: .bottom) {
                        if model.isDropTargeted { dropBadge }
                    }
                    .flowIn(index: 1)

                    VStack(spacing: Theme.spacing) {
                        ShelfAction(title: "AirDrop", symbol: "dot.radiowaves.left.and.right", accent: model.accent, tinted: true) {
                            shelf.airDrop()
                        }
                        ShelfAction(title: "Clear", symbol: "xmark", accent: model.accent, tinted: false) {
                            Theme.Motion.animate(Theme.Motion.settle) { shelf.clear() }
                        }
                    }
                    .frame(width: 96)
                    .flowIn(index: 2)
                }
                .transition(.liquid(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidAnimation(Theme.Motion.ripple, value: shelf.items)
        .liquidAnimation(Theme.Motion.ripple, value: model.isDropTargeted)
    }

    /// Said over a shelf that already holds files while a drag hovers.
    private var dropBadge: some View {
        Label("Drop here to keep it", systemImage: "tray.and.arrow.down.fill")
            .font(Theme.caption)
            .foregroundStyle(model.accent.accentText)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(model.accent.hover).overlay(Capsule().strokeBorder(model.accent.hairline)))
            .padding(.bottom, 8)
            .allowsHitTesting(false)
            .transition(reduceMotion ? .opacity : .liquid(blur: 4, scale: 0.94, anchor: .bottom, offsetY: 4))
    }

    private var dropHint: some View {
        let targeted = model.isDropTargeted
        let accent = model.accent
        return VStack(spacing: 8) {
            DriftingOrb(
                systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down",
                accent: accent, size: 48, excited: targeted
            )
            VStack(spacing: 2) {
                Text(targeted ? "Drop here to keep it" : "Drop files here")
                    .font(Theme.title)
                    .contentTransition(.opacity)
                Text("Park files in the notch, then drag them anywhere.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(highlighted: targeted, accent: accent)
        // A dashed inner tide-line says "container" without shouting.
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius - 6, style: .continuous)
                .strokeBorder(
                    targeted ? accent.accent.opacity(0.55) : accent.hairline,
                    style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 6])
                )
                .padding(6)
                .allowsHitTesting(false)
        }
        .liquidAnimation(Theme.Motion.ripple, value: targeted)
        .accessibilityElement(children: .combine)
    }
}

private struct ShelfTile: View {
    let item: ShelfStore.Item
    let shelf: ShelfStore
    let accent: Accent

    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: shelf.image(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .scaleEffect(hovering ? 1.04 : 1)
            MarqueeText(
                text: item.name,
                font: .system(size: 10, weight: .medium),
                color: hovering ? Theme.text : Theme.textSecondary,
                speed: 24, gap: 24, isActive: hovering
            )
            .frame(width: 68)
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: Theme.artworkRadius, style: .continuous)
                .fill(accent.hover)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.artworkRadius, style: .continuous)
                        .strokeBorder(accent.hairline, lineWidth: 1)
                )
                .opacity(hovering ? 1 : 0)
        }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { Theme.Motion.animate(Theme.Motion.ripple) { shelf.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Theme.text, Theme.hairline)
                }
                .buttonStyle(PressableStyle())
                .offset(x: 3, y: -3)
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                .accessibilityLabel("Remove \(item.name)")
            }
        }
        .contentShape(Rectangle())
        .onHover { h in Theme.Motion.animate(Theme.Motion.hover) { hovering = h } }
        .onTapGesture(count: 2) { shelf.open(item) }
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .contextMenu {
            Button("Open") { shelf.open(item) }
            Button("Show in Finder") { shelf.reveal(item) }
            Divider()
            Button("Remove from Shelf") { shelf.remove(item) }
        }
        .help(item.name)
    }
}

private struct ShelfAction: View {
    let title: String
    let symbol: String
    let accent: Accent
    /// The primary action wears the accent; the rest stay neutral.
    let tinted: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tinted ? accent.accent : Theme.textSecondary)
                    .frame(height: 18)
                Text(title)
                    .font(Theme.caption)
                    .foregroundStyle(hovering ? Theme.text : Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(highlighted: hovering, accent: accent)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
    }
}
