import AppKit
import SwiftUI

/// The product always uses the sidebar. Isolated scenarios can still exercise upstream's toolbar
/// after a merge without changing the user's preferences or duplicating the settings pages.
enum SettingsPresentation {
    static let usesSidebar = ProcessInfo.processInfo.environment["CRA_TEST_SETTINGS_TOOLBAR"] != "1" || !AppPaths.allowsTestHooks
    static let headerHeight = SettingsMetrics.tabBarTop + SettingsMetrics.tabBarHeight + 1
    static let corner: CGFloat = 9
    static let searchField = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ink: NSColor = dark ? .black : .white
        return ink.withAlphaComponent(dark ? 0.24 : 0.65)
    })

    static func detailFrame(in bounds: CGRect) -> CGRect {
        CGRect(x: bounds.maxX - SettingsMetrics.pageWidth, y: bounds.minY,
               width: SettingsMetrics.pageWidth, height: bounds.height)
    }
}

extension SettingsNavigation {
    var expandedTab: SettingsTab? { sidebarCollapsed || tab.pages.isEmpty ? nil : tab }
    var showingResults: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Only an explicit click can collapse the active category. Deep links always reveal their destination.
    func select(_ t: SettingsTab) {
        if t == expandedTab && !searching && query.isEmpty {
            sidebarCollapsed = true
        } else {
            show(t)
        }
    }
}

/// Keep the sidebar mounted as the detail area switches between the original pane and search results.
/// The closure stays lazy so closing the window can release the current page.
struct SettingsSidebarLayout<Page: View>: View {
    let nav: SettingsNavigation
    @ViewBuilder let page: () -> Page

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(nav: nav)
            Rectangle().fill(Color(nsColor: SettingsPalette.tabLine)).frame(width: 1)
            VStack(spacing: 0) {
                SettingsHeading(nav: nav)
                Group {
                    if !nav.drawsPage {
                        EmptyView()
                    } else if nav.showingResults {
                        SettingsSearchResults(nav: nav)
                    } else {
                        page()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            }
            .frame(width: SettingsMetrics.pageWidth)
        }
        .background(Color.settingsWindow)
        .environment(\.settingsHighlight, nav.highlight)
    }
}

private struct SettingsHeading: View {
    let nav: SettingsNavigation

    var body: some View {
        let results = nav.showingResults
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(L10n.tr("Settings"))
                if results || nav.page != nil {
                    Image(systemName: "chevron.forward").imageScale(.small)
                    Text(results ? L10n.tr("Search") : nav.tab.sidebarTitle)
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            Text(results ? L10n.tr("Search Results") : nav.page?.title ?? nav.tab.sidebarTitle)
                .font(.title.bold()).accessibilityAddTraits(.isHeader)
        }
        .padding(.leading, nav.tab == .shortcuts && !results ? 12 : SettingsMetrics.paneInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: SettingsPresentation.headerHeight)
    }
}

private struct SettingsSidebar: View {
    let nav: SettingsNavigation

