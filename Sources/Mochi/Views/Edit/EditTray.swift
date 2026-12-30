import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Below the page in edit mode: the widget gallery, or, with a widget
/// selected, its inspector. A status line says what to do or why an edit
/// was refused.
struct EditTray: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    let drag: EditDrag

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if let widget = editor.widget {
                    WidgetInspector(model: model, editor: editor, widget: widget)
                        .id(widget.id)
                        .transition(.liquid(blur: 4, scale: 0.98, anchor: .leading, offsetY: 0))
                } else {
                    WidgetGallery(model: model, editor: editor, drag: drag)
                        .transition(.liquid(blur: 4, scale: 0.98, anchor: .leading, offsetY: 0))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            statusLine
                .frame(height: 14, alignment: .leading)
        }
        .animation(Theme.Motion.gentle, value: editor.selectedWidget)
        .animation(Theme.Motion.gentle, value: editor.message)
        .animation(Theme.Motion.gentle, value: editor.madeRoomNote)
    }

    @ViewBuilder private var statusLine: some View {
        if let message = editor.message {
            HStack(spacing: 8) {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(Theme.warning)
                    .modifier(StatusText())
                    .help(message)
                    .accessibilityAddTraits(.updatesFrequently)
                if editor.newPageOffer != nil {
                    // The page is full and nothing can shrink: offer a fresh one.
                    Button("Add to a new page") {
                        Theme.Motion.animate(Theme.Motion.gentle) { editor.addToNewPage() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(model.accent.accentText)
                    .fixedSize()
                }
            }
        } else if let made = editor.madeRoomNote {
            Label(made, systemImage: "arrow.down.right.and.arrow.up.left")
                .foregroundStyle(Theme.textSecondary)
                .modifier(StatusText())
                .help(made)
                .accessibilityAddTraits(.updatesFrequently)
        } else if editor.widget == nil, let note = editor.note {
            Label(note, systemImage: "tray")
                .foregroundStyle(Theme.textTertiary)
                .modifier(StatusText())
        } else {
            Text(editor.widget == nil
                 ? "Drag a widget onto the page, or click a size to add it. Drag placed widgets to move or swap them."
                 : "Drag the widget to move it, or the corner grip to resize it. Click an empty spot to go back to the gallery.")
                .foregroundStyle(Theme.textTertiary)
                .modifier(StatusText())
        }
    }
}

private struct StatusText: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 10.5, weight: .medium))
            .lineLimit(1)
            .truncationMode(.tail)
            .transition(.opacity)
    }
}

// MARK: - Gallery

