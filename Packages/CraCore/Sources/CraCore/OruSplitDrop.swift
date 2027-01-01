import Foundation

/// A page drop adds the sidebar selection as a unit. This policy sits above the upstream
/// hit test so that link drops, address fields and keyboard splits keep their own rules.
public enum OruSplitDrop {
    public typealias Target = SplitDropProposal.Target

    /// ⌘-click includes the open tab. Never count it twice or remove it from its current place.
    public static func additions(_ picks: [UUID], to panes: [UUID]) -> [UUID] {
        var seen = Set(panes)
        return picks.filter { seen.insert($0).inserted }
    }

    /// Only an explicit Shift-drop of one tab can replace a page. By default the middle
    /// of a pane adds a neighbour after it (after its entire column when stacked).
    public static func target(_ proposed: Target, panes: [UUID], adding count: Int, limit: Int,
                              orientation: SplitOrientation, lines: [[UUID]]?, replace: Bool) -> Target? {
        guard !panes.isEmpty, count > 0 else { return nil }
        if case .replace(let index) = proposed {
            guard panes.indices.contains(index), panes.count > 1 else { return nil }
            if count == 1 && replace { return proposed }
            guard SplitDropPicks.fit(count, into: panes.count, limit: limit) else { return nil }
            let line = lines?.first { $0.contains(panes[index]) }
            let end = line?.last.flatMap { panes.firstIndex(of: $0) } ?? index
            return .insert(.init(index: end + 1, orientation: orientation))
        }
        guard SplitDropPicks.fit(count, into: panes.count, limit: limit) else { return nil }
        return proposed
    }

    /// One plan for the preview and commit. A pinned tab becomes a new pane ID at commit
    /// time, so the same calculation is repeated with the IDs actually allocated by the store.
    public struct Batch {
        public let order: [UUID]
        public let insertAt: Int
        public let layout: SplitData

        public init?(panes: [UUID], adding tabs: [UUID], target: Target, before: SplitData,
                     stacking: Bool, limit: Int) {
            guard !panes.isEmpty, tabs.count > 1, Set(panes + tabs).count == panes.count + tabs.count,
                  SplitDropPicks.fit(tabs.count, into: panes.count, limit: limit) else { return nil }
            var data = before
            var stacks = before.stacks?.pruned(to: panes) ?? .lines(of: panes, widthFactors: before.widthFactors)
            let index: Int
            switch target {
            case .replace: return nil
            case .insert(let insert):
                index = insert.index
                guard (0...panes.count).contains(index) else { return nil }
                data.orientation = insert.orientation
                if stacking {
                    // Give the selection one new column (or row in a vertical split).
                    let line = stacks.line(startingAt: index)
                    stacks = stacks.insertingLine(tabs[0], at: line)
                    stacks.lines[line] = tabs
                    data.stacks = stacks
                } else if before.stacks != nil {
                    // Keep a dormant layout valid if the user toggles stacking back on.
                    for (offset, tab) in tabs.enumerated() {
                        stacks = stacks.insertingLine(tab, at: stacks.line(startingAt: index + offset))
                    }
                    data.stacks = stacks
                }
            case .stack(let slot):
                guard stacking, panes.indices.contains(slot.index) else { return nil }
                let anchor = panes[slot.index]
                guard let line = stacks.line(of: anchor),
                      let pos = stacks.lines[line].firstIndex(of: anchor) else { return nil }
                index = slot.index + (slot.after ? 1 : 0)
                let shares = SplitPaneLayout.normalizedFactors(ids: stacks.lines[line], stored: stacks.paneFactors)
                stacks.paneFactors.merge(shares.mapValues(Double.init)) { _, new in new }
                let part = Double(shares[anchor] ?? 1) / Double(tabs.count + 1)
                for id in [anchor] + tabs { stacks.paneFactors[id] = part }
                stacks.lines[line].insert(contentsOf: tabs, at: pos + (slot.after ? 1 : 0))
                data.stacks = stacks
            }
            var ids = panes
            ids.insert(contentsOf: tabs, at: index)
            if stacking, data.stacks?.order != ids { return nil }
            let n = Double(ids.count)
            let old = SplitPaneLayout.normalizedFactors(ids: panes, stored: before.widthFactors)
            data.widthFactors = old.mapValues { Double($0) * Double(panes.count) / n }
            for tab in tabs { data.widthFactors[tab] = 1 / n }
            order = ids
            insertAt = index
            layout = data
        }

        public func frames(size: CGSize, gap: CGFloat, scale: CGFloat, stacking: Bool, grid: Bool) -> [UUID: CGRect] {
            if stacking, let stacks = layout.stacks, stacks.isStacked {
                var l = SplitStackLayout(ids: order, stacks: stacks, orientation: layout.orientation, containerSize: size)
                l.gap = gap
                l.backingScaleFactor = scale
                return l.compute().frames
            }
            if SplitGridLayout.applies(panes: order.count, enabled: grid) {
                var l = SplitGridLayout(ids: order, orientation: layout.orientation, containerSize: size, factors: layout.grid ?? .init())
                l.gap = gap
                l.backingScaleFactor = scale
                return l.compute().frames
            }
            let panes = order.map { SplitPaneLayout.Pane(id: $0, factor: CGFloat(layout.widthFactors[$0] ?? 0)) }
            var l = SplitPaneLayout(panes: panes, orientation: layout.orientation, containerSize: size)
            l.gap = gap
            l.backingScaleFactor = scale
            return l.compute().frames
        }
    }
}