    var body: some View {
        VStack(spacing: 0) {
            SidebarSearchField(nav: nav)
                .padding(.horizontal, 11)
                .padding(.top, 42).padding(.bottom, 12)
            ScrollView(.vertical) {
                VStack(spacing: 1) {
                    ForEach(SettingsTab.allCases) { tab in
                        if tab == .general || tab == .shortcuts {
                            Divider().padding(.horizontal, 6).frame(height: 11)
                        }
                        let expanded = tab == nav.expandedTab
                        SettingsSidebarButton(title: tab.sidebarTitle, tab: tab, expanded: expanded,
                                              selected: !nav.showingResults && nav.tab == tab && !expanded) {
                            nav.select(tab)
                        }
                        if expanded {
                            ForEach(tab.pages) { page in
                                SettingsSidebarButton(title: page.title, selected: !nav.showingResults && nav.page == page) {
                                    nav.show(SettingsPlace(page))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
        .frame(width: SettingsMetrics.pageListWidth)
        .background(LinearGradient(colors: [.blue.opacity(0.10), .indigo.opacity(0.045), .purple.opacity(0.09)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

private struct SettingsSidebarButton: View {
    let title: String
    var tab: SettingsTab?
    var expanded = false
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if let tab {
                    HStack(spacing: 9) {
                        Image(systemName: tab.symbol).font(.title3).frame(width: 16)
                        Text(title).fontWeight(selected ? .semibold : .medium)
                            .lineLimit(tab == .sync ? 2 : 1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !tab.pages.isEmpty {
                            Image(systemName: expanded ? "chevron.down" : "chevron.forward")
                                .font(.system(size: SettingsMetrics.pageChevronSize, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 9).frame(height: 33)
                } else {
                    Text(title)
                        .font(.system(size: SettingsMetrics.pageTitleSize, weight: selected ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 34).padding(.trailing, 7).frame(height: 28)
                }
            }
            .foregroundStyle(Color.primary)
            .background(RoundedRectangle(cornerRadius: SettingsPresentation.corner, style: .continuous)
                .fill(Color.primary.opacity(hovered && !selected ? 0.06 : 0)))
            .modifier(SidebarSelection(selected: selected))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(tab?.pages.isEmpty == false ? (expanded ? L10n.tr("Collapse") : L10n.tr("Expand")) : "")
    }
}

/// Retain the system glass selection on macOS 27 and the outlined fallback on earlier releases (#2158).
private struct SidebarSelection: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SettingsPresentation.corner, style: .continuous)
        if selected, SettingsTabLookSetting.shared.look.glassPill, #available(macOS 26, *) {
            content
                .glassEffect(.regular.tint(Color.settingsAccent.opacity(0.18)), in: shape)
                .onAppear { SettingsTabLookSetting.shared.drawn = "glass" }
        } else if selected {
            content
                .background(shape.fill(Color.settingsAccent.opacity(0.17)))
                .overlay(shape.strokeBorder(Color.settingsAccent.opacity(0.15), lineWidth: 1))
                .onAppear { SettingsTabLookSetting.shared.drawn = "outlined" }
        } else {
            content
        }
    }
}

/// Always available, but only takes the keyboard on request. Escape and ⌘F return to the current page.
private struct SidebarSearchField: View {
    @Bindable var nav: SettingsNavigation
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SettingsPresentation.corner, style: .continuous)
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.tr("Search Settings"), text: $nav.query)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { if let first = nav.selectedResult { nav.reveal(first) } }
                .onKeyPress(.downArrow) { nav.moveSelection(1); return .handled }
                .onKeyPress(.upArrow) { nav.moveSelection(-1); return .handled }
                .onExitCommand { nav.endSearch() }
            if !nav.query.isEmpty {
                Button {
                    nav.query = ""
                    nav.startSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.lookup(L10n.key("Clear search"), english: L10n.tr("Clear")))
            } else if !focused {
                Text(SettingsSearch.toggleShortcut.display)
                    .font(.caption).foregroundStyle(.secondary).fixedSize()
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(shape.fill(SettingsPresentation.searchField))
        .overlay(shape.strokeBorder(focused ? Color.settingsAccent : Color.settingsHairline, lineWidth: focused ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { nav.startSearch() }
        .help(L10n.tr("Search Settings (⌘F)"))
        .onChange(of: nav.searching, initial: true) { _, active in focused = active }
        .onChange(of: focused) { _, active in nav.searching = active }
    }
}

/// Four or five full-size key caps exceed the detail column beside the sidebar. Measure
/// the original row before scaling, so the list, glyphs and spacing remain owned by Shortcuts.
struct ShortcutCapsFit: ViewModifier {
    let count: Int

    func body(content: Content) -> some View {
        if count > 0 {
            let rowWidth = CGFloat(count) * BigKeyCap.side + CGFloat(count - 1) * 6
            GeometryReader { column in
                content.fixedSize().scaleEffect(min(1, column.size.width / rowWidth), anchor: .leading)
            }
            .frame(height: BigKeyCap.side)
        }
    }
}
