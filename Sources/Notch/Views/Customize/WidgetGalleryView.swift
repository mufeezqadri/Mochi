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
                Button { model.add(kind: kind) } label: {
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(SurfaceButtonStyle(radius: Theme.chipRadius, padding: .init(top: 6, leading: 8, bottom: 6, trailing: 8)))
                .disabled(!enabled)
                .draggable(kind.rawValue) {
                    Label(kind.title, systemImage: kind.symbol)
                        .font(Theme.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .card(accent: accent, radius: Theme.chipRadius)
                        .environment(\.colorScheme, .dark)
                }
                .help(enabled ? "Drag onto the preview, or click to add" : "Select a widget page to add widgets")
            }
        }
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
