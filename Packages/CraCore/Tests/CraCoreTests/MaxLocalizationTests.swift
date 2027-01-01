import Foundation
import Testing
@testable import CraCore

@Suite struct MaxLocalizationTests {
    @Test func packagedNameOnlyChangesStaticTemplates() throws {
        let root = try L10nTests.folder([
            "en.lproj/Oru.strings": "\"Cra\" = \"Oru\";\n\"About Cra\" = \"About Oru\";\n",
            "zh-Hans.lproj/Localizable.strings": "\"About Cra\" = \"关于 Cra\";\n",
            "zh-Hans.lproj/Oru.strings": "\"About Cra\" = \"关于 Oru\";\n\"Cra %@\" = \"Oru %@\";\n"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let english = L10nCatalog.load(language: "en", from: root)
        #expect(english.lookup("About Cra") == "About Oru")
        #expect(english.lookup("Crash reports") == "Crash reports")
        L10n.using(english) {
            #expect(CraVersion.line(short: "1.0", build: "23", engine: "") == "Oru 1.0 (23)")
        }
        let chinese = L10nCatalog.load(language: "zh-Hans", from: root)
        #expect(chinese.lookup("About Cra") == "关于 Oru")
        let title = "Cra"
        #expect(chinese.text("Cra \(title)") == "Oru Cra")
        #expect(L10nCatalog.load(language: "fr", from: root).lookup("About Cra") == "About Cra")
    }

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
