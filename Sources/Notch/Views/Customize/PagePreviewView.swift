import SwiftUI

/// Page chips, then the selected page drawn exactly as the notch draws it:
/// the same `PageContentView` at the notch's real page size, on a black,
/// bottom-rounded panel. Widget pages take drops from the gallery and let
/// placed widgets be dragged, selected and removed.
struct PagePreviewView: View {
    @Bindable var model: CustomizeModel
    let notch: NotchViewModel

    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            chips
            panel
        }
    }

    // MARK: Chips

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) { chipRow }
    }

    private var chipRow: some View {
        HStack(spacing: 6) {
            ForEach(model.pages) { page in
                let on = page.id == model.page?.id
                Button { model.selectPage(page.id) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: page.symbol)
                            .font(.system(size: 10.5, weight: .bold))
                        Text(page.name)
                            .font(Theme.caption)
                            .lineLimit(1)
                    }
                    .foregroundStyle(on ? Theme.text : Theme.textSecondary)
                }
                .buttonStyle(SurfaceButtonStyle(accent: on ? notch.accent : nil))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    // MARK: Panel

    private var panel: some View {
        let size = notch.pageSize
        let shape = UnevenRoundedRectangle(
            bottomLeadingRadius: 30, bottomTrailingRadius: 30, style: .continuous
        )
        return ZStack(alignment: .topLeading) {
            if let page = model.page {
                if case .widgets = page.content {
                    widgetPage(page, size: size)
                } else {
                    // Feature pages preview as the real feature, but inert.
                    PageContentView(model: notch, page: page)
                        .frame(width: size.width, height: size.height)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .id(model.page?.id)
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, NotchLayout.bottomInset)
        .background(shape.fill(.black))
        .overlay(shape.stroke(notch.accent.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview of \(model.page?.name ?? "page")")
    }

    private func widgetPage(_ page: Page, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            CellGuides(size: size, targeted: targeted)
                .contentShape(Rectangle())
                .onTapGesture { model.selectedWidget = nil }
            PageContentView(
                model: notch,
                page: page,
                editing: $model.selectedWidget,
                overlay: { item in AnyView(WidgetEditOverlay(model: model, notch: notch, item: item, container: size)) }
            )
        }
        .frame(width: size.width, height: size.height)
        // One destination over the whole grid: the drop point picks the cell
        // (a per-cell destination would sit under the widgets covering it).
        .dropDestination(for: String.self) { payloads, location in
            guard let payload = payloads.first else { return false }
            return model.handleDrop(payload, at: WidgetGrid.cell(at: location, in: size, gap: Theme.grid))
        } isTargeted: { targeted = $0 }
    }
}

/// The 4 x 2 cells, faint, brighter while a drag is over the grid.
private struct CellGuides: View {
    let size: CGSize
    let targeted: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<(WidgetGrid.columns * WidgetGrid.rows), id: \.self) { i in
                let cell = GridPosition(column: i % WidgetGrid.columns, row: i / WidgetGrid.columns)
                let frame = WidgetGrid.frame(for: .small, at: cell, in: size, gap: Theme.grid)
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .opacity(targeted ? 1 : 0.5)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(Theme.Motion.hover, value: targeted)
        .accessibilityHidden(true)
    }
}

/// Drawn over each placed widget while editing: tap to select, drag to move,
/// ⊖ to remove.
private struct WidgetEditOverlay: View {
    let model: CustomizeModel
    let notch: NotchViewModel
    let item: WidgetItem
    /// The page area the grid is laid out in.
    let container: CGSize

    var body: some View {
        let selected = model.selectedWidget == item.id
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        ZStack(alignment: .topLeading) {
            // Same rule as the notch: only the first page's Now Playing
            // widget holds the artwork; anywhere else the slot stays empty.
            if notch.nowPlaying.track != nil, notch.artworkWidget?.widget.id == item.id {
                ArtworkStandIn(nowPlaying: notch.nowPlaying, accent: notch.accent)
            }
            shape
                .strokeBorder(notch.accent.gradient, lineWidth: 2)
                .opacity(selected ? 1 : 0)
            Button { model.remove(widget: item.id) } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Theme.text, Theme.low)
            }
            .buttonStyle(PressableStyle())
            .offset(x: -6, y: -6)
            .help("Remove \(item.kind.title)")
            .accessibilityLabel("Remove \(item.kind.title)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(shape)
        .onTapGesture { model.selectedWidget = item.id }
        // The last hover point is where a drag starts: remember which cell
        // of the widget it is, so a move keeps that cell under the pointer.
        .onContinuousHover { phase in
            if case .active(let point) = phase {
                model.hover(widget: item.id, offset: WidgetGrid.cellOffset(
                    at: point, of: item.size, in: container, gap: Theme.grid
                ))
            }
        }
        .draggable(CustomizeModel.movePrefix + item.id.uuidString) {
            Label(item.kind.title, systemImage: item.kind.symbol)
                .font(Theme.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .card(accent: notch.accent, radius: Theme.chipRadius)
                .environment(\.colorScheme, .dark)
        }
        .animation(Theme.Motion.hover, value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.kind.title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// In the notch the Now Playing artwork is drawn by the root (it travels
/// from the wing), so the widget only keeps its place. The preview has no
/// root artwork, so it draws a still copy (the same `ArtworkFace`) there.
private struct ArtworkStandIn: View {
    let nowPlaying: NowPlayingService
    let accent: Accent

    var body: some View {
        ArtworkFace(image: nowPlaying.artwork, accent: accent)
            .frame(width: NotchLayout.artworkSide, height: NotchLayout.artworkSide)
            .padding(.leading, Theme.cardPadding)
            .frame(maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
