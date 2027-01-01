import Foundation

/// One completed drag. Keep only the lists it changed, never a copy of page data or browsing history.
/// Layout changes and new tabs invalidate the step, but navigation and focusing a pane do not.
@MainActor
public struct OruDragUndo {
    public let window: UUID
    public let space: UUID
    public let selection: UUID?
    public private(set) var selectionAfter: UUID?
    public let at: Date
    private var before: [UUID: SidebarItem]
    private var after: [UUID: SidebarItem] = [:]
    private let tabs: Set<UUID>

    public init?(rows: [UUID], in items: ItemTable, window: UUID, space: UUID, selection: UUID?, at: Date) {
        guard !rows.isEmpty, rows.allSatisfy({ items[$0]?.isTab == true || items[$0]?.isSplit == true }) else { return nil }
        let lists = Self.lists(around: rows, in: items)
        guard !lists.isEmpty, !lists.values.contains(where: \.isLiveFolder) else { return nil }
        self.window = window
        self.space = space
        self.selection = selection
        self.at = at
        before = lists
        // If the source split collapses, its other pane gives us the new row in the sidebar.
        tabs = Set(rows.filter { items[$0]?.isTab == true } + lists.values.filter(\.isSplit).flatMap(\.children))
    }

    private static func lists(around rows: [UUID], in items: ItemTable) -> [UUID: SidebarItem] {
        let path = TabGroupEdits.beforeGroup(of: rows, item: { items[$0] }, isOpen: { _ in false })
        return Dictionary(uniqueKeysWithValues: path.items.filter { !$0.isTab }.map { ($0.id, $0) })
    }

    /// Focus and last active time change on selection, independently of the drag.
    private static func layout(_ row: SidebarItem?) -> SidebarItem? {
        guard var row, var split = row.split else { return row }
        split.focusTabID = nil
        split.timeLastActiveAt = nil
        row.data = .split(split)
        return row
    }

    public mutating func finish(in items: ItemTable, selected: UUID?) -> Bool {
        selectionAfter = selected
        guard tabs.allSatisfy({ items[$0]?.isTab == true }) else { return false }
        after = Self.lists(around: Array(tabs) + before.keys.filter { items[$0] != nil }, in: items)
        for id in Array(before.keys) where Self.layout(before[id]) == Self.layout(after[id]) {
            before[id] = nil
            after[id] = nil
        }
        // Only a new split may disappear on undo. Refuse a drag which created a copy of a pinned
        // page, moved outside the known lists, or removed a page. Every existing leaf must survive.
        guard !before.isEmpty, !after.isEmpty,
              after.values.allSatisfy({ before[$0.id] != nil || $0.isSplit }),
              before.values.allSatisfy({ after[$0.id] != nil || $0.isSplit || $0.isLinkGroup || $0.isTabGroup })
        else { return false }
        let was = Set(before.values.flatMap(\.children)).subtracting(before.keys)
        let now = Set(after.values.flatMap(\.children)).subtracting(after.keys)
        return was == now
    }

    public func restore(in items: ItemTable, inSpace: (UUID) -> Bool) -> Bool {
        // Validate the entire affected tree before writing any of it, including splits that dissolved.
        guard !after.isEmpty, tabs.allSatisfy(inSpace),
              before.keys.allSatisfy({ after[$0] != nil || items[$0] == nil }) else { return false }
        for (id, row) in after {
            guard inSpace(id), Self.layout(items[id]) == Self.layout(row),
                  row.children.allSatisfy({ items[$0]?.parentID == id }) else { return false }
        }
        for (id, var row) in before {
            if var split = row.split, let live = items[id]?.split {
                split.timeLastActiveAt = live.timeLastActiveAt
                if let focus = live.focusTabID, row.children.contains(focus) { split.focusTabID = focus }
                row.data = .split(split)
            }
            items[id] = row
        }
        for (id, row) in before {
            for child in row.children where items[child]?.parentID != id { items[child]?.parentID = id }
        }
        for id in after.keys where before[id] == nil { items[id] = nil }
        return true
    }
}
