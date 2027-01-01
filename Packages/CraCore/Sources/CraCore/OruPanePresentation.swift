import Foundation

/// A window's temporary view of one split. Nothing here moves its tabs or writes back
/// to its stored layout. In particular a divider drag while folded is local to that view.
public struct OruPanePresentation: Equatable {
    public enum Action: Equatable {
        case collapse, toggleFocus, restore(UUID), restoreAll
    }

    public struct Layout: Equatable {
        public var widths: [UUID: Double]
        public var orientation: SplitOrientation
        public var grid: SplitGridFactors?
        public var stacks: SplitStacks?

        public init(_ data: SplitData) {
            widths = data.widthFactors
            orientation = data.orientation
            grid = data.grid
            stacks = data.stacks
        }
    }

    public let children: [UUID]
    private let original: Layout
    public private(set) var collapsed: [UUID] = []
    public private(set) var solo: UUID?
    private var focusBeforeSolo: UUID?
    private var focusBeforeCollapse: UUID?
    private var resized: Layout?

    public init(children: [UUID], data: SplitData) {
        self.children = children
        original = Layout(data)
    }

    public var isReduced: Bool { solo != nil || !collapsed.isEmpty }
    public var visible: [UUID] {
        if let solo { return [solo] }
        return children.filter { !collapsed.contains($0) }
    }

    /// A changed layout, including an edit in another window, supersedes the temporary view.
    public func matches(children: [UUID], data: SplitData) -> Bool {
        self.children == children && original == Layout(data)
    }

    /// A sidebar or keyboard selection must never leave the focused page hidden.
    public mutating func reveal(_ id: UUID) {
        guard children.contains(id), !visible.contains(id) else { return }
        solo = nil
        focusBeforeSolo = nil
        if collapsed.contains(id) {
            collapsed.removeAll { $0 == id }
            resized = nil
            if collapsed.isEmpty { focusBeforeCollapse = nil }
        }
    }

    /// The pane to focus, or nil if the action is stale. While zoomed, preserve the
    /// folded view and its own resize, so a second click returns to exactly that view.
    public mutating func perform(_ action: Action, on id: UUID, focused: UUID) -> UUID? {
        let shown = visible
        guard let index = shown.firstIndex(of: id) else { return nil }
        let current = shown.contains(focused) ? focused : id
        switch action {
        case .collapse:
            guard shown.count > 1 else { return nil }
            if collapsed.isEmpty { focusBeforeCollapse = current }
            collapsed = children.filter { $0 == id || collapsed.contains($0) }
            resized = nil
            return current != id ? current : shown[index + 1 < shown.count ? index + 1 : index - 1]
        case .toggleFocus:
            if solo != nil {
                solo = nil
                defer { focusBeforeSolo = nil }
                return focusBeforeSolo ?? current
            }
            guard shown.count > 1 else { return nil }
            focusBeforeSolo = current
            solo = id
            return id
        case .restore(let target):
            guard collapsed.contains(target) else { return nil }
            reveal(target)
            return target
        case .restoreAll:
            guard isReduced else { return nil }
            let next = focusBeforeCollapse ?? focusBeforeSolo ?? current
            collapsed.removeAll()
            solo = nil
            focusBeforeSolo = nil
            focusBeforeCollapse = nil
            resized = nil
            return next
        }
    }

    public var layout: Layout {
        if let resized { return resized }
        guard !collapsed.isEmpty else { return original }
        var result = original
        result.grid = nil
        let remaining = children.filter { !collapsed.contains($0) }
        if let stacks = original.stacks?.pruned(to: remaining) {
            result.stacks = stacks
            // When the last stacked pair separates, the remaining lines form a regular row.
            if !stacks.isStacked, stacks.lineFactors.count == stacks.lines.count {
                result.widths = Dictionary(uniqueKeysWithValues: zip(stacks.order, stacks.lineFactors))
            }
        }
        return result
    }

    public mutating func resize(_ change: (inout Layout) -> Void) {
        guard !collapsed.isEmpty, solo == nil else { return }
        var result = layout
        change(&result)
        resized = result
    }
}
