import CraCore
import Foundation
import Testing

struct MaxRemoteTests {
    @Test func sharedMasterUsesTheVisibleSwitchesForEachMode() throws {
        let apple = MaxRemoteProfile()
        var remote = try apple.editing(baseURL: "https://example.test", model: "fixture", newKey: "", clearKey: false)
        var settings = AppSettings()
        for item in MaxRemoteFeature.allCases { settings[keyPath: item.setting] = true }
        settings.chatGPTInCommandBar = true

        func title(_ profile: MaxRemoteProfile) -> String {
            MaxMasterSwitch.title(MaxMasterSwitch.features(in: settings, profile: profile))
        }
        #expect(title(apple) == "Turn Off Max")
        #expect(title(remote) == "Turn On Max", "synced switches do not authorize a new endpoint")
        remote.features = [.askOnPage]
        #expect(title(remote) == "Turn On All")
        remote.features = Set(MaxRemoteFeature.allCases)
        settings.chatGPTInCommandBar = false
        #expect(title(remote) == "Turn Off Max", "the independent shortcut cannot block turning the endpoint off")
        #expect(title(apple) == "Turn On All")
        settings.notifyMe = false
        #expect(title(remote) == "Turn On All", "a missing switch counts even if the grant is present")
    }

    @Test func bulkGrantsAndSwitchesStayTogether() throws {
        func count(_ profile: MaxRemoteProfile, _ settings: AppSettings) -> Int {
            MaxMasterSwitch.features(in: settings, profile: profile).filter { $0 }.count
        }
        var profile = try MaxRemoteProfile().editing(baseURL: "https://example.test", model: "fixture",
                                                      newKey: "test-only", clearKey: false)
        var settings = AppSettings()
        settings.chatGPTInCommandBar = true
        settings.askOnPage = true
        settings.notifyMe = false
        settings.folderCards = false
        settings.groupCommandClickedLinks = false
        profile.features = [.askOnPage, .notifyMe]
        #expect(count(profile, settings) == 1)

        var writes: [MaxRemoteProfile] = []
        func save(_ value: MaxRemoteProfile) -> Bool { writes.append(value); return true }
        let on = try #require(profile.settingAll(true, in: settings, save: save))
        #expect(writes.count == 1)
        let active = try #require(writes.first)
        #expect(active.features == Set(MaxRemoteFeature.allCases))
        #expect(count(active, on) == 11)
        #expect(on.askOnPage && on.tidyTabs && on.tidyTabTitles && on.fiveSecondPreviews && on.instantLinks)
        #expect(on.responsiveTabTitles && on.tidyDownloads && on.tidyGroupNames && on.groupEmoji && on.groupAutoColor && on.notifyMe)
        #expect(on.chatGPTInCommandBar && !on.folderCards && !on.groupCommandClickedLinks)

        var synced = on
        synced.groupEmoji = false
        #expect(count(active, synced) == 10)
        #expect(active.settingAll(true, in: synced, save: save) == on)
        #expect(writes.count == 1, "restoring a synced switch does not restart every service")
        let off = try #require(active.settingAll(false, in: on, save: save))
        #expect(writes.count == 2)
        let saved = try #require(writes.last)
        #expect(saved.isRemote && saved.features.isEmpty && saved.apiKey == profile.apiKey)
        #expect(saved.baseURL == profile.baseURL && saved.model == profile.model)
        #expect(count(active, off) == 0)
        #expect(off.chatGPTInCommandBar && !off.folderCards && !off.groupCommandClickedLinks)
        #expect(count(saved, on) == 0, "ordinary synced preferences alone cannot grant access")
    }

    @Test func bulkActionNeedsARemoteProfileAndSuccessfulSave() throws {
        var attempts = 0
        func reject(_: MaxRemoteProfile) -> Bool { attempts += 1; return false }
        let local = MaxRemoteProfile()
        let settings = AppSettings()
        #expect(local.settingAll(true, in: settings, save: reject) == nil)
        #expect(attempts == 0)
        let remote = try local.editing(baseURL: "https://example.test", model: "fixture", newKey: "", clearKey: false)
        #expect(remote.settingAll(true, in: settings, save: reject) == nil)
        #expect(attempts == 1 && remote.features.isEmpty)
        let on = try #require(remote.settingAll(true, in: settings) { _ in true })
        #expect(!on.chatGPTInCommandBar)
    }

