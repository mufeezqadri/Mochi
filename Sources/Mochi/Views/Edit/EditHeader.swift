import SwiftUI

/// The header in edit mode: the page tabs (click to switch), a menu for the
/// current page (rename, symbol, order, delete), + to add a page, and Done.
struct EditHeader: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    @Namespace private var tabSelection
    @State private var renaming: Page.ID?
    @State private var draft = ""
    @FocusState private var nameFocused: Bool

    /// Room for the + and page-menu buttons beside the tabs.
    private static let controlsWidth: CGFloat = 52
    /// Room for the battery menu beside Done.
    private static let batteryMenuWidth: CGFloat = 26

    var body: some View {
        let pages = editor.pages
        let current = editor.page?.id
        let accent = model.accent
        let fit = HeaderMetrics.fit(
            pageCount: pages.count,
            selectedTitleWidth: HeaderMetrics.titleWidth(editor.page?.name ?? ""),
            available: HeaderMetrics.available(
                panelWidth: model.expandedSize.width,
                notchWidth: model.notchSize.width,
                contentInset: model.expandedContentInset,
                island: model.isFloatingIsland
            ) - Self.controlsWidth - Self.batteryMenuWidth
        )
        HStack(spacing: 0) {
            HStack(spacing: HeaderMetrics.tabSpacing) {
                ForEach(pages) { page in
                    if renaming == page.id {
                        nameField(page)
                    } else {
                        TabButton(
                            title: page.name, symbol: page.symbol, selected: current == page.id, fit: fit,
                            badge: 0, live: false, accent: accent, namespace: tabSelection
                        ) {
                            commitRename()
                            model.select(page.id)
                        }
                    }
                }
                if let page = editor.page { pageMenu(page) }
                GlyphButton(systemName: "plus", size: 10, tint: editor.canAddPage ? Theme.textSecondary : Theme.textQuaternary,
                            label: "Add page") {
                    commitRename()
                    if editor.canAddPage {
                        Theme.Motion.animate(Theme.Motion.gentle) { editor.addWidgetPage() }
                    } else {
                        editor.say(LayoutError.tooManyPages.message)
                    }
                }
                .help("Add a page")
            }
            Spacer(minLength: model.isFloatingIsland ? HeaderMetrics.islandGap : model.notchSize.width + 12)
            batteryMenu
            Button {
                commitRename()
                model.endEditing()
            } label: {
                Text("Done")
                    .buttonText()
                    .foregroundStyle(Theme.base)
                    .padding(.horizontal, 6)
            }
            .buttonStyle(SurfaceButtonStyle(accent: accent, prominent: true, padding: .init(top: 4, leading: 10, bottom: 4, trailing: 10)))
            .keyboardShortcut(.defaultAction)
            .help("Finish editing")
        }
        .padding(.horizontal, HeaderMetrics.headerPadding)
    }

    /// Picks when the header shows the battery; the same setting as the
    /// status menu's "Battery in Header". Lives here because the header
    /// itself is replaced by this one while editing.
    private var batteryMenu: some View {
        @Bindable var model = model
        return Menu {
            Picker("Battery in Header", selection: $model.headerBattery) {
                ForEach(HeaderBatteryMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: model.battery.symbolName)
                .font(.system(size: 13, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(model.headerBattery == .never ? Theme.textQuaternary : Theme.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 22, height: 22)
        .help("Battery in the header: \(model.headerBattery.title)")
        .accessibilityLabel("Battery in header")
        .accessibilityValue(model.headerBattery.title)
    }

    private func pageMenu(_ page: Page) -> some View {
        let index = editor.pages.firstIndex { $0.id == page.id } ?? 0
        return Menu {
            Button("Rename…") { startRename(page) }
            Menu("Symbol") {
                ForEach(SymbolPicker.choices, id: \.self) { symbol in
                    Button { editor.setSymbol(page.id, symbol) } label: {
                        Label(symbol, systemImage: symbol)
                    }
                }
            }
            Divider()
            Button("Move Left") { Theme.Motion.animate(Theme.Motion.gentle) { editor.shiftPage(page.id, by: -1) } }
                .disabled(index == 0)
            Button("Move Right") { Theme.Motion.animate(Theme.Motion.gentle) { editor.shiftPage(page.id, by: 1) } }
                .disabled(index >= editor.pages.count - 1)
            Divider()
            Button("Delete Page", role: .destructive) {
                Theme.Motion.animate(Theme.Motion.gentle) { editor.removePage(page.id) }
            }
            .disabled(editor.pages.count <= 1)
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 18, height: 22)
        .help("Rename, reorder or delete \(page.name)")
        .accessibilityLabel("Page options for \(page.name)")
    }

    private func nameField(_ page: Page) -> some View {
        TextField("Name", text: $draft)
            .textFieldStyle(.plain)
            .font(Theme.caption)
            .foregroundStyle(Theme.text)
            .focused($nameFocused)
            .onSubmit(commitRename)
            .onExitCommand { renaming = nil }
            .frame(width: 96, height: 24)
            .padding(.horizontal, 8)
            .background(Capsule().fill(model.accent.hover).overlay(Capsule().strokeBorder(model.accent.accent, lineWidth: 1)))
            .onChange(of: nameFocused) { _, focused in if !focused { commitRename() } }
            .accessibilityLabel("Page name")
    }

    private func startRename(_ page: Page) {
        draft = page.name
        renaming = page.id
        model.requestKeyboard?()
        Task { @MainActor in nameFocused = true }
    }

    private func commitRename() {
        guard let id = renaming else { return }
        renaming = nil
        editor.rename(id, to: draft)
    }
}
