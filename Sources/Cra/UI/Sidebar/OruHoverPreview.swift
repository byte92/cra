import AppKit

/// Built only after the hover delay. Reads the switcher's existing in-memory
/// thumbnails, never creates a renderer or asks one for a new picture.
@MainActor
struct OruHoverPreview {
    static var settingDetail: String? {
        guard L10n.language == "en" || L10n.language.hasPrefix("zh") else { return nil }
        return OruText.pick("悬停查看标签页缩略图和快捷操作。点击分屏预览中的页面即可切换。",
                            "Hover to preview tabs and quick actions. Click a page in a split preview to switch to it.")
    }

    struct Page {
        let id: UUID
        let title: String
        let icon: NSImage?
        let snapshot: NSImage?
        let navigation: Int?
    }

    let id: UUID
    let title: String
    let icon: NSImage?
    let flipIcon: Bool
    let url: String
    let slots: [TabHoverCard.Slot]
    let glassOpacity: CGFloat?
    private let split: SplitData?
    private let stacking: Bool
    private let grid: Bool
    private let pages: [Page]
    var isSplit: Bool { split != nil }
    var height: CGFloat { isSplit ? 158 : pages.isEmpty ? 0 : 90 }

    init?(row: SidebarRowView, dark: Bool) {
        guard let list = row.list, list.store.settings.tabHoverCard, !list.store.isLocked(space: list.spaceID) else { return nil }
        let store = list.store, settings = store.settings
        stacking = settings.splitStacks
        grid = settings.splitGrid
        glassOpacity = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? nil : SidebarControlGlass.opacity(in: settings)
        if let tab = row as? TabRowView, let m = tab.model, let state = list.tabHoverCardTab(tab),
           let page = store.item(m.id)?.tab {
            id = m.id
            title = m.title
            icon = m.icon
            flipIcon = m.icon != nil && list.favicons.glyphIsDark(forKey: page.iconKey) == dark
            url = page.url
            split = nil
            slots = TabHoverCard.buttons(for: state)
            let single = Self.page(m.id, title: m.title, icon: m.icon, list: list)
            // Without a picture the usual compact card keeps all its actions.
            pages = single.snapshot == nil ? [] : [single]
        } else if let m = (row as? SplitRowView)?.model, m.cells.count > 1,
                  let layout = store.item(m.id)?.split, !store.isIncognito(space: list.spaceID) {
            id = m.id
            title = m.shownTitle
            icon = m.icon ?? NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)
            flipIcon = false
            url = ""
            split = layout
            slots = []
            pages = m.cells.map { Self.page($0.id, title: $0.title, icon: $0.icon, list: list) }
        } else { return nil }
    }

    private static func page(_ id: UUID, title: String, icon: NSImage?, list: SpaceListView) -> Page {
        let store = list.store
        let runtime = (NSApp.delegate as? AppDelegate)?.runtime(for: id)
        let navigation = runtime?.browser.navigationStarts
        var image: NSImage?
        if let rt = runtime, let navigation, !rt.browser.isClosed,
           OruTabPreview.canShowSnapshot(incognito: rt.browser.isIncognito || store.isIncognito(space: list.spaceID),
                                         locked: store.isLocked(item: id), discarded: rt.discarded,
                                         capturedNavigation: rt.snapshotNavigation, navigation: navigation) {
            image = rt.snapshot
        }
        return Page(id: id, title: title, icon: icon, snapshot: image, navigation: navigation)
    }

    /// A page left the split, went to sleep or navigated while the pointer was
    /// stationary. Drop the card instead of reusing an old picture for a new page.
    func isCurrent(in list: SpaceListView) -> Bool {
        let store = list.store
        guard store.settings.tabHoverCard, !store.isLocked(space: list.spaceID) else { return false }
        if let split {
            guard !store.isIncognito(space: list.spaceID), let item = store.item(id),
                  item.children == pages.map(\.id), item.split == split,
                  store.settings.splitStacks == stacking, store.settings.splitGrid == grid else { return false }
        } else if store.item(id)?.tab?.url != url { return false }
        for page in pages where page.snapshot != nil {
            let current = Self.page(page.id, title: page.title, icon: page.icon, list: list)
            if current.snapshot == nil || current.navigation != page.navigation { return false }
        }
        return true
    }

    func install(on card: NSView, dark: Bool, choose: @escaping (UUID) -> Void) {
        if let glassOpacity {
            SidebarControlGlass().show(in: card, opacity: glassOpacity, dark: dark,
                                       cornerRadius: TabHoverCardMetrics.corner, regular: true)
        }
        guard height > 0 else { return }
        let size = CGSize(width: card.bounds.width - 16, height: height)
        let frames = OruTabPreview.frames(ids: pages.map(\.id), layout: split ?? SplitData(), size: size,
                                          scale: card.window?.backingScaleFactor ?? 2, stacking: stacking, grid: grid)
        for page in pages {
            guard let frame = frames[page.id], !frame.isEmpty else { continue }
            let button = OruPreviewButton(page: page, frame: frame.offsetBy(dx: 8, dy: isSplit ? 8 : 37),
                                          focused: split?.focusTabID == page.id, split: isSplit, dark: dark) {
                choose(page.id)
            }
            card.addSubview(button)
        }
    }

    /// cra://debug?tabHoverCardPress=page1 clicks the first preview, etc.
    static func debugPress(_ kind: String, in card: NSView) -> Bool {
        let buttons = card.subviews.compactMap { $0 as? OruPreviewButton }
        guard let number = Int(kind.dropFirst(4)), number > 0, number <= buttons.count else { return false }
        buttons[number - 1].performClick(nil)
        return true
    }
}

