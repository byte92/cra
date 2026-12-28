import Foundation

/// Group prompts reuse the sidebar's limits. Only group naming gets site hosts.
public enum MaxRemoteGroups {
    public static func name(tabs: [LinkGroupNames.Tab], language: String, client: MaxRemoteClient) async throws -> String? {
        let safe = tabs.lazy.filter(LinkGroupNames.hasTitle).compactMap { tab -> LinkGroupNames.Tab? in
            guard let text = MaxRemotePage.shortTitleInput(tab.title) else { return nil }
            let origin = MaxRemotePage.origin(tab.url)
            guard !origin.isEmpty else { return nil }
            return .init(title: text, url: origin)
        }.prefix(LinkGroupNames.maximumTabs)
        let input = Array(safe)
        guard input.count >= 2 else { return nil }
        let result = try await MaxRemoteJSON.field("name", instructions: LinkGroupNames.instructions(language: language),
                                                   prompt: LinkGroupNames.prompt(tabs: input), client: client)
        return result.flatMap(LinkGroupNames.name)
    }

    public static func emoji(titles: [String], client: MaxRemoteClient) async throws -> String? {
        let safe = titles.prefix(GroupAutoColor.maximumTitles).compactMap(MaxRemotePage.shortTitleInput)
        guard !safe.isEmpty else { return nil }
        let result = try await MaxRemoteJSON.field("emoji", instructions: GroupEmoji.instructions,
                                                   prompt: GroupEmoji.prompt(titles: safe), client: client)
        return result.flatMap(GroupEmoji.emoji(in:))
    }

    public static func color(titles: [String], candidates: [GroupColor], client: MaxRemoteClient) async throws -> String? {
        let safe = titles.prefix(GroupAutoColor.maximumTitles).compactMap(MaxRemotePage.shortTitleInput)
        guard !safe.isEmpty, GroupAutoColor.asksModel(candidates) else { return nil }
        let result = try await MaxRemoteJSON.field("color", instructions: GroupAutoColor.instructions,
                                                   prompt: GroupAutoColor.prompt(titles: safe, candidates: candidates), client: client)
        return GroupAutoColor.usable(result, in: candidates)?.rawValue
    }
}
