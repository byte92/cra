import Foundation

extension SettingsTab {
    private static let accountTitle = L10n.key("Account & Sync")

    /// Keep the name on the member card and in the Window menu. Give Sync a stable label in the sidebar.
    public var sidebarTitle: String { self == .sync ? L10n.lookup(Self.accountTitle) : title }

    /// Search the extra label in English and in the user's language alongside the original tab name.
    var sidebarKeywords: [String] { self == .sync ? SettingsSearch.bothWords(Self.accountTitle) : [] }
}

extension SettingsSearch {
    public static let toggleShortcut = KeyChord(key: "f", modifiers: KeyChord.Modifiers.command.rawValue)
}
