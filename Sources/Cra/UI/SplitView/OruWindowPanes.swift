import AppKit

extension MainWindowController {
    /// Project just this window's cards. BrowserManager.show keeps hidden pages and their
    /// history alive as it does on a tab switch. The sidebar always sees the complete split.
    func oruPresentedSplit(_ split: SidebarItem?, selected: UUID?) -> SidebarItem? {
        var active: OruPanePresentation?
        defer {
            if sidebarUI.oruPanes != active { sidebarUI.oruPanes = active }
        }
        guard !oruPaneViews.isEmpty else { return split }
        for key in oruPaneViews.keys where store.item(key)?.isSplit != true { oruPaneViews[key] = nil }
        guard var shown = split, let selected, var view = oruPaneViews[shown.id], var data = shown.split else { return split }
        guard view.matches(children: shown.children, data: data) else {
            oruPaneViews[shown.id] = nil
            return split
        }
        view.reveal(selected)
        oruPaneViews[shown.id] = view.isReduced ? view : nil
        guard view.isReduced else { return split }
        active = view
        let layout = view.layout
        data.widthFactors = layout.widths
        data.grid = layout.grid
        data.stacks = layout.stacks
        shown.children = view.visible
        shown.data = .split(data)
        return shown
    }

    func oruPresentPane(_ id: UUID, action: OruPanePresentation.Action, previous: UUID?) {
        guard let split = store.splitContaining(id), let data = split.split, let selected = selectedTabID,
              split.children.contains(selected), shell.paneIDs.contains(id) else { return }
        var view = oruPaneViews[split.id] ?? OruPanePresentation(children: split.children, data: data)
        guard view.matches(children: split.children, data: data),
              let next = view.perform(action, on: id, focused: previous ?? selected) else { return }
        oruPaneViews[split.id] = view.isReduced ? view : nil
        shell.oruChangingPresentation = true
        defer { shell.oruChangingPresentation = false }
        if next != selected { store.selectTab(next, window: windowID) }
        refresh()
    }

    /// A move can target any slot. Bring them all back before PaneMoveDrag takes its frames.
    func oruRevealForPaneMove() {
        guard let id = selectedTabID, let split = store.splitContaining(id),
              oruPaneViews.removeValue(forKey: split.id) != nil else { return }
        refresh()
    }

    func oruResize(_ change: (inout OruPanePresentation.Layout) -> Void) -> Bool {
        guard sidebarUI.oruPanes != nil else { return false }
        if let id = selectedTabID, let split = store.splitContaining(id) {
            oruPaneViews[split.id]?.resize(change)
        }
        return true
    }
}
