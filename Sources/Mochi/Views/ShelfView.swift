import SwiftUI

struct ShelfView: View {
    let model: NotchViewModel
    /// Inside Shelf & Clipboard: a smaller empty state and icon-only actions,
    /// so it fits half a tile or under the Files | Clipboard switch.
    var compact = false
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
                                ShelfTile(item: item, shelf: shelf, accent: model.accent, compact: compact)
                                    .transition(reduceMotion ? .opacity : .liquid(blur: 6, scale: 0.85, anchor: .center, offsetY: 0))
                            }
                        }
                        .padding(compact ? 4 : 8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card(highlighted: model.isDropTargeted, accent: model.accent)
                    .overlay(alignment: .bottom) {
                        if model.isDropTargeted { dropBadge }
                    }
                    .flowIn(index: 1)

                    VStack(spacing: Theme.spacing) {
                        ShelfAction(title: "AirDrop", symbol: "dot.radiowaves.left.and.right", accent: model.accent, tinted: true, compact: compact) {
                            shelf.airDrop()
                        }
                        ShelfAction(title: "Clear", symbol: "xmark", accent: model.accent, tinted: false, compact: compact) {
                            Theme.Motion.animate(Theme.Motion.settle) { shelf.clear() }
                        }
                    }
                    .frame(width: compact ? 40 : 96)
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
        return VStack(spacing: compact ? 5 : 8) {
            DriftingOrb(
                systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down",
                accent: accent, size: compact ? 30 : 48, excited: targeted
            )
            VStack(spacing: 2) {
                Text(targeted ? "Drop here to keep it" : "Drop files here")
                    .font(Theme.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.opacity)
                Text(compact ? "Park files, then drag them anywhere." : "Park files in the notch, then drag them anywhere.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .lineLimit(compact ? 2 : nil)
            }
            .padding(.horizontal, compact ? 8 : 0)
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
    /// Smaller, to fit under Shelf & Clipboard's switch.
    var compact = false

    @State private var hovering = false

    var body: some View {
        VStack(spacing: compact ? 4 : 6) {
            Image(nsImage: shelf.image(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: compact ? 44 : 52, height: compact ? 44 : 52)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                .scaleEffect(hovering ? 1.04 : 1)
            MarqueeText(
                text: item.name,
                font: .system(size: 10, weight: .medium),
                color: hovering ? Theme.text : Theme.textSecondary,
                speed: 24, gap: 24, isActive: hovering, truncation: .middle
            )
            .frame(width: compact ? 60 : 68)
        }
        .padding(compact ? 6 : 8)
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
    /// Icon only (the title becomes the tooltip).
    var compact = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tinted ? accent.accent : Theme.textSecondary)
                    .frame(height: 18)
                if !compact {
                    Text(title)
                        .buttonText()
                        .foregroundStyle(hovering ? Theme.text : Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(highlighted: hovering, accent: accent)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The Shelf in one row (Wide) or one column (Tall): file icons in a
/// scrolling strip or list, with AirDrop and Clear beside or below.
/// Double-click opens a file, dragging takes it out; names are in the
/// tooltips on Wide and beside the icons on Tall.
struct ShelfStrip: View {
    let model: NotchViewModel
    /// Tall: a list with names, the actions below.
    let vertical: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shelf: ShelfStore { model.shelf }

    var body: some View {
        Group {
            if shelf.items.isEmpty {
                hint
                    .transition(.liquid(reduceMotion: reduceMotion))
            } else if vertical {
                VStack(spacing: Theme.spacing) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(shelf.items) { item in
                                ShelfFile(item: item, shelf: shelf, accent: model.accent, showsName: true)
                                    .transition(reduceMotion ? .opacity : .liquid(blur: 4, scale: 0.9, anchor: .leading, offsetY: 0))
                            }
                        }
                        .padding(5)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card(highlighted: model.isDropTargeted, accent: model.accent)
                    HStack(spacing: Theme.spacing) { actions }
                        .frame(height: 28)
                }
                .transition(.liquid(reduceMotion: reduceMotion))
            } else {
                HStack(spacing: Theme.spacing) {
                    EdgeFadeScroll(fade: 16) {
                        HStack(spacing: 4) {
                            ForEach(shelf.items) { item in
                                ShelfFile(item: item, shelf: shelf, accent: model.accent, showsName: false)
                                    .transition(reduceMotion ? .opacity : .liquid(blur: 6, scale: 0.85, anchor: .center, offsetY: 0))
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .card(highlighted: model.isDropTargeted, accent: model.accent)
                    VStack(spacing: 4) { actions }
                        .frame(width: 40)
                }
                .transition(.liquid(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidAnimation(Theme.Motion.ripple, value: shelf.items)
        .liquidAnimation(Theme.Motion.ripple, value: model.isDropTargeted)
    }

    @ViewBuilder private var actions: some View {
        ShelfAction(title: "AirDrop", symbol: "dot.radiowaves.left.and.right", accent: model.accent, tinted: true, compact: true) {
            shelf.airDrop()
        }
        ShelfAction(title: "Clear", symbol: "xmark", accent: model.accent, tinted: false, compact: true) {
            Theme.Motion.animate(Theme.Motion.settle) { shelf.clear() }
        }
    }

    /// "Drop files here" in the dashed tray: beside the emblem on Wide,
    /// under it on Tall.
    private var hint: some View {
        let targeted = model.isDropTargeted
        let accent = model.accent
        let title = Text(targeted ? "Drop here to keep it" : "Drop files here")
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .contentTransition(.opacity)
        let detail = Text("Park files, then drag them anywhere.")
            .font(Theme.caption)
            .foregroundStyle(Theme.textTertiary)
        return Group {
            if vertical {
                VStack(spacing: 5) {
                    DriftingOrb(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down",
                                accent: accent, size: 34, excited: targeted)
                    title
                    detail.multilineTextAlignment(.center).lineLimit(2)
                }
                .padding(.horizontal, 10)
            } else {
                HStack(spacing: 10) {
                    DriftingOrb(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down",
                                accent: accent, size: 30, excited: targeted)
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        detail.lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card(highlighted: targeted, accent: accent)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardRadius - 5, style: .continuous)
                .strokeBorder(
                    targeted ? accent.accent.opacity(0.55) : accent.hairline,
                    style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 6])
                )
                .padding(5)
                .allowsHitTesting(false)
        }
        .liquidAnimation(Theme.Motion.ripple, value: targeted)
        .accessibilityElement(children: .combine)
    }
}

/// One parked file in a strip: its icon (and name, in a list). Double-click
/// opens it, a drag takes it out, the context menu has the rest.
private struct ShelfFile: View {
    let item: ShelfStore.Item
    let shelf: ShelfStore
    let accent: Accent
    let showsName: Bool

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: shelf.image(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: showsName ? 22 : 34, height: showsName ? 22 : 34)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .scaleEffect(hovering ? 1.05 : 1)
            if showsName {
                Text(item.name)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hovering ? Theme.text : Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
        }
        .padding(showsName ? 3 : 4)
        .background {
            RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
                .fill(accent.hover)
                .opacity(hovering ? 1 : 0)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityHint("Double-click to open, or drag it out")
    }
}
