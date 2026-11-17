import SwiftUI

/// The pages in header order: drag to reorder, rename inline, pick a symbol,
/// ⊖ to delete, and an Add Page menu.
struct PageListView: View {
    @Bindable var model: CustomizeModel
    let accent: Accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel("Pages")
                Spacer()
                addMenu
            }
            List(selection: Binding(
                get: { model.page?.id },
                set: { if let id = $0 { model.selectPage(id) } }
            )) {
                ForEach(model.pages) { page in
                    PageRow(model: model, page: page, accent: accent)
                        .tag(page.id)
                        .listRowBackground(Color.clear)
                }
                .onMove { model.movePages(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .frame(height: CGFloat(PageLayout.maxPages) * 30 + 8)

            if let note = model.note {
                Text(note)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Button("Widgets") { model.addWidgetPage() }
                .disabled(!model.canAddWidgetPage)
            ForEach(Feature.allCases, id: \.self) { feature in
                Button(feature.title) { model.addFeaturePage(feature) }
                    .disabled(!model.canAdd(feature))
            }
        } label: {
            Label("Add Page", systemImage: "plus")
                .font(Theme.caption)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(!model.canAddWidgetPage && !Feature.allCases.contains { model.canAdd($0) })
        .help("Add a page")
    }
}

private struct PageRow: View {
    let model: CustomizeModel
    let page: Page
    let accent: Accent

    @State private var name: String
    @State private var picking = false
    @FocusState private var focused: Bool

    init(model: CustomizeModel, page: Page, accent: Accent) {
        self.model = model
        self.page = page
        self.accent = accent
        _name = State(initialValue: page.name)
    }

    var body: some View {
        HStack(spacing: 6) {
            Button { picking = true } label: {
                Image(systemName: page.symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent.accentText)
                    .frame(width: 24, height: 22)
            }
            .buttonStyle(SurfaceButtonStyle(radius: 7, padding: .init()))
            .popover(isPresented: $picking, arrowEdge: .bottom) {
                SymbolPicker(selected: page.symbol, accent: accent) { symbol in
                    model.setSymbol(page.id, symbol)
                    picking = false
                }
            }
            .help("Choose a symbol")
            .accessibilityLabel("Symbol for \(page.name)")

            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .font(Theme.caption)
                .foregroundStyle(Theme.text)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, now in if !now { commit() } }
                .onChange(of: page.name) { _, new in if !focused { name = new } }
                .accessibilityLabel("Page name")

            Button { model.removePage(page.id) } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(PressableStyle())
            .disabled(model.pages.count <= 1)
            .help("Delete page")
            .accessibilityLabel("Delete \(page.name)")
        }
        .frame(height: 26)
    }

    private func commit() {
        model.rename(page.id, to: name)
        name = model.pages.first { $0.id == page.id }?.name ?? name
    }
}
