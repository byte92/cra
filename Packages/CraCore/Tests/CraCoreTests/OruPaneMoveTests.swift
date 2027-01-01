import CoreGraphics
import CraCore
import Foundation
import Testing

struct OruPaneMoveTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    let area = CGRect(x: 0, y: 0, width: 1200, height: 900)

    private func row(_ pane: UUID, data: SplitData = SplitData(), stacking: Bool = true) throws -> OruPaneMove {
        let ids = [a, b, c]
        let frames = Dictionary(uniqueKeysWithValues: ids.enumerated().map { i, id in
            (id, data.orientation == .horizontal
                ? CGRect(x: i * 400, y: 0, width: 400, height: 900)
                : CGRect(x: 0, y: 600 - i * 300, width: 1200, height: 300))
        })
        let start = try #require(frames[pane])
        return try #require(OruPaneMove(pane: pane, children: ids, data: data, frames: frames, area: area,
                                        stacking: stacking, grid: false, start: CGPoint(x: start.midX, y: start.maxY - 10)))
    }

    @Test func centreSwapsDistantPagesAndEdgesInsertKeepingSizes() throws {
        var data = SplitData()
        data.widthFactors = [a: 0.5, b: 0.3, c: 0.2]
        data.focusTabID = a
        var move = try row(a, data: data)
        move.move(to: CGPoint(x: 1000, y: 450))
        let swapped = try #require(move.result(from: data))
        #expect(swapped.children == [c, b, a])
        #expect(swapped.data.widthFactors == [c: 0.5, b: 0.3, a: 0.2])
        #expect(swapped.data.focusTabID == a)
        #expect(move.label(from: data) == SplitPaneSwap.swapTitle)
        move.move(to: CGPoint(x: 810, y: 450))
        let before = try #require(move.result(from: data))
        #expect(before.children == [b, a, c])
        #expect(before.data.widthFactors == [b: 0.5, a: 0.3, c: 0.2])
        let jitter = move.move(to: CGPoint(x: 900, y: 450))
        #expect(!jitter, "Keep the edge across small movements")
        move.move(to: CGPoint(x: 1190, y: 450))
        #expect(move.result(from: data)?.children == [b, c, a])
        move.move(to: CGPoint(x: 410, y: 450))
        #expect(move.result(from: data) == nil)
        #expect(move.label(from: data) == nil)
    }

    @Test func verticalInsertAlsoWorksWithStackingDisabled() throws {
        var data = SplitData()
        data.orientation = .vertical
        var move = try row(c, data: data, stacking: false)
        move.move(to: CGPoint(x: 600, y: 750))
        #expect(move.result(from: data)?.children == [c, b, a])
        move.move(to: CGPoint(x: 600, y: 610))
        #expect(move.result(from: data)?.children == [a, c, b])
        move.move(to: CGPoint(x: 600, y: 890))
        #expect(move.result(from: data)?.children == [c, a, b])
    }

    @Test func dragAcrossToolbarsDoesNotAccidentallyStack() throws {
        var move = try row(a)
        move.move(to: CGPoint(x: 1000, y: 888))
        #expect(move.target == .place(c))
        move.move(to: CGPoint(x: 1000, y: 450))
        move.move(to: CGPoint(x: 1000, y: 888))
        #expect(move.result(from: SplitData())?.data.stacks?.lines == [[b], [a, c]])
        move.move(to: CGPoint(x: 1000, y: 30))
        #expect(move.result(from: SplitData())?.data.stacks?.lines == [[b], [c, a]])
    }

    @Test func aRemainingStackUsesItsVisibleDirectionForReordering() throws {
        var data = SplitData()
        data.stacks = SplitStacks(lines: [[a, b, c]])
        let frames = [a: CGRect(x: 0, y: 600, width: 1200, height: 300),
                      b: CGRect(x: 0, y: 300, width: 1200, height: 300),
                      c: CGRect(x: 0, y: 0, width: 1200, height: 300)]
        var move = try #require(OruPaneMove(pane: a, children: [a, b, c], data: data, frames: frames, area: area,
                                            stacking: true, grid: false, start: CGPoint(x: 600, y: 885)))
        move.move(to: CGPoint(x: 600, y: 12))
        #expect(move.result(from: data)?.data.stacks?.lines == [[b, c, a]])
        move.move(to: CGPoint(x: 600, y: 150))
        #expect(move.result(from: data)?.data.stacks?.lines == [[c, b, a]])
    }

    @Test func aGridInsertsDownColumnsAndSwapsCentresWithoutChangingFactors() throws {
        var data = SplitData()
        data.grid = SplitGridFactors(columns: [0.5, 0.5], rows: [0.5, 0.5])
        let ids = [a, b, c, d]
        let grid = SplitGridLayout(ids: ids, orientation: .horizontal, containerSize: area.size)
        var move = try #require(OruPaneMove(pane: a, children: ids, data: data, frames: grid.compute().frames,
                                            area: area, stacking: true, grid: true, start: CGPoint(x: 300, y: 890)))
        move.move(to: CGPoint(x: 900, y: 225))
        #expect(move.result(from: data)?.children == [d, b, c, a])
        move.move(to: CGPoint(x: 900, y: 10))
        let result = try #require(move.result(from: data))
        #expect(result.children == [c, d, b, a])
        #expect(result.data.grid == data.grid)
        move.move(to: CGPoint(x: 1190, y: 225))
        #expect(move.result(from: data)?.children == [b, c, d, a])
    }

    @Test func movingOutAndReturningReplacesThePreviewWithoutChangingTheSplit() throws {
        var move = try row(a)
        let target = CGPoint(x: 1000, y: 450)
        let data = SplitData()
        move.move(to: target)
        for exit in [OruPaneMove.Exit.sidebar, .window(copy: false), .window(copy: true)] {
            let changed = move.move(to: target, exit: exit)
            #expect(changed)
            #expect(move.target == .home)
            #expect(move.label(from: data) != nil)
            #expect(move.result(from: data) == nil)
        }
        move.move(to: target)
        #expect(move.exit == nil)
        #expect(move.result(from: data)?.children == [c, b, a])
        move.move(to: CGPoint(x: -100, y: 400))
        #expect(move.result(from: data) == nil)
        #expect(move.label(from: data) == nil)
    }
}
