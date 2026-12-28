import CraCore
import Foundation
import Testing

struct MaxRemoteActionsTests {
    @Test func plannerChecksSchemaBeforeApplyingSearchIntent() throws {
        func plan(_ query: String, count: Int = 1, searches: Int = 1, format: String = "folder") throws -> InstantLinks.Plan? {
            let entry: [String: Any] = ["query": query, "count": count]
            let data = try JSONSerialization.data(withJSONObject: [
                "title": "Music", "format": format, "searches": Array(repeating: entry, count: searches)
            ])
            return InstantLinks.remotePlan(data, phrase: "music on youtube")
        }
        let valid = try plan("music site:youtube.com", count: 7)
        #expect(valid?.format == .tab)
        #expect(valid?.searches == [.init(query: "music site:youtube.com", count: 1)])
        #expect(try plan("music", count: 0) == nil)
        #expect(try plan("music", count: 11) == nil)
        #expect(try plan("music", searches: 5) == nil)
        #expect(try plan("music", searches: 0) == nil)
        #expect(try plan("music", format: "unknown") == nil)
        #expect(try plan("music site:other.test") == nil)
        #expect(try plan("music https://other.test") == nil)
        #expect(try plan("music\ninjection") == nil)
        #expect(try plan("music " + String(repeating: "a", count: 1024)) == nil)
        #expect(try plan("unrelated")?.searches == [.init(query: "music on youtube", count: 1)])
    }

    @Test func downloadsOnlySendBoundedMetadata() {
        let url = "https://user:secret@example.test/hidden?token=hidden"
        let source = TidyDownloads.Source(tab: TabData(url: url, title: url))
        let input = TidyDownloads.Request(file: "/Users/hidden/report.pdf", source: source, downloadURL: url,
                                          language: "English", remote: true)
        #expect(input.file == "report.pdf")
        #expect(input.sourceTitle.isEmpty && input.sourceDomain == "example.test")
        #expect(!TidyDownloads.prompt(input).contains("hidden"))
        for address in ["file:///private/hidden", "data:text/plain,hidden", "blob:hidden", "not a valid address"] {
            let local = TidyDownloads.Request(file: "report.pdf", downloadURL: address, language: "English", remote: true)
            #expect(local.sourceDomain.isEmpty)
        }
    }

    @Test func fileProposalsRejectPathsAndCannotChangeExtension() throws {
        func decode(_ value: String) throws -> String? {
            TidyDownloads.remoteName(try JSONEncoder().encode(["newName": value]))
        }
        for bad in ["", ".secret", "../escape", "/tmp/escape", "a\\b", "foo:bar", "first\nsecond", "a\u{0}b",
                    "report\u{202e}exe", String(repeating: "x", count: 256)] {
            #expect(try decode(bad) == nil)
        }
        let good = try #require(try decode("Annual review.txt"))
        #expect(TidyDownloads.clean(good, original: "source.PDF", remote: true) == "Annual review.PDF")
        #expect(TidyDownloads.clean("report.pdf.txt", original: "download", remote: true) == nil)
        #expect(TidyDownloads.clean("Report", original: "download", remote: true) == "Report")
    }
}
