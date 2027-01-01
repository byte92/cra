import CraCore
import Foundation
import Testing

struct OruPanePresentationTests {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    @Test func zoomFromAnotherPaneRestoresFocusAndWidths() {
        var data = SplitData()
        data.widthFactors = [a: 0.25, b: 0.75]
        var view = OruPanePresentation(children: [a, b], data: data)
        #expect(view.perform(.toggleFocus, on: b, focused: a) == b)
        #expect(view.visible == [b])
        #expect(view.perform(.collapse, on: b, focused: b) == nil)
        #expect(view.perform(.toggleFocus, on: b, focused: b) == a)
        #expect(view.visible == [a, b])
        #expect(view.layout.widths == data.widthFactors)
        #expect(!view.isReduced)
    }

    @Test func collapseChoosesNeighborKeepsOneAndRestoresInOrder() {
        var view = OruPanePresentation(children: [a, b, c], data: SplitData())
        #expect(view.perform(.collapse, on: c, focused: c) == b)
        #expect(view.perform(.collapse, on: a, focused: b) == b)
        #expect(view.collapsed == [a, c])
        #expect(view.perform(.collapse, on: b, focused: b) == nil)
        #expect(view.perform(.restore(d), on: b, focused: b) == nil)
        #expect(view.visible == [b])
        #expect(view.perform(.restore(a), on: b, focused: b) == a)
        #expect(view.visible == [a, b])
        #expect(view.perform(.restoreAll, on: a, focused: a) == c)
        #expect(view.visible == [a, b, c])
    }

    @Test func temporaryResizeSurvivesZoomWithoutChangingOriginalStacks() {
        var data = SplitData()
        data.stacks = SplitStacks(lines: [[a], [b, c]], lineFactors: [0.7, 0.3])
        var view = OruPanePresentation(children: [a, b, c], data: data)
        #expect(view.perform(.collapse, on: b, focused: b) == c)
        #expect(view.layout.widths == [a: 0.7, c: 0.3])
        view.resize { $0.widths = [a: 0.45, c: 0.55] }
        #expect(view.perform(.toggleFocus, on: a, focused: c) == a)
        #expect(view.perform(.toggleFocus, on: a, focused: a) == c)
        #expect(view.visible == [a, c])
        #expect(view.layout.widths == [a: 0.45, c: 0.55])
        #expect(view.perform(.restoreAll, on: a, focused: c) == b)
        #expect(view.layout == OruPanePresentation.Layout(data))
    }

    @Test func selectionRevealsOnlyRequestedPaneAndRespectsLayoutChanges() {
        var data = SplitData()
        data.grid = SplitGridFactors(columns: [0.3, 0.7], rows: [0.4, 0.6])
        var view = OruPanePresentation(children: [a, b, c, d], data: data)
        #expect(view.perform(.collapse, on: a, focused: b) == b)
        #expect(view.perform(.collapse, on: b, focused: b) == c)
        #expect(view.perform(.toggleFocus, on: c, focused: c) == c)
        view.reveal(c)
        #expect(view.visible == [c])
        view.reveal(a)
        #expect(view.visible == [a, c, d])
        #expect(view.layout.grid == nil)
        data.focusTabID = a
        #expect(view.matches(children: [a, b, c, d], data: data))
        #expect(!view.matches(children: [a, b, c], data: data))
        #expect(!view.matches(children: [a, c, b, d], data: data))
        view.reveal(b)
        #expect(view.layout.grid == data.grid)
        data.orientation = .vertical
        #expect(!view.matches(children: [a, b, c, d], data: data))
    }
}
