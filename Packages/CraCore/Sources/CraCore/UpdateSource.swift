import Foundation

/// The Max build has its own signing key and just one feed. A saved Stable preference
/// or the development appcast override must never switch this copy to a different feed.
public enum UpdateSource: String, Sendable {
    case upstream = "crabrowser/cra"
    case max = "byte92/cra"

    public var supportsChannelSelection: Bool { self == .upstream }

    public func channel(stored: String?) -> UpdateChannel {
        supportsChannelSelection ? UpdateChannel(stored: stored) : .new
    }

    public var downloadURL: String { "https://github.com/\(rawValue)/releases/latest" }

    public func releaseNotesURL(from origin: SiteLinks.Origin) -> String {
        self == .max ? downloadURL : SiteLinks.tagged("https://crabrowser.app/release-notes", from: origin)
    }

    /// A Max version number can refer to a completely different release upstream.
    public func changelogURL(version: String) -> URL? {
        self == .upstream ? UpdateChangelog.url(version: version) : nil
    }

    /// Route the What's New link using the same address the browser will actually open.
    public func cardLink(for row: UpdatedCardRow) -> (url: String, routedSpace: (AppSettings) -> UUID?) {
        guard self == .max, row == .whatsNew else { return (row.url, row.routedSpace) }
        let url = releaseNotesURL(from: .whatsNew)
        return (url, { $0.space(forTypedURL: url) })
    }

    public func feedURL(channel: UpdateChannel, bundled: String?, override: String?) -> String? {
        switch self {
        case .upstream: return (override ?? bundled).map(channel.feedURL(from:))
        case .max: return bundled == downloadURL + "/download/appcast.xml" ? bundled : nil
        }
    }
}
