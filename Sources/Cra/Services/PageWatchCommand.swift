import Foundation

/// Whether Notify Me's command and tab-menu row are offered for a page. One answer for every place that
/// lists it. The command bar and tab menu both require a usable local model or the Notify Me
/// remote grant. A private page or a page that can't be watched has no row.
@MainActor
enum PageWatchCommand {
    static let id = "notifyMe"

    static func offered(url: String?, incognito: Bool) -> Bool {
        guard PageWatchService.shared.isOn, let url else { return false }
        return PageWatchPolicy.refusal(url: url, incognito: incognito) == nil
    }
}
