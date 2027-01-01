import CoreGraphics
import CraCore
import Foundation
import Testing

struct OruSplitLayoutTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    let area = CGSize(width: 1210, height: 910)

    @Test func automaticLayoutTracksOnlyMembership() throws {
        var group = SidebarItem.split(parent: UUID())
        let settings = AppSettings()
        group.title = "Research"
        group.children = [a, b]
        group.oruArrangeSplit(settings, creating: true)
        #expect(group.split?.orientation == .horizontal && group.split?.stacks == nil)
        group.children.append(c)
        group.oruArrangeSplit(settings)
        #expect(group.split?.stacks?.lines == [[a], [b, c]])
        group = try JSONDecoder().decode(SidebarItem.self, from: JSONEncoder().encode(group))
        group.children.append(d)
        group.oruArrangeSplit(settings)
        #expect(group.split?.stacks?.lines == [[a, b], [c, d]])
        group.children.removeFirst()
        group.oruArrangeSplit(settings)
        #expect(group.split?.stacks?.lines == [[b], [c, d]])
        group.children.removeLast()
        group.oruArrangeSplit(settings)
        #expect(group.title == "Research" && group.split?.stacks == nil)
    }

    @Test func explicitDropsOldGroupsAndSettingsKeepTheirLayout() {
        var group = SidebarItem.split(parent: UUID())
        group.children = [a, b, c]
        var settings = AppSettings()
        group.oruArrangeSplit(settings)
        #expect(group.split?.stacks == nil)
        group.oruArrangeSplit(settings, creating: true, directed: true)
        #expect(group.split?.stacks == nil)
        settings.splitStacks = false
        group.oruArrangeSplit(settings, creating: true)
        #expect(group.split?.stacks == nil)
        settings.splitGrid = true
        settings.splitStacks = true
        group.children.append(d)
        group.oruArrangeSplit(settings, creating: true)
        #expect(group.split?.stacks == nil)
    }

    @Test func manualColumnsOverrideTheGridOnlyForThatGroup() {
        var data = SplitData()
        let ids = [a, b, c, d]
        data.stacks = SplitLayoutPreset.columns.stacks(ids)
        #expect(SplitData.oruGrid(true, stacking: true, layout: data))
        data.oruAutomaticLayout = false
        #expect(!SplitData.oruGrid(true, stacking: true, layout: data))
        #expect(SplitData.oruGrid(true, stacking: false, layout: data))
        let frames = OruSplitGeometry.frames(ids: ids, layout: data, size: area, gap: 10, scale: 2, stacking: true, grid: true)
        #expect(frames.count == 4 && frames.values.allSatisfy { $0.height == area.height })
    }

    @Test func detentsRespectMinimumsAndDoubleClick() throws {
        let panes = [a, b].map { SplitPaneLayout.Pane(id: $0, factor: 0.5) }
        var layout = SplitPaneLayout(panes: panes, orientation: .horizontal, containerSize: area)
        layout.gap = 10
        for delta: CGFloat in [-200, 0, 200] {
            let moved = layout.dragging(dividerAfter: 0, by: delta + 8)
            let first = try #require(moved.factors[a])
            #expect(moved.snapped && abs(first * 1200 - (600 + delta)) < 0.01)
            #expect(!layout.dragging(dividerAfter: 0, by: delta + 13).snapped)
        }
        #expect(layout.dragging(dividerAfter: 0, by: nil).factors[a] == 0.5)
        layout.containerSize.width = 655
        let clamped = layout.dragging(dividerAfter: 0, by: -107)
        let first = try #require(clamped.factors[a])
        #expect(!clamped.snapped && first * 645 >= 220)
    }

    @Test func detentsWorkOnInnerAndGridDividers() throws {
        let ids = [a, b, c, d]
        var stack = SplitStackLayout(ids: ids, stacks: SplitLayoutPreset.grid.stacks(ids), orientation: .horizontal, containerSize: area)
        stack.gap = 10
        let inner = stack.draggingSnap(.init(axis: .vertical, index: 0, line: 0), by: -145)
        #expect(inner.snapped && inner.stacks.paneFactors[a] == 1.0 / 3)
        #expect(inner.stacks.paneFactors[c] == nil)
        var grid = SplitGridLayout(ids: ids, orientation: .horizontal, containerSize: area)
        grid.gap = 10
        let across = grid.draggingSnap(.init(axis: .horizontal, index: 0), by: 195)
        #expect(across.snapped && across.factors.columns == [2.0 / 3, 1.0 / 3])
    }
}
