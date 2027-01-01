import AppKit
import CraCore

extension MainWindowController {
    /// The sidebar can be on either side or floating in its own window. Use what is actually
    /// on screen. A trip across the window border or over another browser window is not a tear-off.
    func oruPaneExit(_ id: UUID, at screen: NSPoint) -> OruPaneMove.Exit? {
        guard let window, let shell else { return nil }
        let sidebar = shell.sidebarHost
        // A non-clipping AppKit view's visibleRect can extend over the entire browser.
        // Never treat a point outside the sidebar's own bounds as a request to separate.
        if let host = sidebar.window, host.isVisible, host.frame.contains(screen), !sidebar.isHiddenOrHasHiddenAncestor,
           sidebar.bounds.intersection(sidebar.visibleRect).contains(sidebar.convert(host.convertPoint(fromScreen: screen), from: nil)) {
            return .sidebar
        }
        let margin = SplitPaneMove.outset
        guard !window.frame.insetBy(dx: -margin, dy: -margin).contains(screen),
              NSScreen.screens.contains(where: { $0.visibleFrame.contains(screen) }),
              TabTearOff.tearsOff(isTab: store.item(id)?.isTab == true, incognito: store.isIncognito(item: id),
                                  dropAccepted: false, overAppWindow: SpaceListView.isOverAppWindow(screen)) else { return nil }
        return .window(copy: TabTearOff.copiesTab(pinned: store.isPinned(id)))
    }

    /// Commit only after the transient preview is gone. Detaching a page can immediately destroy
    /// the split and the toolbar that was dispatching the last mouse event.
    func landOruPane(_ move: OruPaneMove, in splitID: UUID, at screen: NSPoint) -> Bool {
        guard let split = store.item(splitID), split.children == move.children, let data = split.split,
              let selectedTabID, move.children.contains(selectedTabID),
              oruPaneExit(move.pane, at: screen) == move.exit else { return false }
        guard let exit = move.exit else {
            guard let result = move.result(from: data) else { return false }
            return store.withSplitDragUndo(move.children, window: windowID) {
                store.rearrangeSplit(splitID, children: result.children, layout: result.data)
            }
        }

        // Leave the remaining pages visible rather than switching to the page that was put away.
        guard let index = move.children.firstIndex(of: move.pane), move.children.count > 1 else { return false }
        let adjacent = move.children[index + 1 < move.children.count ? index + 1 : index - 1]
        switch exit {
        case .sidebar:
            store.withSplitDragUndo(move.children, window: windowID) {
                store.separateFromSplit(move.pane)
                if selectedTabID == move.pane { store.selectTab(adjacent, window: windowID) }
            }
        case .window(let copy):
            if !copy, selectedTabID == move.pane { store.selectTab(adjacent, window: windowID) }
            app.tearOffTab(move.pane, at: screen, from: self)
        }
        return true
    }
}
