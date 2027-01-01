import AppKit

/// Compact buttons and the Split View Options menu share the same commands. Narrow
/// panes keep the menu, including when the normal single-page toolbar is turned off.
struct OruPaneTools: Equatable {
    static var renameTitle: String { OruText.pick("重命名组合…", "Rename Split…") }
    typealias Action = OruPanePresentation.Action
    let solo: Bool
    let collapsed: [UUID]
    let multiple: Bool

    init(_ view: OruPanePresentation?) {
        solo = view?.solo != nil
        collapsed = view?.collapsed ?? []
        multiple = (view?.visible.count ?? 2) > 1
    }

    var buttons: [Action] {
        if solo { return [.toggleFocus] }
        if !multiple { return [.restoreAll] }
        return collapsed.isEmpty ? [.collapse, .toggleFocus] : [.toggleFocus, .restoreAll]
    }

    func label(_ action: Action) -> (title: String, symbol: String) {
        switch action {
        case .collapse:
            return (OruText.pick("收起此窗格", "Collapse This Pane"), "minus")
        case .toggleFocus where solo:
            return (OruText.pick("还原分屏", "Restore Split View"), "arrow.down.right.and.arrow.up.left")
        case .toggleFocus:
            return (OruText.pick("聚焦此窗格", "Focus This Pane"), "arrow.up.left.and.arrow.down.right")
        case .restoreAll:
            return (OruText.pick("恢复全部窗格", "Restore All Panes"), "square.on.square")
        case .restore:
            return (OruText.pick("恢复窗格", "Restore Pane"), "rectangle.on.rectangle")
        }
    }

    @MainActor
    func append(to menu: NSMenu, pane: UUID, previous: UUID?, store: SidebarStore, actions: SidebarActions) {
        guard let split = store.splitContaining(pane) else { return }
        func row(_ title: String, _ symbol: String, run: @escaping () -> Void) {
            let item = ToolbarMenuAction.item(title, run)
            item.setVisibleImage(NSImage(systemSymbolName: symbol, accessibilityDescription: nil))
            menu.addItem(item)
        }
        func command(_ action: Action) {
            let (title, symbol) = label(action)
            row(title, symbol) { actions.oruPresentPane(pane, action, previous) }
        }
        if solo || multiple { command(.toggleFocus) }
        if multiple { command(.collapse) }
        if let first = collapsed.first {
            let (title, symbol) = label(.restore(first))
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.setVisibleImage(NSImage(systemSymbolName: symbol, accessibilityDescription: nil))
            let sub = NSMenu(title: title)
            for id in collapsed {
                let name = store.item(id)?.displayTitle ?? ""
                sub.addItem(ToolbarMenuAction.item(name.isEmpty ? L10n.tr("Untitled") : name) {
                    actions.oruPresentPane(pane, .restore(id), previous)
                })
            }
            item.submenu = sub
            menu.addItem(item)
            command(.restoreAll)
        }
        if split.children.count < store.splitPaneLimit {
            row(OruText.pick("添加窗格…", "Add Pane…"), "plus") {
                actions.performAction("addSplitView:\(pane.uuidString)")
            }
        }
        if multiple {
            row(OruText.pick("用 Max 询问整个分屏…", "Ask Max About Split View…"), "sparkles") { actions.oruAskSplit(pane) }
        }
        // Reuse the dialog for rows that cannot be edited inline, including a hidden sidebar.
        row(Self.renameTitle, "pencil") { actions.performAction("renameFavorite:\(split.id.uuidString)") }
        menu.addItem(.separator())
    }
}