/// One card per widget kind, each showing live miniatures of every size it
/// comes in. Click a miniature to add that size where it fits, or drag it
/// onto the page. The strip scrolls sideways (a plain mouse wheel too; see
/// `NotchPanel`), and arrows at a cut-off edge page through it, so every
/// widget is in reach with any mouse.
private struct WidgetGallery: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    let drag: EditDrag

    nonisolated private static let space = "widget.gallery"
    /// Each card's leading and trailing edge in the visible strip.
    @State private var spans: [WidgetKind: ClosedRange<CGFloat>] = [:]
    @State private var width: CGFloat = 0

    var body: some View {
        let kinds = editor.galleryKinds
        let cards = kinds.compactMap { kind in spans[kind].map { GalleryPager.Card(id: kind, span: $0) } }
        let back = GalleryPager.back(cards, width: width)
        let forward = GalleryPager.forward(cards, width: width)
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                        GalleryCard(model: model, editor: editor, kind: kind, drag: drag)
                            .flowIn(index: min(index, 6) + 1)
                            .id(kind)
                            .onGeometryChange(for: ClosedRange<CGFloat>.self) { geometry in
                                let frame = geometry.frame(in: .named(Self.space))
                                return frame.minX...frame.maxX
                            } action: { spans[kind] = $0 }
                    }
                }
                .padding(.vertical, 1)
            }
            .scrollClipDisabled(false)
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: back == nil ? 0 : GalleryPager.fade)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: forward == nil ? 0 : GalleryPager.fade)
                }
            }
            .overlay(alignment: .leading) {
                if let back {
                    PageArrow(systemName: "chevron.left", label: "Earlier widgets") {
                        Theme.Motion.animate(Theme.Motion.gentle) { proxy.scrollTo(back, anchor: .trailing) }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .overlay(alignment: .trailing) {
                if let forward {
                    PageArrow(systemName: "chevron.right", label: "More widgets") {
                        Theme.Motion.animate(Theme.Motion.gentle) { proxy.scrollTo(forward, anchor: .leading) }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .animation(Theme.Motion.hover, value: back)
            .animation(Theme.Motion.hover, value: forward)
        }
        .accessibilityLabel("Widget gallery")
    }
}

/// Which gallery card an arrow scrolls to. Pure, so it can be tested.
enum GalleryPager {
    struct Card<ID: Hashable> {
        let id: ID
        /// Leading...trailing edge in the visible strip (0...width).
        let span: ClosedRange<CGFloat>
    }

    /// Width of the fade at a cut-off edge.
    static let fade: CGFloat = 28
    /// Points a card may hide under an edge before it counts as cut off.
    static let slack: CGFloat = 2

    /// The first card cut off on the right, to bring in at the leading
    /// edge; nil when everything to the right is in view.
    static func forward<ID>(_ cards: [Card<ID>], width: CGFloat) -> ID? {
        guard width > 0 else { return nil }
        let cut = cards.filter { $0.span.upperBound > width + slack }
        // A card already at the leading edge but wider than the strip can't
        // come any further left: move on to the one after it.
        return (cut.first { $0.span.lowerBound > slack } ?? cut.first)?.id
    }

    /// The last card cut off on the left, to bring in at the trailing edge;
    /// nil at the start.
    static func back<ID>(_ cards: [Card<ID>], width: CGFloat) -> ID? {
        guard width > 0 else { return nil }
        let cut = cards.filter { $0.span.lowerBound < -slack }
        return (cut.last { $0.span.upperBound < width - slack } ?? cut.last)?.id
    }
}

/// A round arrow at a cut-off edge of the gallery.
private struct PageArrow: View {
    let systemName: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(hovering ? Theme.text : Theme.textSecondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(hovering ? Theme.hover : Theme.card))
                .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                .scaleEffect(hovering ? 1.06 : 1)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct GalleryCard: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    let kind: WidgetKind
    let drag: EditDrag

    var body: some View {
        let accent = model.accent
        let placed = editor.placedLabel(of: kind)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(accent.accentText)
                Text(kind.title)
                    .font(Theme.caption)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let placed {
                    Text(placed)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(kind.sizes, id: \.self) { size in
                    Miniature(model: model, editor: editor, kind: kind, size: size, drag: drag)
                }
            }
        }
        .padding(8)
        .background(SurfaceShape(radius: Theme.chipRadius + 3).fill(accent.raised))
        .overlay(SurfaceShape(radius: Theme.chipRadius + 3).strokeBorder(accent.hairline, lineWidth: 1))
        .help(kind.blurb)
    }
}

/// A live, scaled-down widget at one size. Not a `Button`: a button tracks
/// the mouse from down to up, which would swallow the drag.
struct Miniature: View {
    static let scale: CGFloat = 0.4
    /// One ID for every sample widget (they are never stored).
    static let sampleID = UUID(uuidString: "5A3B1E00-0000-4000-8000-000000000000")!

    let model: NotchViewModel
    let editor: CustomizeModel
    let kind: WidgetKind
    let size: WidgetSize
    let drag: EditDrag

    @State private var hovering = false
    @State private var frameInSpace: CGRect = .zero
    /// Pointer offset inside the full-size widget where the drag started.
    @State private var grab: CGPoint?

    var body: some View {
        let accent = model.accent
        let full = WidgetGrid.frame(for: size, at: .origin, in: model.pageSize, gap: Theme.grid).size
        let enabled = editor.canAdd(kind, size: size)
        let carried = drag.carry?.kind == kind && drag.carry?.size == size
        let s = Self.scale
        VStack(spacing: 3) {
            WidgetView(model: model, item: Self.sample(kind, size), standIn: true)
                .frame(width: full.width, height: full.height)
                .allowsHitTesting(false)
                .scaleEffect(s, anchor: .topLeading)
                .frame(width: full.width * s, height: full.height * s, alignment: .topLeading)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cardRadius * s + 2, style: .continuous)
                        .strokeBorder(hovering && enabled ? accent.accent : Color.clear, lineWidth: 1.5)
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(EditDrag.space)) } action: { frameInSpace = $0 }
            Text(size.title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(hovering && enabled ? Theme.textSecondary : Theme.textTertiary)
        }
        .opacity(carried ? 0.35 : (enabled ? 1 : 0.4))
        .scaleEffect(hovering && enabled && !carried ? 1.04 : 1)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .onTapGesture { add() }
        .gesture(carryGesture(full: full))
        .help(enabled ? "Click to add, or drag onto the page" : reason)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title), \(size.title)")
        .accessibilityHint(enabled ? "Adds it to the page" : reason)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { add() }
    }

    /// The widget shown at `size`. App Shortcuts shows as many of the Mac's
    /// own apps as the size holds, so its miniature says what it does.
    static func sample(_ kind: WidgetKind, _ size: WidgetSize) -> WidgetItem {
        let apps = kind == .appShortcuts ? Array(sampleApps.prefix(kind.appLimit(for: size))) : []
        return WidgetItem(id: sampleID, kind: kind, size: size, position: .origin, apps: apps)
    }

    static let sampleApps: [AppRef] = [
        ("com.apple.finder", "/System/Library/CoreServices/Finder.app", "Finder"),
        ("com.apple.Safari", "/Applications/Safari.app", "Safari"),
        ("com.apple.Notes", "/System/Applications/Notes.app", "Notes"),
        ("com.apple.iCal", "/System/Applications/Calendar.app", "Calendar"),
        ("com.apple.mail", "/System/Applications/Mail.app", "Mail"),
        ("com.apple.Music", "/System/Applications/Music.app", "Music"),
        ("com.apple.Photos", "/System/Applications/Photos.app", "Photos"),
        ("com.apple.systempreferences", "/System/Applications/System Settings.app", "Settings"),
        ("com.apple.Maps", "/System/Applications/Maps.app", "Maps"),
        ("com.apple.MobileSMS", "/System/Applications/Messages.app", "Messages"),
        ("com.apple.reminders", "/System/Applications/Reminders.app", "Reminders"),
        ("com.apple.FaceTime", "/System/Applications/FaceTime.app", "FaceTime"),
        ("com.apple.Preview", "/System/Applications/Preview.app", "Preview"),
        ("com.apple.TextEdit", "/System/Applications/TextEdit.app", "TextEdit"),
        ("com.apple.AppStore", "/System/Applications/App Store.app", "App Store"),
        ("com.apple.Terminal", "/System/Applications/Utilities/Terminal.app", "Terminal"),
    ].map { AppRef(bundleID: $0.0, path: $0.1, name: $0.2) }

    /// Why this size can't be added right now.
    private var reason: String {
        if let why = editor.singletonReason(for: kind) { return why }
        return "There's no room for a \(size.title) \(kind.title) on this page."
    }

    private func add() {
        guard editor.canAdd(kind, size: size) else {
            editor.say(reason)
            return
        }
        Theme.Motion.animate(Theme.Motion.flow) { editor.add(kind: kind, size: size) }
    }

    private func carryGesture(full: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(EditDrag.space))
            .onChanged { value in
                let s = Self.scale
                let grab = grab ?? CGPoint(x: (value.startLocation.x - frameInSpace.minX) / s,
                                           y: (value.startLocation.y - frameInSpace.minY) / s)
                self.grab = grab
                let corner = CGPoint(x: value.location.x - grab.x, y: value.location.y - grab.y)
                if drag.carry == nil { editor.say(nil) }
                drag.carry = .init(kind: kind, size: size, corner: corner)
                let grid = drag.gridFrame
                drag.target = EditPlan.place(
                    kind, size: size,
                    corner: CGPoint(x: corner.x - grid.minX, y: corner.y - grid.minY),
                    pointer: CGPoint(x: value.location.x - grid.minX, y: value.location.y - grid.minY),
                    in: model.pageSize, among: editor.page?.widgets ?? [],
                    canAdd: editor.store.layout.canAdd(kind), gap: Theme.grid
                )
            }
            .onEnded { _ in
                let target = drag.target
                Theme.Motion.animate(Theme.Motion.flow) {
                    if let target {
                        if target.isAllowed {
                            editor.place(kind: kind, size: size, at: target.origin)
                        } else {
                            editor.say(editor.store.layout.canAdd(kind) ? LayoutError.doesNotFit.message : reason)
                        }
                    }
                    drag.carry = nil
                    drag.target = nil
                }
                grab = nil
            }
    }
}

