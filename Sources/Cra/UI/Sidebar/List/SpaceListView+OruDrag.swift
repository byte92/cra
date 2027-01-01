import AppKit

extension SpaceListView {
    /// AppKit also reports an empty operation when Escape cancels the drag while
    /// the pointer is outside the app. Only a release there should tear off a tab.
    static var oruDragCancelled: Bool {
        if NSEvent.pressedMouseButtons & 1 != 0 { return true }
        guard let event = NSApp.currentEvent, event.type == .keyDown || event.type == .keyUp else { return false }
        return event.keyCode == 53
    }

    /// Off cards a Tidy Tabs group and its tabs share one visual indent.
    /// Give them their tree depth for SidebarDragGap's subtree walks, then
    /// project only the landing slot back to the list's original indent.
    struct OruGapRows {
        let list: [SidebarDragGap.Row]
        private let flatGroups: Set<UUID>

        init(_ rows: [Row], cards: Bool) {
            let flat: Set<UUID> = cards ? [] : Set(rows.compactMap { $0.kind == .groupHeader ? $0.itemID : nil })
            flatGroups = flat
            list = rows.map { row in
                let inGroup = row.parent.map(flat.contains) == true
                let isItem = row.itemID != nil || row.kind == .liveStatus
                return SidebarDragGap.Row(item: row.itemID, depth: isItem ? row.depth + (inGroup ? 1 : 0) : nil,
                                          box: row.kind == .placeholder)
            }
        }

        func drawn(_ place: SidebarDragGap.Place?, parent: UUID?) -> SidebarDragGap.Place? {
            guard var place, let parent, flatGroups.contains(parent) else { return place }
            place.depth = max(0, place.depth - 1)
            return place
        }
    }
}
