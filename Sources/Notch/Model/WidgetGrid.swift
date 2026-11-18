import CoreGraphics
import Foundation

/// Pure math for the 4 x 2 widget grid: which cells a widget covers, whether
/// it fits, where the next free slot is, and where it is drawn.
enum WidgetGrid {
    static let columns = 4
    static let rows = 2

    static func cells(of item: WidgetItem) -> Set<GridPosition> {
        cells(size: item.size, at: item.position)
    }

    /// Uses wrapping addition so a corrupt position can never trap.
    static func cells(size: WidgetSize, at position: GridPosition) -> Set<GridPosition> {
        var result = Set<GridPosition>()
        for c in 0..<size.columns {
            for r in 0..<size.rows {
                result.insert(GridPosition(column: position.column &+ c, row: position.row &+ r))
            }
        }
        return result
    }

    /// True when `size` at `at` lies inside the grid and overlaps no widget in
    /// `among` (other than `ignoring`, used when moving or resizing).
    static func fits(_ size: WidgetSize, at: GridPosition, among: [WidgetItem], ignoring: WidgetItem.ID? = nil) -> Bool {
        guard at.column >= 0, at.row >= 0,
              at.column <= columns - size.columns,
              at.row <= rows - size.rows else { return false }
        let wanted = cells(size: size, at: at)
        for other in among where other.id != ignoring {
            if !wanted.isDisjoint(with: cells(of: other)) { return false }
        }
        return true
    }

    /// First position (row-major scan) where `size` fits, or nil.
    static func firstFree(_ size: WidgetSize, among: [WidgetItem]) -> GridPosition? {
        for row in 0..<rows {
            for column in 0..<columns {
                let p = GridPosition(column: column, row: row)
                if fits(size, at: p, among: among) { return p }
            }
        }
        return nil
    }

