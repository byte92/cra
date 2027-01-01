@testable import CraCore
import Foundation
import Testing

struct MaxRemoteTidyTests {
    @Test func groupingUsesTheOriginalTabMappingAndLocalizedNames() throws {
        let tabs = (0..<2).map { TidyTabs.Tab(id: UUID(), title: "Tab \($0)", host: "example.org") }
        let request = try #require(TidyTabs.request(tabs: tabs, existingGroups: [], language: "Chinese"))
        #expect(MaxRemoteTidy.instructions(for: request).contains("in Chinese"))
        let good = #"{"assignments":[{"tab":1,"group":" 旅行 "},{"tab":0,"group":"旅行"}]}"#
        let answer = try MaxRemoteTidy.grouping(Data(good.utf8), for: request)
        #expect(answer.request.tabIDs == request.tabIDs)
        #expect(answer.request.plan(answer.proposals).newGroups == [.init(name: "旅行", tabs: [0, 1])])
        let invalid = [
            #"{"assignments":[{"tab":0,"group":"Travel"}]}"#,
            #"{"assignments":[{"tab":0,"group":"Travel"},{"tab":0,"group":"Duplicate"}]}"#,
            #"{"assignments":[{"tab":0,"group":"Travel"},{"tab":2,"group":"Outside"}]}"#,
            #"{"assignments":[{"tab":-1,"group":"Negative"},{"tab":1,"group":"Travel"}]}"#,
            #"{"assignments":[{"tab":0,"group":"  "},{"tab":1,"group":"Travel"}]}"#,
            #"{"assignments":[{"tab":0,"group":"A\nB"},{"tab":1,"group":"Travel"}]}"#,
            #"{"assignments":[{"tab":false,"group":"Travel"},{"tab":1,"group":"Travel"}]}"#,
            #"{"assignments":null}"#, "{"
        ]
        for raw in invalid {
            #expect(throws: (any Error).self) { try MaxRemoteTidy.grouping(Data(raw.utf8), for: request) }
        }
    }

    @Test func fallbackTitlesDoNotIncludePageTokensOrLocalPaths() {
        let url = "https://example.org/share?key=secret"
        #expect(MaxRemoteTidy.title(url, url: url) == "example.org")
        #expect(MaxRemoteTidy.title("My Article", url: url) == "My Article")
        #expect(MaxRemoteTidy.title("file:///tmp/private.html", url: "file:///tmp/private.html") == "")
    }

    @Test func rewrittenTitlesNeedBothCleanFields() throws {
        let raw = #"{"filtered":"  北京  天气 ","rewritten":"天气"}"#
        let answer = try MaxRemoteTidy.rewrittenTitle(Data(raw.utf8))
        #expect(answer.filtered == "北京 天气")
        #expect(answer.rewritten == "天气")
        for invalid in [#"{"filtered":"Title"}"#, #"{"filtered":"A","rewritten":4}"#,
                        #"{"filtered":"A","rewritten":"  "}"#, #"{"filtered":"A\u0000B","rewritten":"B"}"#,
                        #"{"filtered":"A","rewritten":"B"} trailing"#] {
            #expect(throws: (any Error).self) { try MaxRemoteTidy.rewrittenTitle(Data(invalid.utf8)) }
        }
    }
}
