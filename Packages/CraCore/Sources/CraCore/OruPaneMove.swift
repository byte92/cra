import CoreGraphics
import Foundation

/// Oru's toolbar gesture. Keep the upstream hit testing for stacks, flips, and the initial
/// drag along the toolbar. Centres always trade places; edges move only the intervening panes.
public struct OruPaneMove {
    public enum Exit: Equatable {
        case sidebar
        case window(copy: Bool)
    }

    private var base: SplitPaneMove
    private let frames: [UUID: CGRect]
    private let axis: SplitOrientation
    private let grid: Bool
    private let stacked: Bool
    private var insertionAxis: SplitOrientation?
    public private(set) var exit: Exit?
    public private(set) var target = SplitPaneMove.Target.home
    public var pane: UUID { base.pane }
    public var children: [UUID] { base.children }

    public init?(pane: UUID, children: [UUID], data: SplitData, frames: [UUID: CGRect], area: CGRect,
                 stacking: Bool, grid: Bool, start: CGPoint) {
        guard let move = SplitPaneMove(pane: pane, children: children, data: data, frames: frames,
                                       area: area, stacking: stacking, grid: grid, start: start) else { return nil }
        base = move
        self.frames = frames
        self.grid = grid
        // A lone surviving stack is displayed as a normal line in the other direction.
        let shown = stacking ? data.stacks?.pruned(to: children) : nil
        let single = shown?.lines.count == 1
        axis = single ? (data.orientation == .horizontal ? .vertical : .horizontal) : data.orientation
        stacked = !single && shown?.isStacked == true
    }

    /// Never read the animated preview frames. The same pointer position should keep the same proposal.
    @discardableResult
    public mutating func move(to point: CGPoint, exit: Exit? = nil) -> Bool {
        let previous = (exit: self.exit, target: target, axis: insertionAxis)
        self.exit = exit
        _ = base.move(to: point)
        target = exit == nil ? base.target : .home
        insertionAxis = nil
        if !stacked, case .place(let other) = target, let frame = frames[other], !frame.isEmpty {
            let x = (point.x - frame.minX) / frame.width, y = (frame.maxY - point.y) / frame.height
            // A grid can be read across rows or down columns, depending on the edge approached.
            let direction = grid ? (abs(x - 0.5) >= abs(y - 0.5) ? SplitOrientation.horizontal : .vertical) : axis
            let position = direction == .horizontal ? x : y
            let edge = SplitPaneMove.Target.line(other, after: position > 0.5)
            let kept = previous.target == edge && previous.axis == direction
            if min(position, 1 - position) < (kept ? SplitPaneMove.alongKept : SplitDropProposal.paneEdgeShare) {
                insertionAxis = direction
                target = edge
            }
        }
        return previous != (self.exit, target, insertionAxis)
    }

    public func result(from data: SplitData) -> (children: [UUID], data: SplitData)? {
        guard exit == nil else { return nil }
        switch target {
        case .place(let other):
            return SplitPaneSwap.swapped(data, children: children, pane, other)
        case .line(let other, let after) where insertionAxis != nil:
            // A move from a to just before c is [b,a,c]. Swap adjacent slots so their proportions
            // and any stored layout that is currently hidden stay with the slots, not the URLs.
            let slots = slotOrder()
            guard let from = slots.firstIndex(of: pane), let to = slots.firstIndex(of: other) else { return nil }
            let destination = to + (after ? 1 : 0) - (from < to ? 1 : 0)
            guard destination != from else { return nil }
            var order = children, layout = data
            let step = destination > from ? 1 : -1
            for i in stride(from: from, to: destination, by: step) {
                guard let next = SplitPaneSwap.swapped(layout, children: order, pane, slots[i + step]) else { return nil }
                (order, layout) = next
            }
            return (order, layout)
        default: return base.result(from: data)
        }
    }

    private func slotOrder() -> [UUID] {
        guard grid, let insertionAxis, insertionAxis != axis else { return children }
        return children.sorted {
            // All children have a starting frame, checked by SplitPaneMove.init.
            let a = frames[$0]!, b = frames[$1]!
            if insertionAxis == .horizontal {
                return a.maxY == b.maxY ? a.minX < b.minX : a.maxY > b.maxY
            }
            return a.minX == b.minX ? a.maxY > b.maxY : a.minX < b.minX
        }
    }

    public func label(from data: SplitData) -> String? {
        switch exit {
        case .sidebar: return L10n.tr("Separate Tab from Split")
        case .window(let copy): return copy ? L10n.tr("Duplicate Tab") + " · " + L10n.tr("New Window") : L10n.tr("New Window")
        case nil: break
        }
        if case .place = target { return SplitPaneSwap.swapTitle }
        if let insertionAxis {
            guard let result = result(from: data), let index = result.children.firstIndex(of: pane) else { return nil }
            // In the middle of a line, or in a grid, the empty slot itself shows the exact place.
            return SplitDropProposal.label(for: .insert(.init(index: grid ? 1 : index, orientation: insertionAxis)),
                                           panes: children.count - 1, orientation: insertionAxis)
        }
        return base.label(from: data)
    }
}