/// A native, accessible button even for a sleeping pane. Its title and site icon
/// still identify it when the switcher has no usable image.
private final class OruPreviewButton: NSButton {
    private let choose: () -> Void
    private let focused: Bool
    private var hovered = false { didSet { updateRing() } }

    init(page: OruHoverPreview.Page, frame: CGRect, focused: Bool, split: Bool, dark: Bool,
         choose: @escaping () -> Void) {
        self.choose = choose
        self.focused = focused
        super.init(frame: frame)
        title = ""
        isBordered = false
        target = self
        action = #selector(selectPage)
        toolTip = page.title
        setAccessibilityLabel(page.title)
        wantsLayer = true
        layer?.cornerRadius = Design.Radius.pageCard
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor(white: dark ? 0.21 : 0.91, alpha: 1).cgColor
        if let picture = page.snapshot {
            let image = CALayer()
            image.frame = bounds
            image.contents = picture.layerContents(forContentsScale: 2)
            image.contentsGravity = .resizeAspectFill
            layer?.addSublayer(image)
        }
        if split {
            let showName = bounds.width >= 64 && bounds.height >= 25
            let badge = CALayer()
            badge.frame = showName ? CGRect(x: 0, y: 0, width: bounds.width, height: 21)
                                   : CGRect(x: bounds.midX - 9, y: bounds.midY - 9, width: 18, height: 18)
            badge.backgroundColor = NSColor.black.withAlphaComponent(OruTabPreview.captionShade).cgColor
            badge.cornerRadius = showName ? 0 : Design.Radius.badge
            badge.cornerCurve = .continuous
            layer?.addSublayer(badge)
            let icon = SidebarFaviconView(size: 12)
            icon.setFrameOrigin(showName ? NSPoint(x: 5, y: 5) : NSPoint(x: bounds.midX - 6, y: bounds.midY - 6))
            var colors = SidebarColors()
            colors.isDark = true
            colors.textTertiary = .white
            icon.show(page.icon, flip: false, colors: colors)
            addSubview(icon)
            if showName {
                let label = NSTextField(labelWithString: page.title)
                label.font = .systemFont(ofSize: Design.TypeSize.badge, weight: .medium)
                label.textColor = .white
                label.lineBreakMode = .byTruncatingTail
                label.frame = NSRect(x: 19, y: 4, width: bounds.width - 23, height: 13)
                addSubview(label)
            }
        }
        updateRing()
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc private func selectPage() { choose() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    private func updateRing() {
        guard let layer else { return }
        let target = OruTabPreview.ring(hovered: hovered, focused: focused, reduceMotion: ReduceMotion.isOn)
        if window != nil, target.duration > 0 {
            let ring = CABasicAnimation(keyPath: "borderWidth")
            ring.fromValue = layer.presentation()?.borderWidth ?? layer.borderWidth
            ring.toValue = target.width
            ring.duration = target.duration
            layer.add(ring, forKey: "oru.preview.ring")
        } else {
            layer.removeAnimation(forKey: "oru.preview.ring")
        }
        layer.borderWidth = target.width
        layer.borderColor = (hovered || focused ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
    }
}
