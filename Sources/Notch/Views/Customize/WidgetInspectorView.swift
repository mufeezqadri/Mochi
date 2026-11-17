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
                SizeControl(model: model, widget: widget, accent: accent)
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

/// The sizes the widget's kind comes in, as one segmented row. Built from
/// plain buttons rather than a segmented `Picker`: after a rejected resize
/// the system control went on showing the size that was refused, and it
/// can't dim single segments. A size the page has no room for is dimmed;
/// clicking it still says why.
private struct SizeControl: View {
    let model: CustomizeModel
    let widget: WidgetItem
    let accent: Accent

    var body: some View {
        let shape = SurfaceShape(radius: 8)
        HStack(spacing: 2) {
            ForEach(widget.kind.sizes, id: \.self) { size in
                let on = size == widget.size
                let room = on || model.canResize(widget: widget.id, to: size)
                Button {
                    if !on { model.resize(widget: widget.id, to: size) }
                } label: {
                    Text(size.title)
                        .font(Theme.caption)
                        .foregroundStyle(on ? Theme.base : Theme.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(SurfaceShape(radius: 6).fill(on ? accent.accent : Color.clear))
                        .opacity(room ? 1 : 0.4)
                }
                .buttonStyle(PressableStyle(scale: 0.96))
                .help(on ? "\(size.title) is the current size" : (room ? "Make it \(size.title)" : "No room for \(size.title) on this page"))
                .accessibilityLabel(size.title)
                .accessibilityValue(room ? "" : "No room on this page")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(shape.fill(Theme.card))
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
        .animation(Theme.Motion.hover, value: widget.size)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Size")
    }
}

/// The apps in an App Shortcuts widget: remove with ⊖, add with the open
/// panel or by dropping `.app` bundles here. A widget that is full at its
/// size grows to take more (see `CustomizeModel.addApps`), so Add App… is
/// never disabled: when the widget can't take another app, the button is
/// dimmed and clicking it says why.
private struct AppList: View {
    let model: CustomizeModel
    let widget: WidgetItem
    let accent: Accent

    @State private var targeted = false

    var body: some View {
        let limit = widget.kind.appLimit(for: widget.size)
        let canAdd = model.canAddApps(to: widget.id)
        HStack(alignment: .center, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(widget.apps.enumerated()), id: \.offset) { index, app in
                        chip(app, index: index, shown: index < limit)
                    }
                    if widget.apps.isEmpty {
                        Text("Drop apps here, or click Add App…")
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
                .opacity(canAdd ? 1 : 0.45)
                .help(canAdd ? "Choose apps to add" : "This widget can't take more apps")
                Text("\(min(widget.apps.count, limit)) of \(limit)")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { $0.pathExtension.lowercased() == "app" }
            guard !apps.isEmpty else { return false }
            // A widget that can't take them refuses the drop; addApps says why.
            return model.addApps(apps, to: widget.id)
        } isTargeted: { targeted = $0 && canAdd }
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
        guard model.canAddApps(to: widget.id) else {
            model.explainAppLimit(for: widget.id)
            return
        }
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
