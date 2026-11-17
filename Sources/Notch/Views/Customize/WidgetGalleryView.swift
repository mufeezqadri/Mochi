import SwiftUI

/// The widgets that can be added. Drag one onto the preview, or click to
/// place it wherever it fits on the previewed page.
struct WidgetGalleryView: View {
    let model: CustomizeModel
    let accent: Accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Widgets")
            let enabled = model.page.map { if case .widgets = $0.content { true } else { false } } ?? false
            ForEach(model.galleryKinds, id: \.self) { kind in
                GalleryTile(kind: kind, accent: accent, enabled: enabled) { model.add(kind: kind) }
            }
        }
    }
}

/// One gallery entry. Deliberately not a `Button`: on macOS a button tracks
/// the mouse from mouse-down to mouse-up, so `.draggable` on it never gets to
/// start a drag. A tap gesture and `.draggable` on a plain view coexist (a
/// click adds, a drag carries the kind to the preview).
private struct GalleryTile: View {
    let kind: WidgetKind
    let accent: Accent
    let enabled: Bool
    let add: () -> Void

    @State private var hovering = false

    var body: some View {
        let shape = SurfaceShape(radius: Theme.chipRadius)
        HStack(spacing: 8) {
            Image(systemName: kind.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent.accentText)
                .frame(width: 16)
            Text(kind.title)
                .font(Theme.caption)
                .foregroundStyle(Theme.text)
            Spacer(minLength: 0)
        }
        .padding(.init(top: 6, leading: 8, bottom: 6, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(hovering && enabled ? Theme.hover : Theme.card))
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).opacity(hovering && enabled ? 1 : 0.7))
        .contentShape(shape)
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovering = $0 }
        .animation(Theme.Motion.hover, value: hovering)
        .onTapGesture { if enabled { add() } }
        .draggable(kind.rawValue) {
            Label(kind.title, systemImage: kind.symbol)
                .font(Theme.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .card(accent: accent, radius: Theme.chipRadius)
                .environment(\.colorScheme, .dark)
        }
        .help(enabled ? "Drag onto the preview, or click to add" : "Select a widget page to add widgets")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Add \(kind.title)")
        .accessibilityAction { if enabled { add() } }
    }
}

/// A small uppercase heading for an editor section.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.label)
            .foregroundStyle(Theme.textTertiary)
            .accessibilityAddTraits(.isHeader)
    }
}
