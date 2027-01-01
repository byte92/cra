import AppKit
import CraCore

/// The tabs in one sidebar drag. The owner is the destination window, which need not
/// own the selection. Neither hovering nor a cancelled profile prompt changes the store.
@MainActor
struct OruPageDrop {
    let panes: [UUID]
    let tabs: [UUID]
    let focus: UUID
    let target: SplitDropProposal.Target
    let stacking: Bool
    let batch: OruSplitDrop.Batch?

    init?(dragged: UUID, picks: [UUID], panes: [UUID], proposed: SplitDropProposal.Target,
          replace: Bool, owner: MainWindowController) {
        let store = owner.store
        let tabs = OruSplitDrop.additions(picks, to: panes)
        guard let anchor = panes.first, let first = tabs.first, picks.contains(dragged),
              let shell = owner.shell,
              tabs.allSatisfy({ store.item($0)?.isTab == true && store.isIncognito(item: $0) == store.isIncognito(item: anchor) }),
              let target = OruSplitDrop.target(proposed, panes: panes, adding: tabs.count, limit: store.splitPaneLimit,
                                               orientation: shell.splitOrientation, lines: shell.shownStackLines, replace: replace) else { return nil }
        self.panes = panes
        self.tabs = tabs
        self.focus = tabs.contains(dragged) ? dragged : first
        self.target = target
        stacking = PageSplitDrop.stacking(store: store, shell: shell)
        if tabs.count > 1 {
            guard let plan = OruSplitDrop.Batch(panes: panes, adding: tabs, target: target,
                                                before: store.splitContaining(anchor)?.split ?? .init(),
                                                stacking: stacking, limit: store.splitPaneLimit) else { return nil }
            batch = plan
        } else {
            batch = nil
        }
    }

    func perform(in owner: MainWindowController, source: SidebarUIState?) -> Bool {
        let store = owner.store, space = owner.focusedSpaceID
        if store.profileMove(tabs, toSpace: space) != nil {
            ProfileMoveDialog.ask(tabs, toSpace: space, in: store, over: owner.window) { [weak owner, weak source] in
                guard let owner, owner.focusedSpaceID == space else { return }
                _ = commit(in: owner, source: source)
            }
            return true
        }
        return commit(in: owner, source: source) != nil
    }

    /// Validate again after a possible confirmation sheet. Check every tab and the final
    /// size before moving even the first one. One drag creates one undo entry.
    func commit(in owner: MainWindowController, source: SidebarUIState?) -> UUID? {
        let store = owner.store, window = owner.windowID
        guard let anchor = panes.first, owner.shell.dropLayout.ids == panes, store.paneTabIDs(for: anchor) == panes,
              tabs.allSatisfy({ store.item($0)?.isTab == true && store.isIncognito(item: $0) == store.isIncognito(item: anchor) }),
              OruSplitDrop.target(target, panes: panes, adding: tabs.count, limit: store.splitPaneLimit,
                                  orientation: owner.shell.splitOrientation, lines: nil, replace: true) == target else { return nil }
        let result: UUID? = store.withSplitDragUndo(panes + tabs, window: window) {
            guard let batch else {
                return PageSplitDrop.drop(.tab(focus), at: target, panes: panes, splitOrientation: owner.shell.splitOrientation,
                                          store: store, window: window)
            }
            let before = store.splitContaining(anchor)
            guard PageSplitDrop.stacking(store: store, shell: owner.shell) == stacking,
                  tabs.allSatisfy({ store.splitContaining($0) == nil }) else { return nil }
            let split: SidebarItem
            if let before {
                for (offset, tab) in tabs.enumerated() {
                    store.addToSplit(before.id, tabID: tab, at: batch.insertAt + offset)
                }
                guard let updated = store.item(before.id) else { return nil }
                split = updated
            } else {
                guard let created = store.createSplit(with: batch.order, at: anchor, directed: true) else { return nil }
                split = created
            }
            // Pinned originals stay in the sidebar. Use their actual copy IDs in every layout field.
            let oldIDs = panes.compactMap { store.paneID(for: $0, in: split) }
            let newIDs = tabs.compactMap { store.paneID(for: $0, in: split) }
            guard let selected = store.paneID(for: focus, in: split),
                  let actual = OruSplitDrop.Batch(panes: oldIDs, adding: newIDs, target: target, before: before?.split ?? .init(),
                                                  stacking: stacking, limit: store.splitPaneLimit),
                  store.rearrangeSplit(split.id, children: actual.order, layout: actual.layout) else { return nil }
            store.selectTab(selected, window: window)
            return selected
        }
        if result != nil {
            source?.clearPicks()
            owner.refresh()
        }
        return result
    }
}

/// Show all the future slots for a multi-tab drag, without creating, loading or moving
/// any real page. The overlay never accepts the mouse or replaces Chromium's drop target.
@MainActor
final class OruDropPreview {
    private var cells: [UUID: SplitDropRegionView] = [:]

    func clear() {
        for cell in cells.values { cell.removeFromSuperview() }
        cells.removeAll()
    }

    func show(_ drop: OruPageDrop, in owner: MainWindowController) {
        guard let plan = drop.batch, let shell = owner.shell else { return }
        let area = shell.paneMoveArea
        let positions = plan.frames(size: area.size, gap: shell.splitGap, scale: owner.window?.backingScaleFactor ?? 2,
                                    stacking: drop.stacking, grid: shell.splitGrid)
        if Set(cells.keys) != Set(plan.order) { clear() }
        for (index, id) in plan.order.enumerated() {
            guard let frame = positions[id] else { continue }
            let rect = frame.offsetBy(dx: area.minX, dy: area.minY)
            let label = "\(index + 1)   " + (owner.store.item(id)?.displayTitle ?? "")
            if let cell = cells[id] {
                cell.label = label
                if cell.frame != rect { cell.frame = rect }
                continue
            }
            let added = drop.tabs.contains(id)
            let cell = SplitDropRegionView(frame: rect)
            cell.isDark = shell.isDarkTheme
            cell.cover(rect, corner: shell.paneCornerRadius)
            cell.label = label
            let tint = added ? NSColor.controlAccentColor : NSColor.windowBackgroundColor
            cell.layer?.backgroundColor = tint.withAlphaComponent(added ? 0.22 : 0.5).cgColor
            cell.layer?.borderColor = tint.withAlphaComponent(added ? 0.85 : 0.35).cgColor
            cell.layer?.borderWidth = added ? 2 : 1
            shell.contentContainer.addSubview(cell)
            cells[id] = cell
        }
    }
}
