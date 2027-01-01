import CraCore
import Foundation
import Testing

struct OruTabPreviewTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    let size = CGSize(width: 270, height: 158)

    @Test func previewRingRetainsItsStateWithReducedMotion() {
        let idle = OruTabPreview.ring(hovered: false, focused: false, reduceMotion: false)
        let active = OruTabPreview.ring(hovered: false, focused: true, reduceMotion: false)
        let hover = OruTabPreview.ring(hovered: true, focused: false, reduceMotion: false)
        let reduced = OruTabPreview.ring(hovered: true, focused: false, reduceMotion: true)
        #expect(idle.width < active.width && active.width < hover.width)
        #expect(hover.duration == Design.Motion.hover && hover.duration > 0)
        #expect(reduced.width == hover.width && reduced.duration == 0)
    }

    private func frames(_ ids: [UUID], _ data: SplitData = .init(), stacking: Bool = true, grid: Bool = true) -> [UUID: CGRect] {
        OruTabPreview.frames(ids: ids, layout: data, size: size, scale: 2, stacking: stacking, grid: grid)
    }

    @Test func settingIsSearchableWithoutChangingItsDefault() {
        #expect(!AppSettings().tabHoverCard)
        for keyword in ["缩略图", "分屏预览", "thumbnail"] {
            #expect(SettingsSearch.results(for: keyword, in: OruTabPreview.settingsEntries).contains { $0.title == "Tab card on hover" })
        }
    }

    @Test func snapshotsMustBelongToTheCurrentPage() {
        func allowed(_ navigation: Int?, incognito: Bool = false, locked: Bool = false, discarded: Bool = false) -> Bool {
            OruTabPreview.canShowSnapshot(incognito: incognito, locked: locked, discarded: discarded,
                                         capturedNavigation: navigation, navigation: 3)
        }
        #expect(allowed(3))
        #expect(!allowed(nil))
        #expect(!allowed(2))
        #expect(!allowed(3, incognito: true))
        #expect(!allowed(3, locked: true))
        #expect(!allowed(3, discarded: true))
    }

    @Test func previewKeepsOrderAndStoredFractions() throws {
        #expect(frames([a])[a] == CGRect(origin: .zero, size: size))
        #expect(frames([]).isEmpty)
        #expect(frames([a, a]).isEmpty)
        var data = SplitData()
        data.widthFactors = [a: 2.0 / 3]
        let columns = frames([a, b], data)
        let left = try #require(columns[a]), right = try #require(columns[b])
        #expect(left.width == right.width * 2)
        #expect(right.minX == left.maxX + 3)
        data.orientation = .vertical
        let rows = frames([b, a], data)
        let top = try #require(rows[b]), bottom = try #require(rows[a])
        #expect(top.minY == bottom.maxY + 3)
        #expect(top.height < bottom.height)
    }

    @Test func stacksWinOverGridAndArePrunedBeforeDrawing() throws {
        var data = SplitData()
        data.stacks = SplitStacks(lines: [[a], [b, UUID(), c, d]])
        let stacked = frames([a, b, c, d], data)
        #expect(stacked.count == 4)
        #expect(stacked[a]?.height == size.height)
        let first = try #require(stacked[b]), last = try #require(stacked[d])
        #expect(first.minX == last.minX && first.minY > last.maxY)
        data.grid = SplitGridFactors(columns: [0.6, 0.4], rows: [0.7, 0.3])
        let grid = frames([a, b, c, d], data, stacking: false)
        let tl = try #require(grid[a]), br = try #require(grid[d])
        #expect(tl.minY > br.maxY && tl.maxX < br.minX)
        #expect(tl.width > br.width && tl.height > br.height)
        let row = frames([a, b, c, d], data, stacking: false, grid: false)
        #expect(row.values.allSatisfy { $0.height == size.height })
    }
}
