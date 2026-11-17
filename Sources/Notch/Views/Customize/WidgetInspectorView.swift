import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Below the preview: the selected widget's size and, for App Shortcuts,
/// its apps.
struct WidgetInspectorView: View {
    let model: CustomizeModel
    let accent: Accent

    var body: some View {
        Group {
            if let widget = model.widget {
                VStack(alignment: .leading, spacing: 10) {
                    header(widget)
                    if widget.kind == .appShortcuts {
                        AppList(model: model, widget: widget, accent: accent)
                    }
                }
            } else if let page = model.page {
                Text(hint(for: page))
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hint(for page: Page) -> String {
        if case .widgets = page.content {
            return "Drag widgets from the gallery onto the preview. Click a widget to change its size."
        }
        return "\(page.name) is a built-in page. Drag it in the Pages list to change where it sits."
    }

    private func header(_ widget: WidgetItem) -> some View {
        HStack(spacing: 10) {
            Label(widget.kind.title, systemImage: widget.kind.symbol)
                .font(Theme.title)
                .foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            if widget.kind.sizes.count > 1 {
                Picker("Size", selection: Binding(
                    get: { widget.size },
                    set: { model.resize(widget: widget.id, to: $0) }
                )) {
                    ForEach(widget.kind.sizes, id: \.self) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Size")
            } else {
                Text(widget.size.title)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            Button("Remove") { model.remove(widget: widget.id) }
                .buttonStyle(SurfaceButtonStyle())
                .font(Theme.caption)
        }
    }
}

/// The apps in an App Shortcuts widget: remove with ⊖, add with the open
/// panel or by dropping `.app` bundles here.
private struct AppList: View {
    let model: CustomizeModel
    let widget: WidgetItem
    let accent: Accent

    @State private var targeted = false

    /// At the size's limit: Add App… is disabled and drops are refused.
    private var full: Bool { CustomizeModel.isFull(widget) }

    var body: some View {
        let limit = widget.kind.appLimit(for: widget.size)
        HStack(alignment: .center, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(widget.apps.enumerated()), id: \.offset) { index, app in
                        chip(app, index: index, shown: index < limit)
                    }
                    if widget.apps.isEmpty {
                        Text("Drop apps here")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(4)
            }
            .frame(maxWidth: .infinity)
            .card(highlighted: targeted, accent: accent, radius: Theme.chipRadius)

            VStack(alignment: .trailing, spacing: 4) {
                Button(action: chooseApps) {
                    Text("Add App…")
                        .font(Theme.label)
                        .foregroundStyle(Theme.base)
                }
                .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true))
                    .disabled(full)
                Text("\(min(widget.apps.count, limit)) of \(limit)")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { $0.pathExtension.lowercased() == "app" }
            guard !apps.isEmpty else { return false }
            // A full widget refuses the drop; addApps shows the limit message.
            model.addApps(apps, to: widget.id)
            return !full
        } isTargeted: { targeted = $0 && !full }
    }

    private func chip(_ app: AppRef, index: Int, shown: Bool) -> some View {
        let icon = AppShortcuts.icon(for: app)
        return HStack(spacing: 5) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "questionmark.app.dashed")
                        .resizable()
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(width: 18, height: 18)
            Text(app.name)
                .font(Theme.caption)
                .foregroundStyle(icon == nil ? Theme.textTertiary : Theme.text)
                .lineLimit(1)
            Button { model.removeApp(at: index, from: widget.id) } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(PressableStyle())
            .help("Remove \(app.name)")
            .accessibilityLabel("Remove \(app.name)")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .opacity(shown ? 1 : 0.5)
        .help(icon == nil ? "\(app.name) can't be found" : (shown ? app.name : "Hidden at this size"))
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        model.addApps(panel.urls, to: widget.id)
    }
}

extension WidgetSize {
    var title: String {
        switch self {
        case .small: "Small"
        case .tall: "Tall"
        case .wide: "Wide"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }
}
