import CoreGraphics
import Foundation

/// Where an edit-mode drag would land, for the ghost on the grid and the
/// commit when the pointer lets go. Pure, so the gestures are testable.
struct DropTarget: Equatable, Sendable {
    var size: WidgetSize
    var origin: GridPosition
    var placement: WidgetGrid.Placement

    var isAllowed: Bool { placement != .blocked }
}

enum EditPlan {
    /// How far outside the grid a carried miniature still counts as over it.
    static let gridSlop: CGFloat = 14
    /// A placed widget dragged by `translation` (grid units are points of
    /// the page area `container`): its frame's top-leading corner snaps to
    /// the nearest origin, and the spot is free, a swap, or blocked.
    static func move(_ item: WidgetItem, by translation: CGSize, in container: CGSize,
                     among items: [WidgetItem], gap: CGFloat = 8) -> DropTarget {
        let frame = WidgetGrid.frame(for: item.size, at: item.position, in: container, gap: gap)
        let corner = CGPoint(x: frame.minX + translation.width, y: frame.minY + translation.height)
        let origin = WidgetGrid.origin(near: corner, for: item.size, in: container, gap: gap)
        return DropTarget(size: item.size, origin: origin,
                          placement: WidgetGrid.placement(moving: item, to: origin, among: items))
    }

    /// The resize grip dragged by `translation`: the size of the widget's
    /// kind nearest to the stretched frame, its origin kept (or pulled back
    /// so it stays on the grid), allowed when it fits there.
    static func resize(_ item: WidgetItem, by translation: CGSize, in container: CGSize,
                       among items: [WidgetItem], gap: CGFloat = 8) -> DropTarget {
        let frame = WidgetGrid.frame(for: item.size, at: item.position, in: container, gap: gap)
        let size = WidgetGrid.nearestSize(
            of: item.kind,
            width: max(frame.width + translation.width, 1),
            height: max(frame.height + translation.height, 1),
            in: container, gap: gap
        )
        let origin = WidgetGrid.clampedOrigin(item.position, for: size)
        let fits = WidgetGrid.fits(size, at: origin, among: items, ignoring: item.id)
        return DropTarget(size: size, origin: origin, placement: fits ? .move : .blocked)
    }

    /// A gallery miniature of `kind` at `size` carried with its full-size
    /// frame's top-leading corner at `corner` (grid coordinates) while the
    /// pointer is at `pointer`. Nil while the pointer is away from the grid;
    /// otherwise the nearest origin, allowed when the spot is free and the
    /// layout may take another `kind`.
    static func place(_ kind: WidgetKind, size: WidgetSize, corner: CGPoint, pointer: CGPoint,
                      in container: CGSize, among items: [WidgetItem], canAdd: Bool, gap: CGFloat = 8) -> DropTarget? {
        let grid = CGRect(origin: .zero, size: container).insetBy(dx: -gridSlop, dy: -gridSlop)
        guard grid.contains(pointer) else { return nil }
        let origin = WidgetGrid.origin(near: corner, for: size, in: container, gap: gap)
        let free = WidgetGrid.fits(size, at: origin, among: items)
        return DropTarget(size: size, origin: origin, placement: free && canAdd ? .move : .blocked)
    }
}

/// One grid step, for the accessibility actions that move a placed widget
/// without dragging.
enum WidgetNudge: String, CaseIterable, Sendable {
    case left, right, up, down

    /// The VoiceOver action's name.
    var title: String {
        switch self {
        case .left: "Move Left"
        case .right: "Move Right"
        case .up: "Move Up"
        case .down: "Move Down"
        }
    }

    /// "moved left", for the announcement after the action.
    var pastTense: String {
        switch self {
        case .left: "moved left"
        case .right: "moved right"
        case .up: "moved up"
        case .down: "moved down"
        }
    }

    /// Where a widget of `size` lands after one step, or nil when it is
    /// already against that edge.
    func moved(_ position: GridPosition, size: WidgetSize) -> GridPosition? {
        let (dc, dr): (Int, Int)
        switch self {
        case .left: (dc, dr) = (-1, 0)
        case .right: (dc, dr) = (1, 0)
        case .up: (dc, dr) = (0, -1)
        case .down: (dc, dr) = (0, 1)
        }
        let target = GridPosition(
            column: min(max(position.column + dc, 0), WidgetGrid.columns - size.columns),
            row: min(max(position.row + dr, 0), WidgetGrid.rows - size.rows)
        )
        return target == position ? nil : target
    }

    var edgeMessage: String {
        switch self {
        case .left: "It's already at the left edge."
        case .right: "It's already at the right edge."
        case .up: "It's already at the top."
        case .down: "It's already at the bottom."
        }
    }
}
