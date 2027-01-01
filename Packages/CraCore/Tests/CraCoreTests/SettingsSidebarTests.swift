import Testing
@testable import CraCore

@Suite struct SettingsSidebarTests {
    /// Search has no focusable title-bar button. Its window still owns ⌘F.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2522"))
    func commandFTogglesSearch() {
        func matches(_ letter: String, _ modifiers: KeyChord.Modifiers, typable: Bool = true) -> Bool {
            let press = KeyChord.Press(characters: letter, keyCode: 3, modifiers: modifiers.rawValue)
            return SettingsSearch.toggleShortcut.match(press, typable: { _ in typable }) != nil
        }
        #expect(matches("f", .command))
        #expect(matches("а", .command, typable: false))
        #expect(!matches("g", .command))
        for held: KeyChord.Modifiers in [[], .control, [.command, .shift], [.command, .option], [.command, .control]] {
            #expect(!matches("f", held))
        }
    }

    @Test func accountRowsUseTheSidebarTitle() {
        let row = SettingsEntry(tab: .sync, section: "", title: "Your data", detail: "", marked: true)
        #expect(row.trail() == SettingsTab.sync.sidebarTitle)
        #expect(SettingsSearch.results(for: "account", in: [row]) == [row])
        #expect(SettingsSearch.results(for: "sync", in: [row]) == [row])
        #expect(SettingsSearch.results(for: "cra", in: [row]) == [row])
    }
}
