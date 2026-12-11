import AppKit
import SwiftUI

/// Drag state shared by the edit canvas, the tray and the floating preview.
@MainActor
@Observable
final class EditDrag {
    /// Coordinate space of the open panel's content in edit mode.
    nonisolated static let space = "notch.edit"

    /// The page grid's frame in `space`.
    var gridFrame: CGRect = .zero

    /// A gallery miniature being carried: its kind and size, and where the
    /// full-size widget's top-leading corner is (in `space`).
    struct Carry: Equatable {
        var kind: WidgetKind
        var size: WidgetSize
        var corner: CGPoint
    }
    var carry: Carry?

    /// The placed widget being moved or resized.
    var moving: WidgetItem.ID?
    var resizing: WidgetItem.ID?
    /// The stretched frame while resizing (grid coordinates), so the grip
    /// feels attached to the pointer before the size snaps.
    var rubberBand: CGRect?

    /// Where the drag in progress would land.
    var target: DropTarget?

    var isActive: Bool { carry != nil || moving != nil || resizing != nil }
}

/// The page in edit mode: the same widgets on the same grid, with cell
/// guides, a gentle sway, ⊖ to remove, drag to move (swapping when the spot
/// is held by one widget that fits where this one was) and, on the selected
/// widget, a grip to resize. A ghost shows where a drag would land.
struct EditCanvas: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    let page: Page
    let drag: EditDrag

    var body: some View {
        let size = model.pageSize
        let accent = model.accent
        ZStack(alignment: .topLeading) {
            CellGuides(size: size, accent: accent, lit: drag.isActive)
                .contentShape(Rectangle())
                .onTapGesture { Theme.Motion.animate(Theme.Motion.ripple) { editor.select(widget: nil) } }

            if page.widgets.isEmpty, drag.carry == nil {
                Label("Drag widgets here from below, or click one to add it", systemImage: "arrow.down.to.line")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            ForEach(page.widgets) { item in
                EditableWidget(model: model, editor: editor, item: item, container: size, drag: drag)
                    // A carried widget rides above its ghost; a resizing one
                    // stays under it so the snapped size reads clearly.
                    .zIndex(drag.moving == item.id ? 3 : (drag.resizing == item.id ? 1 : 0))
            }

            DropGhosts(drag: drag, items: page.widgets, container: size, accent: accent)
                .zIndex(2)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(EditDrag.space)) } action: { drag.gridFrame = $0 }
        .animation(Theme.Motion.flow, value: page.widgets)
    }
}

/// The 4 x 2 cells, faint dashes that brighten while something is dragged.
struct CellGuides: View {
    let size: CGSize
    let accent: Accent
    let lit: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<(WidgetGrid.columns * WidgetGrid.rows), id: \.self) { i in
                let cell = GridPosition(column: i % WidgetGrid.columns, row: i / WidgetGrid.columns)
                let frame = WidgetGrid.frame(for: .small, at: cell, in: size, gap: Theme.grid)
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(lit ? accent.hairline : Theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
                    .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(accent.raised.opacity(0.5)))
                    .opacity(lit ? 1 : 0.6)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(Theme.Motion.hover, value: lit)
        .accessibilityHidden(true)
    }
}

