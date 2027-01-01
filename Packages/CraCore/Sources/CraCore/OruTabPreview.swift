import Foundation

/// Shared by the full-size drop preview and the sidebar's miniature. Use the same
/// coordinate system as ShellView (the first pane of a column starts at the top).
public enum OruSplitGeometry {
    public static func frames(ids: [UUID], layout: SplitData, size: CGSize, gap: CGFloat, scale: CGFloat,
                              stacking: Bool, grid: Bool,
                              minimum: CGFloat = SplitPaneLayout.Constants.minimumPaneLength) -> [UUID: CGRect] {
        guard !ids.isEmpty, size.width > 0, size.height > 0, Set(ids).count == ids.count else { return [:] }
        if stacking, let stacks = layout.stacks?.pruned(to: ids), stacks.isStacked {
            var l = SplitStackLayout(ids: stacks.order, stacks: stacks, orientation: layout.orientation, containerSize: size)
            l.gap = gap
            l.backingScaleFactor = scale
            l.minimumPaneLength = minimum
            return l.compute().frames
        }
        if SplitGridLayout.applies(panes: ids.count, enabled: SplitData.oruGrid(grid, stacking: stacking, layout: layout)) {
            var l = SplitGridLayout(ids: ids, orientation: layout.orientation, containerSize: size, factors: layout.grid ?? .init())
            l.gap = gap
            l.backingScaleFactor = scale
            l.minimumPaneLength = minimum
            return l.compute().frames
        }
        let factors = SplitPaneLayout.normalizedFactors(ids: ids, stored: layout.widthFactors)
        let panes = ids.map { SplitPaneLayout.Pane(id: $0, factor: factors[$0] ?? 0) }
        var l = SplitPaneLayout(panes: panes, orientation: layout.orientation, containerSize: size)
        l.gap = gap
        l.backingScaleFactor = scale
        l.minimumPaneLength = minimum
        return l.compute().frames
    }
}

public enum OruTabPreview {
    /// Keep Oru-only search terms out of the generated upstream settings index.
    public static let settingsEntries: [SettingsEntry] = SettingsIndex.entries.map { entry in
        guard entry.page == .sidebar, entry.title == "Tab card on hover" else { return entry }
        return SettingsEntry(tab: entry.tab, page: entry.page, section: entry.section,
                             title: entry.title, detail: entry.detail, marked: entry.marked,
                             keywords: entry.keywords + " thumbnail split preview 缩略图 分屏预览 标签页预览 组合页 悬停", sheet: entry.sheet)
    }

    /// White captions stay readable even over a white webpage.
    public static let captionShade: CGFloat = 0.62

    public static func ring(hovered: Bool, focused: Bool, reduceMotion: Bool) -> (width: CGFloat, duration: TimeInterval) {
        (hovered ? 2.5 : focused ? 1.5 : 0.5, reduceMotion ? 0 : Design.Motion.hover)
    }

    /// The tab switcher's last image may belong to a previous navigation, even on
    /// the same site. Never carry that image into the hover card.
    public static func canShowSnapshot(incognito: Bool, locked: Bool, discarded: Bool,
                                       capturedNavigation: Int?, navigation: Int) -> Bool {
        !incognito && !locked && !discarded && capturedNavigation == navigation
    }

    /// A full-size pane's 220 pt minimum would flatten all the saved proportions.
    public static func frames(ids: [UUID], layout: SplitData, size: CGSize, scale: CGFloat,
                              stacking: Bool, grid: Bool) -> [UUID: CGRect] {
        OruSplitGeometry.frames(ids: ids, layout: layout, size: size, gap: 3, scale: scale,
                                stacking: stacking, grid: grid, minimum: 22)
    }
}