/// The widget carried from the gallery, at full size under the pointer.
struct GalleryDragPreview: View {
    let model: NotchViewModel
    let drag: EditDrag

    var body: some View {
        if let carry = drag.carry {
            let full = WidgetGrid.frame(for: carry.size, at: .origin, in: model.pageSize, gap: Theme.grid).size
            WidgetView(model: model, item: Miniature.sample(carry.kind, carry.size), standIn: true)
                .frame(width: full.width, height: full.height)
                .opacity(0.88)
                .scaleEffect(drag.target == nil ? 0.92 : 1.0)
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                .offset(x: carry.corner.x, y: carry.corner.y)
                .allowsHitTesting(false)
                .animation(Theme.Motion.ripple, value: drag.target == nil)
                .transition(.opacity)
        }
    }
}

// MARK: - Inspector

/// The selected widget: its sizes, which page it is on, Remove, and for App
/// Shortcuts its apps with one-click suggestions.
struct WidgetInspector: View {
    /// The left column: title, size chips, Move to / Remove / Gallery.
    static let columnWidth: CGFloat = 292

    let model: NotchViewModel
    let editor: CustomizeModel
    let widget: WidgetItem

    var body: some View {
        let accent = model.accent
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: widget.kind.symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accent.accentText)
                    Text(widget.kind.title)
                        .font(Theme.title)
                        .lineLimit(1)
                }
                SizeChips(editor: editor, widget: widget, accent: accent)
                HStack(spacing: 6) {
                    moveMenu
                    Button {
                        Theme.Motion.animate(Theme.Motion.settle) { editor.remove(widget: widget.id) }
                    } label: {
                        Label("Remove", systemImage: "minus.circle")
                            .buttonText()
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(SurfaceButtonStyle(padding: .init(top: 4, leading: 8, bottom: 4, trailing: 8)))
                    Button {
                        Theme.Motion.animate(Theme.Motion.gentle) { editor.select(widget: nil) }
                    } label: {
                        Label("Gallery", systemImage: "square.grid.2x2")
                            .buttonText()
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(SurfaceButtonStyle(padding: .init(top: 4, leading: 8, bottom: 4, trailing: 8)))
                    .help("Back to the widget gallery")
                }
            }
            .frame(width: Self.columnWidth, alignment: .leading)

            Rectangle().fill(accent.hairline).frame(width: 1).padding(.vertical, 2)

            if widget.kind == .appShortcuts {
                AppPicker(model: model, editor: editor, widget: widget)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if widget.kind == .clock { clockCityMenu }
                    Text(widget.kind.blurb)
                        .font(Theme.body)
                        .foregroundStyle(Theme.textSecondary)
                    Text(widget.kind.sizes.count > 1
                         ? "Comes in \(widget.kind.sizes.map(\.title).joined(separator: ", "))."
                         : "Comes in one size.")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Tight enough that the App Shortcuts picker (label, chosen apps,
        // suggestions) stays inside the tray above the status line.
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SurfaceShape(radius: Theme.chipRadius + 3).fill(accent.raised))
        .overlay(SurfaceShape(radius: Theme.chipRadius + 3).strokeBorder(accent.hairline, lineWidth: 1))
    }

    /// The Clock's optional second city.
    private var clockCityMenu: some View {
        let settings = model.clockSettings
        return Menu {
            Button { settings.setSecondary(nil) } label: {
                Label("None", systemImage: settings.secondaryID == nil ? "checkmark" : "")
            }
            ForEach(ClockSettings.presets, id: \.self) { id in
                Button { settings.setSecondary(id) } label: {
                    Label(ClockSettings.cityLabel(for: TimeZone(identifier: id)!),
                          systemImage: settings.secondaryID == id ? "checkmark" : "")
                }
            }
        } label: {
            Label(settings.secondaryTimeZone.map { "Second city: \(ClockSettings.cityLabel(for: $0))" } ?? "Second city…",
                  systemImage: "globe")
                .buttonText()
                .foregroundStyle(Theme.textSecondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Show a second city's time beside the local one")
        .accessibilityLabel("Second city")
        .accessibilityValue(settings.secondaryTimeZone.map { ClockSettings.cityLabel(for: $0) } ?? "None")
    }

    private var moveMenu: some View {
        let here = editor.store.layout.page(of: widget.id)?.id
        return Menu {
            ForEach(editor.pages.filter { $0.id != here }) { page in
                Button { Theme.Motion.animate(Theme.Motion.gentle) { editor.move(widget: widget.id, toPage: page.id) } } label: {
                    Label(page.name, systemImage: page.symbol)
                }
            }
        } label: {
            Label("Move to", systemImage: "arrow.right.square")
                .buttonText()
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(editor.pages.count < 2)
        .help("Move this widget to another page")
    }
}

/// The sizes the widget comes in. A size the page has no room for is
/// dimmed; clicking it still says why.
struct SizeChips: View {
    let editor: CustomizeModel
    let widget: WidgetItem
    let accent: Accent

    var body: some View {
        // Extra Large reads "XL" where all six titles don't fit.
        ViewThatFits(in: .horizontal) {
            chips(short: false)
            chips(short: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Size")
    }

    private func chips(short: Bool) -> some View {
        let shape = SurfaceShape(radius: 8)
        return HStack(spacing: 2) {
            ForEach(widget.kind.sizes, id: \.self) { size in
                let on = size == widget.size
                let room = on || editor.canResize(widget: widget.id, to: size)
                Button {
                    guard !on else { return }
                    Theme.Motion.animate(Theme.Motion.flow) { editor.resize(widget: widget.id, to: size) }
                } label: {
                    Text(short ? size.shortTitle : size.title)
                        .buttonText()
                        .foregroundStyle(on ? Theme.base : Theme.text)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(SurfaceShape(radius: 6).fill(on ? accent.accent : Color.clear))
                        .opacity(room ? 1 : 0.4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.96))
                .help(on ? "\(size.title) is the current size" : (room ? "Make it \(size.title)" : "No room for \(size.title) on this page"))
                .accessibilityLabel(size.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(shape.fill(Theme.card))
        .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

// MARK: - Apps

/// The apps in an App Shortcuts widget (⊖ to remove) and, below, the apps
/// you can add with one click: the running ones first, then everything
/// installed. Choose… opens a file panel; `.app` files dropped here (or on
/// the widget) are added too. A full widget grows to fit when the page has
/// room.
private struct AppPicker: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    let widget: WidgetItem

    @State private var targeted = false
    @State private var running: [AppRef] = []
    private var installed: InstalledApps { InstalledApps.shared }

    var body: some View {
        let accent = model.accent
        let limit = widget.kind.appLimit(for: widget.size)
        let canAdd = editor.canAddApps(to: widget.id)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                SectionLabel("Apps \(min(widget.apps.count, limit)) of \(limit)")
                Spacer(minLength: 4)
                Button(action: choose) {
                    Text("Choose…").buttonText().foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(SurfaceButtonStyle(padding: .init(top: 2, leading: 8, bottom: 2, trailing: 8)))
                .help("Pick apps from a folder")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    if widget.apps.isEmpty {
                        Text("None yet. Click an app below, or drop one from Finder.")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .frame(height: 26)
                    }
                    ForEach(Array(widget.apps.enumerated()), id: \.element) { index, app in
                        AppChip(app: app, shown: index < limit) {
                            Theme.Motion.animate(Theme.Motion.ripple) { editor.removeApp(at: index, from: widget.id) }
                        }
                    }
                }
            }
            .frame(height: 28)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) {
                    ForEach(suggestions, id: \.self) { app in
                        SuggestionButton(app: app, dimmed: !canAdd) {
                            if canAdd {
                                Theme.Motion.animate(Theme.Motion.flow) { _ = editor.addApps(refs: [app], to: widget.id) }
                            } else {
                                editor.explainAppLimit(for: widget.id)
                            }
                        }
                    }
                }
            }
            .frame(height: 32)
            .background(SurfaceShape(radius: 8).fill(Theme.base).opacity(0.5))
        }
        .padding(3)
        .background(SurfaceShape(radius: 10).strokeBorder(accent.accent, lineWidth: 1.5).opacity(targeted ? 1 : 0))
        .frame(maxWidth: .infinity, alignment: .leading)
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { $0.pathExtension.lowercased() == "app" }
            guard !apps.isEmpty else { return false }
            return Theme.Motion.animate(Theme.Motion.flow) { editor.addApps(apps, to: widget.id) }
        } isTargeted: { targeted = $0 }
        .onAppear {
            running = AppShortcuts.runningApps()
            installed.load()
        }
    }

    private var suggestions: [AppRef] {
        AppShortcuts.suggestions(running: running, installed: installed.apps, excluding: widget.apps)
    }

    private func choose() {
        model.runModal {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.application]
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = false
            panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
            panel.prompt = "Add"
            guard panel.runModal() == .OK else { return }
            editor.addApps(panel.urls, to: widget.id)
        }
    }
}

private struct AppChip: View {
    let app: AppRef
    let shown: Bool
    let remove: () -> Void

    var body: some View {
        let icon = AppShortcuts.icon(for: app)
        HStack(spacing: 4) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "questionmark.app.dashed").resizable().foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(width: 18, height: 18)
            Text(app.name)
                .font(Theme.caption)
                .foregroundStyle(icon == nil ? Theme.textTertiary : Theme.text)
                .lineLimit(1)
            Button(action: remove) {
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
        .background(Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.hairline)))
        .opacity(shown ? 1 : 0.5)
        .help(icon == nil ? "\(app.name) can't be found" : (shown ? app.name : "Hidden at this size"))
    }
}

private struct SuggestionButton: View {
    let app: AppRef
    let dimmed: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let icon = AppShortcuts.icon(for: app) {
                    Image(nsImage: icon).resizable().interpolation(.high)
                } else {
                    Image(systemName: "app.dashed").resizable().foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(width: 24, height: 24)
            .padding(3)
            .background(SurfaceShape(radius: 7).fill(hovering ? Theme.hover : Color.clear))
            .overlay(alignment: .bottomTrailing) {
                if hovering, !dimmed {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 10, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Theme.base, Theme.text)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .opacity(dimmed ? 0.45 : 1)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help("Add \(app.name)")
        .accessibilityLabel("Add \(app.name)")
    }
}

// MARK: - Shared bits

/// A small uppercase heading.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.label)
            .foregroundStyle(Theme.textTertiary)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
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
        case .full: "Full"
        }
    }

    /// For a size chip where the full titles don't all fit.
    var shortTitle: String { self == .extraLarge ? "XL" : title }
}