    /// Frame of a widget inside `container`, derived from the container so the
    /// grid adapts to the real page area.
    static func frame(for size: WidgetSize, at: GridPosition, in container: CGSize, gap: CGFloat = 8) -> CGRect {
        let cellW = (container.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let cellH = (container.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
        return CGRect(
            x: CGFloat(at.column) * (cellW + gap),
            y: CGFloat(at.row) * (cellH + gap),
            width: CGFloat(size.columns) * cellW + CGFloat(size.columns - 1) * gap,
            height: CGFloat(size.rows) * cellH + CGFloat(size.rows - 1) * gap
        )
    }

    /// The cell under `point` in `container` (same math as `frame`), clamped
    /// to the grid so a drop on the edge or a gap still lands somewhere.
    static func cell(at point: CGPoint, in container: CGSize, gap: CGFloat = 8) -> GridPosition {
        let pitchX = (container.width + gap) / CGFloat(columns)
        let pitchY = (container.height + gap) / CGFloat(rows)
        func index(_ v: CGFloat, _ pitch: CGFloat, _ count: Int) -> Int {
            guard pitch > 0, v.isFinite else { return 0 }
            return min(max(Int((v / pitch).rounded(.down)), 0), count - 1)
        }
        return GridPosition(column: index(point.x, pitchX, columns), row: index(point.y, pitchY, rows))
    }

    /// `cell` moved just enough that `size` placed there stays on the grid
    /// (a 2-row widget dropped on the bottom row starts on the top row).
    static func clampedOrigin(_ cell: GridPosition, for size: WidgetSize) -> GridPosition {
        GridPosition(
            column: min(max(cell.column, 0), columns - size.columns),
            row: min(max(cell.row, 0), rows - size.rows)
        )
    }

    /// Where `item` should sit to take `size`: its own origin when `size`
    /// fits there, else the nearest origin with room, or nil when the page
    /// has no room for it. `item`'s own cells count as free. Origins whose
    /// footprint still covers the widget's origin cell come first (a widget
    /// in the last column grows to the left, one on the bottom row grows
    /// upward), then the fewest cells away, then row-major.
    static func origin(resizing item: WidgetItem, to size: WidgetSize, among items: [WidgetItem]) -> GridPosition? {
        if fits(size, at: item.position, among: items, ignoring: item.id) { return item.position }
        guard size.columns <= columns, size.rows <= rows else { return nil }
        let from = clampedOrigin(item.position, for: .small)
        var best: (key: [Int], position: GridPosition)?
        for row in 0...(rows - size.rows) {
            for column in 0...(columns - size.columns) {
                let p = GridPosition(column: column, row: row)
                guard fits(size, at: p, among: items, ignoring: item.id) else { continue }
                let covers = cells(size: size, at: p).contains(from)
                let key = [covers ? 0 : 1, abs(column - from.column) + abs(row - from.row), row, column]
                if best.map({ key.lexicographicallyPrecedes($0.key) }) ?? true { best = (key, p) }
            }
        }
        return best?.position
    }

    // MARK: Editing

    /// What dropping `item` with its origin at `position` would do.
    enum Placement: Equatable, Sendable {
        /// The spot is free.
        case move
        /// The spot is held by exactly one widget that fits where `item` was:
        /// it goes to `to`.
        case swap(WidgetItem.ID, to: GridPosition)
        /// Off the grid, over several widgets, or a swap that doesn't fit.
        case blocked
    }

    /// Free → move. Over exactly one widget → swap when that widget fits at
    /// `item`'s old origin (or, if not, at that origin clamped for its own
    /// size) without overlapping `item` in its new place or anyone else.
    /// Anything else is blocked.
    static func placement(moving item: WidgetItem, to position: GridPosition, among items: [WidgetItem]) -> Placement {
        guard position.column >= 0, position.row >= 0,
              position.column <= columns - item.size.columns,
              position.row <= rows - item.size.rows else { return .blocked }
        let wanted = cells(size: item.size, at: position)
        let hit = items.filter { $0.id != item.id && !wanted.isDisjoint(with: cells(of: $0)) }
        if hit.isEmpty { return .move }
        guard hit.count == 1, let other = hit.first else { return .blocked }
        var moved = items.filter { $0.id != other.id }
        if let i = moved.firstIndex(where: { $0.id == item.id }) { moved[i].position = position }
        for candidate in [item.position, clampedOrigin(item.position, for: other.size)] {
            if fits(other.size, at: candidate, among: moved) { return .swap(other.id, to: candidate) }
        }
        return .blocked
    }

    /// The grid origin nearest to a dragged widget's top-leading corner
    /// `point` (container coordinates), clamped so `size` stays on the grid.
    static func origin(near point: CGPoint, for size: WidgetSize, in container: CGSize, gap: CGFloat = 8) -> GridPosition {
        let pitchX = (container.width + gap) / CGFloat(columns)
        let pitchY = (container.height + gap) / CGFloat(rows)
        func index(_ v: CGFloat, _ pitch: CGFloat) -> Int {
            guard pitch > 0, v.isFinite else { return 0 }
            return Int((v / pitch).rounded())
        }
        return clampedOrigin(GridPosition(column: index(point.x, pitchX), row: index(point.y, pitchY)), for: size)
    }

    /// The size of `kind` closest to a frame `width` x `height` (container
    /// units) dragged out with the resize grip: by distance in cells, ties
    /// to the smaller size.
    static func nearestSize(of kind: WidgetKind, width: CGFloat, height: CGFloat, in container: CGSize, gap: CGFloat = 8) -> WidgetSize {
        let pitchX = (container.width + gap) / CGFloat(columns)
        let pitchY = (container.height + gap) / CGFloat(rows)
        let c = pitchX > 0 ? (width + gap) / pitchX : 1
        let r = pitchY > 0 ? (height + gap) / pitchY : 1
        func distance(_ s: WidgetSize) -> CGFloat {
            let dc = CGFloat(s.columns) - c, dr = CGFloat(s.rows) - r
            return dc * dc + dr * dr
        }
        return kind.sizes.min { a, b in
            let da = distance(a), db = distance(b)
            return da == db ? a.area < b.area : da < db
        } ?? .small
    }

    /// Which of a widget's own cells lies under `point`, given in the
    /// widget's local coordinates (its frame laid out in `container`).
    /// (0, 0) is its top-leading cell.
    static func cellOffset(at point: CGPoint, of size: WidgetSize, in container: CGSize, gap: CGFloat = 8) -> GridPosition {
        // A widget at the origin has its frame at the container's origin, so
        // its local point is also a container point.
        let cell = cell(at: point, in: container, gap: gap)
        return GridPosition(column: min(cell.column, size.columns - 1), row: min(cell.row, size.rows - 1))
    }
}
