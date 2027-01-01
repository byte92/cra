import Foundation
import Testing
@testable import CraCore

@Suite struct MaxLocalizationTests {
    @Test func maxAddsKeysWithoutOverridingUpstreamTranslations() throws {
        let root = try L10nTests.folder([
            "fr.lproj/Localizable.strings": "\"Open\" = \"Ouvrir\";\n",
            "fr.lproj/Max.strings": "\"Open\" = \"Autre\";\n\"Search Results\" = \"Résultats\";\n"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = L10nCatalog.load(language: "fr", from: root)
        #expect(catalog.lookup("Open") == "Ouvrir")
        #expect(catalog.lookup("Search Results") == "Résultats")
        #expect(catalog.lookup("Other") == "Other")
        #expect(catalog.rejected.isEmpty)
    }
}
