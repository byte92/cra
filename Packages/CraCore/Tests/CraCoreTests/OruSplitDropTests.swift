import CraCore
import Foundation
import Testing

struct OruSplitDropTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
    typealias Batch = OruSplitDrop.Batch

    @Test func alreadyVisiblePagesStayInPlace() {
        #expect(OruSplitDrop.additions([b, a, c, b], to: [a]) == [b, c])
        #expect(OruSplitDrop.additions([c, a, b], to: [a, b]) == [c])
        #expect(OruSplitDrop.additions([a], to: [a]).isEmpty)
    }

    @Test func centreAddsAfterTheWholeColumnUnlessReplacementIsExplicit() {
        func centre(_ count: Int, shift: Bool) -> OruSplitDrop.Target? {
            OruSplitDrop.target(.replace(index: 0), panes: [a, b, c], adding: count, limit: 4,
                                orientation: .horizontal, lines: [[a, b], [c]], replace: shift)
        }
        #expect(centre(1, shift: false) == .insert(.init(index: 2, orientation: .horizontal)))
        #expect(centre(1, shift: true) == .replace(index: 0))
        #expect(centre(2, shift: true) == nil)
        #expect(centre(0, shift: false) == nil)
    }

    @Test func oneDragKeepsTheOriginalBesideTwoOrderedPanes() throws {
        for axis in [SplitOrientation.horizontal, .vertical] {
            for side in [0, 1] {
                let plan = try #require(Batch(panes: [a], adding: [c, b], target: .insert(.init(index: side, orientation: axis)),
                                              before: .init(), stacking: true, limit: 4))
                #expect(plan.layout.stacks?.lines == (side == 1 ? [[a], [c, b]] : [[c, b], [a]]))
                #expect(plan.layout.orientation == axis)
                let frames = plan.frames(size: CGSize(width: 1200, height: 900), gap: 8, scale: 2, stacking: true, grid: false)
                let first = try #require(frames[c]), second = try #require(frames[b])
                if axis == .horizontal {
                    #expect(first.minY > second.maxY && first.minX == second.minX)
                } else {
                    #expect(first.maxX < second.minX && first.minY == second.minY)
                }
            }
        }
    }

    @Test func stackedDropSharesOnlyItsTargetAndRejectsOverflow() throws {
        var before = SplitData()
        before.widthFactors = [a: 0.6, b: 0.4]
        let target = OruSplitDrop.Target.stack(.init(index: 0, after: true))
        let plan = try #require(Batch(panes: [a, b], adding: [c, d], target: target, before: before, stacking: true, limit: 4))
        let stacks = try #require(plan.layout.stacks)
        #expect(stacks.lines == [[a, c, d], [b]])
        #expect(stacks.lineFactors == [0.6, 0.4])
        #expect(stacks.paneFactors[a] == stacks.paneFactors[c])
        #expect(stacks.paneFactors[c] == stacks.paneFactors[d])
        #expect(Batch(panes: [a, b], adding: [c, d, e], target: target, before: before, stacking: true, limit: 4) == nil)
        #expect(Batch(panes: [a, b], adding: [c, a], target: target, before: before, stacking: true, limit: 8) == nil)
        #expect(Batch(panes: [a, b], adding: [c, d], target: .replace(index: 0), before: before, stacking: true, limit: 8) == nil)
    }

    @Test func disabledStackingRespectsGridAndRowSettings() throws {
        let plan = try #require(Batch(panes: [a, b], adding: [c, d], target: .insert(.init(index: 1, orientation: .horizontal)),
                                      before: .init(), stacking: false, limit: 4))
        #expect(plan.order == [a, c, d, b])
        #expect(plan.layout.stacks == nil)
        for grid in [true, false] {
            let frames = plan.frames(size: CGSize(width: 1200, height: 800), gap: 8, scale: 2, stacking: false, grid: grid)
            #expect(Set(frames.values.map(\.minY)).count == (grid ? 2 : 1))
        }
    }
}
