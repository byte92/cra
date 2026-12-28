import CraCore
import Foundation
import Testing

struct MaxRemoteTests {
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
