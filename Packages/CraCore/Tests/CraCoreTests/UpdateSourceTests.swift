import CraCore
import Foundation
import Testing

struct UpdateSourceTests {
    private let feed = "https://github.com/VictorKildahl/cra/releases/latest/download/appcast.xml"
    private let intel = "https://github.com/VictorKildahl/cra/releases/latest/download/appcast-intel.xml"

    @Test func maxUsesOnlyItsOwnFeedAndReleasePage() {
        let page = "https://github.com/byte92/cra/releases/latest"
        let expected = page + "/download/appcast.xml"
        let source = UpdateSource.max
        #expect(!source.supportsChannelSelection)
        #expect(source.channel(stored: "stable") == .new)
        #expect(source.changelogURL(version: "1.0.14") == nil)
        #expect(source.downloadURL == page)
        #expect(source.releaseNotesURL(from: .whatsNew) == page)
        #expect(source.releaseNotesURL(from: .helpMenu) == page)
        for channel in UpdateChannel.allCases {
            #expect(source.feedURL(channel: channel, bundled: expected, override: feed) == expected)
            #expect(source.feedURL(channel: channel, bundled: nil, override: expected) == nil)
            for other in [feed, intel, page + "/download/appcast-stable.xml", page + "/download/appcast-intel.xml"] {
                #expect(source.feedURL(channel: channel, bundled: other, override: nil) == nil)
            }
        }
    }

    @Test func regularBuildsKeepTheExistingFeedRules() {
        let source = UpdateSource.upstream
        #expect(source.supportsChannelSelection)
        #expect(source.channel(stored: "stable") == .stable)
        #expect(source.changelogURL(version: "1.0.14") == UpdateChangelog.url(version: "1.0.14"))
        #expect(source.downloadURL == "https://github.com/crabrowser/cra/releases/latest")
        #expect(source.releaseNotesURL(from: .whatsNew) == UpdatedCardRow.whatsNew.url)
        #expect(source.feedURL(channel: .new, bundled: nil, override: nil) == nil)
        #expect(source.feedURL(channel: .new, bundled: intel, override: nil) == intel)
        #expect(source.feedURL(channel: .stable, bundled: intel, override: feed) == UpdateChannel.stable.feedURL(from: feed))
    }

    @Test func cardFollowsTheRouteForItsOwnReleasePage() {
        var settings = AppSettings()
        let official = UUID(), fork = UUID()
        settings.linkRoutes = [LinkRoute(text: "crabrowser.app/release-notes", destination: .space(official)),
                               LinkRoute(text: "github.com/byte92/cra", destination: .space(fork))]
        let link = UpdateSource.max.cardLink(for: .whatsNew)
        #expect(link.url == UpdateSource.max.downloadURL)
        #expect(link.routedSpace(settings) == fork)
        #expect(UpdateSource.upstream.cardLink(for: .whatsNew).routedSpace(settings) == official)
        for row in [UpdatedCardRow.star, .sponsor] {
            #expect(UpdateSource.max.cardLink(for: row).url == row.url)
        }
    }
}
