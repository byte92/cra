import AppKit
import CraEngine

/// Identifies the exact document offered in the picker. A same-URL reload also needs new consent.
struct OruSplitPage: Identifiable {
    let number: Int
    let context: AskOnPageContext
    let title: String
    let origin: String

    var id: UUID { context.tabID }
}

extension MainWindowController {
    func oruSplitContext(_ id: UUID) -> AskOnPageContext? {
        guard let browsers, browsers.visibleTabIDs.contains(id), shell.paneIDs.contains(id),
              shell.contentFullscreenTabID == nil, store.isInSpace(id, focusedSpaceID),
              !store.isLocked(space: focusedSpaceID), !store.isIncognito(item: id),
              let rt = browsers.runtime(for: id), !rt.discarded,
              rt.browser.isCreated, !rt.browser.isClosed, !rt.browser.isLoading, !rt.browser.isIncognito,
              rt.browser.profilePath == store.profilePath(item: id),
              AskOnPagePolicy.supportsURL(URL(string: rt.browser.currentURL)) else { return nil }
        return AskOnPageContext(tabID: id, spaceID: focusedSpaceID, runtime: ObjectIdentifier(rt),
                                navigationRevision: rt.navigationRevision, focusRevision: browsers.askOnPageFocusRevision,
                                url: rt.browser.currentURL, profilePath: rt.browser.profilePath, incognito: false)
    }

    func oruSplitPages(_ pane: UUID) -> [OruSplitPage] {
        guard let split = store.splitContaining(pane), let anchor = oruSplitContext(pane) else { return [] }
        return shell.dropLayout.ids.enumerated().compactMap { index, id in
            guard split.children.contains(id), let context = oruSplitContext(id),
                  context.profilePath == anchor.profilePath else { return nil }
            let origin = MaxRemotePage.origin(context.url)
            guard !origin.isEmpty else { return nil }
            return OruSplitPage(number: index + 1, context: context,
                                title: store.item(id)?.displayTitle ?? origin, origin: origin)
        }
    }

    /// Only called after Send. Check authorization again when the bridge acquires its isolated
    /// world, then require an HTML response from the exact authorized URL and navigation.
    func readOruSplitPage(_ page: OruSplitPage, authorized: @escaping @MainActor () -> Bool,
                          completion: @escaping (AskOnPagePrompt.Page?) -> Void) {
        guard let browser = browsers.runtime(for: page.id)?.browser, authorized() else { completion(nil); return }
        browser.evaluate(inIsolatedWorld: PageScript.world,
                         params: BrowserManager.quoteEvaluation(AskOnPageContent.script),
                         ifCurrent: { MainActor.assumeIsolated { authorized() } }) { result, error in
            DispatchQueue.main.async {
                guard error == nil, authorized() else { completion(nil); return }
                completion(AskOnPageContent.page(evaluation: result, expectedURL: page.context.url))
            }
        }
    }
}