    @Test @MainActor func upgradingKeepsOnlyExistingGrants() throws {
        let json = """
        {"baseURL":"https://example.test/v1","model":"test","apiKey":"fixture","isRemote":true,
         "features":["askOnPage","tidyTabs","tidyTabTitles","fiveSecondPreviews"]}
        """
        let profile = try JSONDecoder().decode(MaxRemoteProfile.self, from: Data(json.utf8))
        #expect(profile.features == [.askOnPage, .tidyTabs, .tidyTabTitles, .fiveSecondPreviews])
        let added: Set<MaxRemoteFeature> = [.instantLinks, .responsiveTabTitles, .tidyDownloads,
                                            .tidyGroupNames, .groupEmoji, .groupAutoColor, .notifyMe]
        #expect(Set(MaxRemoteFeature.allCases).subtracting(profile.features) == added)
        let router = MaxRemote()
        let client = try profile.makeClient()
        router.configure(client: client, isRemote: true, features: profile.features)
        for feature in added { #expect(router.client(for: feature) == nil) }
        var upgraded = profile
        upgraded.features.formUnion(added)
        let saved = try JSONEncoder().encode(upgraded)
        let restored = try JSONDecoder().decode(MaxRemoteProfile.self, from: saved)
        #expect(restored.features == Set(MaxRemoteFeature.allCases))
        struct OldProfile: Decodable {
            enum Feature: String, Decodable { case askOnPage, tidyTabs, tidyTabTitles, fiveSecondPreviews }
            var apiKey: String
            var features: Set<Feature>
        }
        let old = try JSONDecoder().decode(OldProfile.self, from: saved)
        #expect(old.apiKey == profile.apiKey && old.features.count == 4)
        let changed = try restored.editing(baseURL: profile.baseURL, model: "other", newKey: "", clearKey: false)
        #expect(changed.features.isEmpty)
        router.configure(client: client, isRemote: true, features: [.responsiveTabTitles])
        let revision = router.revision(for: .responsiveTabTitles)
        router.configure(client: try profile.makeClient(), isRemote: true, features: [.responsiveTabTitles, .notifyMe])
        #expect(router.revision(for: .responsiveTabTitles) == revision)
        #expect(router.revision(for: .notifyMe) > revision)
        router.configure(client: client, isRemote: true, features: [])
        #expect(router.revision(for: .responsiveTabTitles) > revision)
    }

    @Test func editingAndRestoringGrants() throws {
        let blank = MaxRemoteProfile()
        #expect(!blank.isRemote && blank.features.isEmpty)
        var profile = try blank.editing(baseURL: " https://example.test/v1 ", model: " model-a ", newKey: "fixture", clearKey: false)
        #expect(profile.features.isEmpty && profile.isRemote)
        profile.features = [.askOnPage, .tidyTabs]
        let restored = try JSONDecoder().decode(MaxRemoteProfile.self, from: JSONEncoder().encode(profile))
        #expect(restored == profile)
        let same = try restored.editing(baseURL: restored.baseURL, model: "model-a", newKey: "", clearKey: false)
        #expect(same == profile)
        let other = try profile.editing(baseURL: "https://other.example/v1", model: "model-a", newKey: "", clearKey: false)
        #expect(other.apiKey.isEmpty && other.features.isEmpty)
        let changed = try profile.editing(baseURL: profile.baseURL, model: "model-b", newKey: "", clearKey: false)
        #expect(changed.apiKey == "fixture" && changed.features.isEmpty)
        let replaced = try profile.editing(baseURL: profile.baseURL, model: "model-a", newKey: "new", clearKey: false)
        #expect(replaced.apiKey == "new" && replaced.features.isEmpty)
        let cleared = try profile.editing(baseURL: profile.baseURL, model: "model-a", newKey: "", clearKey: true)
        #expect(cleared.apiKey.isEmpty && cleared.features.isEmpty)
        #expect(throws: MaxRemoteError.invalidConfiguration) {
            try profile.editing(baseURL: "http://unsafe.test", model: "model-a", newKey: "", clearKey: false)
        }
    }

    @Test @MainActor func configurationChangesRevokeTheOldClient() throws {
        let router = MaxRemote()
        var events: [UInt64] = []
        router.onChange = { events.append(router.revision) }
        defer { router.onChange = nil }
        let client = try MaxRemoteClient(baseURL: "https://example.test", model: "fixture", apiKey: "")
        router.configure(client: client, isRemote: true, features: [.askOnPage])
        #expect(router.client(for: .askOnPage) != nil)
        for f in MaxRemoteFeature.allCases where f != .askOnPage { #expect(router.client(for: f) == nil) }
        router.configure(client: nil, isRemote: true, features: [.askOnPage])
        #expect(router.isRemote && !router.allows(.askOnPage))
        router.configure(client: client, isRemote: false, features: Set(MaxRemoteFeature.allCases))
        #expect(!router.isRemote && router.features.isEmpty && router.client(for: .askOnPage) == nil)
        #expect(events == [1, 2, 3])
    }
}
