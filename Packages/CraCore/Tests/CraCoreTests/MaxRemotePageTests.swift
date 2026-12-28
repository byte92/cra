import CraCore
import Foundation
import Testing

struct MaxRemotePageTests {
    @Test func strictObjectsSkipReasoningAndOnlyClosePartialSnapshots() throws {
        let answer = #"{"answer":"晴天","excerpts":[]}"#
        let wrapped = "<think>{\"answer\":\"hidden\"}</think>\n```json\n" + answer + "\n```"
        #expect(MaxRemoteJSON.object(wrapped) == Data(answer.utf8))
        #expect(MaxRemoteJSON.object("<think>" + answer) == nil)
        #expect(MaxRemoteJSON.object("some prose " + answer) == nil)
        #expect(MaxRemotePage.draft(wrapped, form: .quoted)?.answer == "晴天")
        #expect(MaxRemotePage.draft("<think>still thinking", form: .plain, partial: true) == nil)
        #expect(MaxRemotePage.draft("<think>hidden</think>Plain text", form: .plain)?.answer == "Plain text")
        let chunk = #"{"excerpts":["It opens at 10."],"answer":"中文 \uD83D\uDE00 \"quoted\" } ]"#
        let draft = try #require(MaxRemotePage.draft(chunk, form: .quoted, partial: true))
        #expect(draft.answer == "中文 😀 \"quoted\" } ]")
        #expect(draft.excerpts == ["It opens at 10."])
        #expect(MaxRemotePage.draft(chunk, form: .quoted) == nil)
        #expect(MaxRemotePage.draft(chunk + "\\", form: .quoted, partial: true) == nil)
        #expect(MaxRemotePage.draft(#"{"excerpts":["not an answer"]}"#, form: .quoted) == nil)
        #expect(MaxRemotePage.draft(#"{"answer":42}"#, form: .quoted) == nil)
    }

    @Test func summaryAndPreviewCards() throws {
        let summary = #"{"points":["One","Two"#
        #expect(MaxRemotePage.draft(summary, form: .summary, partial: true)?.answer == "• One\n• Two")
        #expect(MaxRemotePage.draft(summary, form: .summary) == nil)
        #expect(MaxRemotePage.draft(#"{"points":["One","Two","one"]}"#, form: .summary)?.answer == "• One\n• Two")
        #expect(MaxRemotePage.draft(#"{"points":[]}"#, form: .summary) == nil)
        let preview = #"{"blocked":false,"quickSummary":"Cafe","details":[{"label":"Price","icon":"tag","info":"$19"#
        #expect(MaxRemotePage.preview(preview, partial: true)?.details.first?.info == "$19")
        #expect(MaxRemotePage.preview(preview) == nil)
        let complete = preview + #""},{"label":"Location","icon":"map","info":"Market Square"}]}"#
        let card = try #require(MaxRemotePage.preview(complete))
        #expect(card.details.count == 2)
        #expect(card.quickSummary == "Cafe")
        #expect(MaxRemotePage.preview(#"{"blocked":true,"details":[]}"#)?.blocked == true)
        #expect(MaxRemotePage.preview(#"{"blocked":false,"details":[]}"#) == nil)
    }

    @Test func pageMetadataAndContext() async throws {
        let page = AskOnPagePrompt.Page(url: "https://user:secret@docs.example.com/path?sid=private#fragment",
                                        title: "Observatory", text: "It opens at 10.", wasTruncated: true)
        let safe = MaxRemotePage.page(page)
        #expect(safe.url == "https://docs.example.com")
        #expect(safe.wasTruncated)
        #expect(MaxRemotePage.origin("file:///Users/private") == "")
        var history = AskOnPage.History()
        history.append(.init(question: "When?", answer: "10."))
        let fitted = try #require(await AskOnPagePrompt.fit(page: safe, question: "On Sundays?", history: history,
                                                           language: "English", currentDate: "Today"))
        #expect(fitted.turns == history.turns)
        #expect(!fitted.prompt.contains("private"))
        #expect(MaxRemotePage.instructions(for: fitted).contains("JSON"))
        let raw = #"{"answer":"At 10.","excerpts":["It opens at 10."],"keyAnswer":"10"}"#
        let draft = try #require(MaxRemotePage.draft(raw, form: fitted.form))
        #expect(AskOnPage.completeAnswer(draft, source: fitted.source)?.hasVerifiedQuote == true)
    }
}
