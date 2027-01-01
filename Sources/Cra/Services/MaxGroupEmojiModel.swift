/// Resolve the model for each request. Configuration can change after the sidebar was created.
struct SelectedGroupEmoji: GroupEmojiModel {
    func emoji(titles: [String]) async -> String? {
        if MaxRemote.shared.isRemote {
            guard let client = MaxRemote.shared.client(for: .groupEmoji) else { return nil }
            return try? await MaxRemoteGroups.emoji(titles: titles, client: client)
        }
        if TidyTabsService.fakeModel { return await FakeGroupEmoji().emoji(titles: titles) }
        return await AppleIntelligenceGroupEmoji().emoji(titles: titles)
    }
}
