import Foundation

extension SplitData {
    /// A manual columns/rows preset is a stack of singletons. Only override the global grid
    /// for that explicit choice. A group from a previous version has no marker.
    public static func oruGrid(_ enabled: Bool, stacking: Bool, layout: SplitData?) -> Bool {
        enabled && !(stacking && layout?.oruAutomaticLayout == false && layout?.stacks?.isStacked == false)
    }
}

extension SidebarItem {
    /// Keep a split's order and focus through 2 → 3 → 4 and back. The regular stack field holds the
    /// actual geometry so duplicating, restoring and opening a group all use the same renderer.
    /// Explicit drops and edited layouts keep their own placement. Opting into the existing grid
    /// setting keeps its row-first order, orientation and linked dividers.
    public mutating func oruArrangeSplit(_ settings: AppSettings, creating: Bool = false, directed: Bool = false) {
        guard var layout = split, creating || layout.oruAutomaticLayout == true else { return }
        if directed {
            layout.oruAutomaticLayout = false
        } else if !settings.splitStacks || settings.splitGrid {
            layout.oruAutomaticLayout = nil
            layout.stacks = nil
        } else {
            layout.oruAutomaticLayout = true
            switch children.count {
            case 0...2: layout.stacks = nil
            case 3: layout.stacks = SplitLayoutPreset.mainLeft.stacks(children)
            default: layout.stacks = SplitLayoutPreset.grid.stacks(children)
            }
        }
        data = .split(layout)
    }
}

/// Divider detents are relative to just the two neighbouring panes, including inside a stack.
/// The existing drag tracker emits the alignment haptic when entering a detent.
enum OruDividerSnap {
    static func length(_ first: CGFloat, total: CGFloat, minimum: CGFloat, otherMinimum: CGFloat, distance: CGFloat) -> CGFloat? {
        guard distance > 0 else { return nil }
        return [total / 3, total / 2, total * 2 / 3]
            .filter { $0 >= minimum && total - $0 >= otherMinimum && abs(first - $0) < distance }
            .min { abs(first - $0) < abs(first - $1) }
    }
}