/// Where the current drag would land: an accent outline when it can go
/// there (with ⇄ and the partner's new place for a swap), a warm one when
/// it can't. While resizing, a hairline follows the pointer too.
private struct DropGhosts: View {
    let drag: EditDrag
    let items: [WidgetItem]
    let container: CGSize
    let accent: Accent

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let band = drag.rubberBand {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(accent.accent.opacity(0.5), lineWidth: 1)
                    .frame(width: band.width, height: band.height)
                    .offset(x: band.minX, y: band.minY)
            }
            if let target = drag.target {
                ghost(size: target.size, origin: target.origin, allowed: target.isAllowed,
                      symbol: target.isAllowed ? (isSwap(target) ? "arrow.left.arrow.right" : nil) : "nosign")
            }
        }
        .frame(width: container.width, height: container.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .animation(Theme.Motion.ripple, value: drag.target)
    }

    private func isSwap(_ target: DropTarget) -> Bool {
        if case .swap = target.placement { return true }
        return false
    }

    private func ghost(size: WidgetSize, origin: GridPosition, allowed: Bool, symbol: String?) -> some View {
        let frame = WidgetGrid.frame(for: size, at: origin, in: container, gap: Theme.grid)
        let tint = allowed ? accent.accent : Theme.warning
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return shape
            .fill(tint.opacity(0.14))
            .overlay(shape.strokeBorder(tint, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .overlay {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

/// One placed widget in edit mode.
private struct EditableWidget: View {
    let model: NotchViewModel
    let editor: CustomizeModel
    let item: WidgetItem
    let container: CGSize
    let drag: EditDrag

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGSize = .zero
    @State private var appTargeted = false

    var body: some View {
        // While another widget is dragged onto this one, this one already
        // shows where the swap would send it.
        let position = swapDestination ?? item.position
        let frame = WidgetGrid.frame(for: item.size, at: position, in: container, gap: Theme.grid)
        let selected = editor.selectedWidget == item.id
        let lifted = drag.moving == item.id
        let accent = model.accent
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)

        WidgetView(model: model, item: item, standIn: true)
            .allowsHitTesting(false)
            .frame(width: frame.width, height: frame.height)
            .overlay {
                shape.strokeBorder(accent.gradient, lineWidth: appTargeted ? 3 : 2)
                    .opacity(selected || appTargeted ? 1 : 0)
            }
            // The hit area: click selects, drag moves.
            .overlay {
                shape.fill(Color.clear)
                    .contentShape(shape)
                    .onTapGesture { Theme.Motion.animate(Theme.Motion.ripple) { editor.select(widget: item.id) } }
                    .gesture(moveGesture)
            }
            // Apps dragged in from Finder land on an App Shortcuts widget.
            // (Before `.offset`, which moves the drawing but not the frame.)
            .dropDestination(for: URL.self) { urls, _ in
                guard item.kind == .appShortcuts else { return false }
                let apps = urls.filter { $0.pathExtension.lowercased() == "app" }
                guard !apps.isEmpty else { return false }
                editor.select(widget: item.id)
                return Theme.Motion.animate(Theme.Motion.flow) { editor.addApps(apps, to: item.id) }
            } isTargeted: { appTargeted = $0 && item.kind == .appShortcuts }
            .overlay(alignment: .topLeading) { removeButton }
            .overlay(alignment: .bottomTrailing) {
                if selected, item.kind.sizes.count > 1, !lifted {
                    ResizeGrip(accent: accent)
                        .gesture(resizeGesture(frame: frame))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .modifier(Sway(amplitude: reduceMotion || lifted || drag.resizing == item.id ? 0 : 0.8 / Double(item.size.columns),
                           seed: item.id.hashValue))
            .scaleEffect(lifted ? 1.03 : 1)
            .shadow(color: .black.opacity(lifted ? 0.5 : 0), radius: lifted ? 16 : 0, y: lifted ? 8 : 0)
            .opacity(drag.resizing == item.id ? 0.6 : (swapDestination != nil ? 0.75 : 1))
            .offset(x: frame.minX + offset.width, y: frame.minY + offset.height)
            .animation(Theme.Motion.flow, value: swapDestination)
            .liquidAnimation(Theme.Motion.ripple, value: selected)
            .liquidAnimation(Theme.Motion.press, value: lifted)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(item.kind.title), \(item.size.title)")
            .accessibilityValue("Column \(item.position.column + 1), row \(item.position.row + 1)")
            .accessibilityHint("Use the actions to move, resize, change page or remove this widget.")
            .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            .accessibilityAction(named: Text(WidgetNudge.left.title)) { nudge(.left) }
            .accessibilityAction(named: Text(WidgetNudge.right.title)) { nudge(.right) }
            .accessibilityAction(named: Text(WidgetNudge.up.title)) { nudge(.up) }
            .accessibilityAction(named: Text(WidgetNudge.down.title)) { nudge(.down) }
            .accessibilityAction(named: "Next Size") { cycleSize() }
            .accessibilityAction(named: "Move to Next Page") { changePage(by: 1) }
            .accessibilityAction(named: "Move to Previous Page") { changePage(by: -1) }
            .accessibilityAction(named: "Remove") { editor.remove(widget: item.id) }
    }

    // MARK: Accessibility actions

    private func nudge(_ direction: WidgetNudge) {
        editor.nudge(widget: item.id, direction)
        announce(editor.message ?? "\(item.kind.title) \(direction.pastTense).")
    }

    private func cycleSize() {
        editor.cycleSize(widget: item.id)
        if let message = editor.message {
            announce(message)
        } else if let updated = editor.store.layout.widget(item.id) {
            announce("\(updated.kind.title) is now \(updated.size.title).")
        }
    }

    private func changePage(by offset: Int) {
        editor.moveToAdjacentPage(widget: item.id, by: offset)
        if let message = editor.message {
            announce(message)
        } else {
            announce("\(item.kind.title) moved to \(editor.page?.name ?? "the next page").")
        }
    }

    /// VoiceOver speaks the result of an action; the grid itself has no
    /// focusable status line.
    private func announce(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private var swapDestination: GridPosition? {
        guard case .swap(let other, let to)? = drag.target?.placement, other == item.id else { return nil }
        return to
    }

    private var removeButton: some View {
        Button {
            Theme.Motion.animate(Theme.Motion.settle) { editor.remove(widget: item.id) }
        } label: {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Theme.text, Theme.low)
                .background(Circle().fill(Theme.base).padding(2))
        }
        .buttonStyle(PressableStyle())
        .padding(4)
        .help("Remove \(item.kind.title)")
        .accessibilityLabel("Remove \(item.kind.title)")
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(EditDrag.space))
            .onChanged { value in
                if drag.moving != item.id {
                    drag.moving = item.id
                    editor.select(widget: item.id)
                }
                offset = value.translation
                drag.target = EditPlan.move(item, by: value.translation, in: container,
                                            among: editor.page?.widgets ?? [], gap: Theme.grid)
            }
            .onEnded { _ in
                let target = drag.target
                Theme.Motion.animate(Theme.Motion.flow) {
                    if let target, target.isAllowed, target.origin != item.position {
                        editor.move(widget: item.id, to: target.origin)
                    } else if let target, !target.isAllowed {
                        editor.say(LayoutError.doesNotFit.message)
                    }
                    offset = .zero
                    drag.moving = nil
                    drag.target = nil
                }
            }
    }

    private func resizeGesture(frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(EditDrag.space))
            .onChanged { value in
                drag.resizing = item.id
                let t = value.translation
                drag.rubberBand = CGRect(x: frame.minX, y: frame.minY,
                                         width: max(frame.width + t.width, 24), height: max(frame.height + t.height, 24))
                drag.target = EditPlan.resize(item, by: t, in: container,
                                              among: editor.page?.widgets ?? [], gap: Theme.grid)
            }
            .onEnded { _ in
                let target = drag.target
                Theme.Motion.animate(Theme.Motion.flow) {
                    if let target {
                        if !target.isAllowed {
                            editor.say(LayoutError.noRoomForSize.message)
                        } else if target.size != item.size || target.origin != item.position {
                            editor.resize(widget: item.id, to: target.size, at: target.origin)
                        }
                    }
                    drag.resizing = nil
                    drag.rubberBand = nil
                    drag.target = nil
                }
            }
    }
}

/// The resize grip on a selected widget's bottom-trailing corner.
private struct ResizeGrip: View {
    let accent: Accent
    @State private var hovering = false

    var body: some View {
        ZStack {
            Circle()
                .fill(accent.accent)
                .overlay(Circle().strokeBorder(Theme.base, lineWidth: 2))
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 8, weight: .heavy))
                .foregroundStyle(Theme.base)
        }
        .frame(width: 18, height: 18)
        .scaleEffect(hovering ? 1.15 : 1)
        .padding(3)
        .contentShape(Circle().inset(by: -6))
        .onHover { hovering = $0 }
        .liquidAnimation(Theme.Motion.hover, value: hovering)
        .help("Drag to resize")
        .accessibilityLabel("Resize")
    }
}

/// A slow, slight sway that says "you can move me". Each widget has its
/// own tempo, so the page shimmers rather than marches.
private struct Sway: ViewModifier {
    let amplitude: Double
    let seed: Int

    /// Always the same structure: switching it off by swapping views would
    /// tear down a drag in progress on the widget (the resize grip's).
    func body(content: Content) -> some View {
        let duration = 0.15 + Double(abs(seed) % 5) * 0.012
        content.phaseAnimator([false, true]) { view, phase in
            view.rotationEffect(.degrees(phase ? amplitude : -amplitude))
        } animation: { _ in
            .easeInOut(duration: duration)
        }
    }
}
