import AppKit
import Foundation

/// Live service calls, store and model parsing. Only the web page, image and model server are fixtures.
@main @MainActor
enum MaxRemoteHarness {
    static func check(_ condition: Bool, _ what: String) {
        if !condition {
            FileHandle.standardError.write(Data("FAIL: \(what)\n".utf8))
            exit(1)
        }
    }

    /// No real Keychain access. Hold the read until the same main queue that starts
    /// SoftwareUpdater has been able to run, then restore just the saved grant.
    static func checkRestore(_ profile: MaxRemoteProfile) async throws {
        let preferences = MaxRemotePreferences()
        let remote = MaxRemote.shared
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        func waitForRestore() async throws {
            for _ in 0..<500 where preferences.isRestoring {
                try await Task.sleep(for: .milliseconds(10))
            }
            check(!preferences.isRestoring, "Keychain read finished")
        }

        preferences.restore {
            guard !Thread.isMainThread else { throw MaxRemoteError.invalidConfiguration }
            started.signal()
            guard release.wait(timeout: .now() + 10) == .success else { throw MaxRemoteError.timedOut }
            var saved = profile
            saved.features = [.askOnPage]
            return saved
        }
        for _ in 0..<500 {
            if started.wait(timeout: .now()) == .success { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        check(preferences.isRestoring && remote.isRemote && remote.features.isEmpty,
              "waiting for Keychain access cannot route to either provider")
        preferences.restore { fatalError("duplicate prompt while waiting") }
        remote.onChange = { dispatchPrecondition(condition: .onQueue(.main)) }
        defer { remote.onChange = nil }
        DispatchQueue.main.async { release.signal() }
        try await waitForRestore()
        check(preferences.errorMessage == nil && remote.features == [.askOnPage] && remote.client(for: .askOnPage) != nil,
              "authorization resumes exactly the saved features")

        preferences.restore { throw MaxRemoteError.invalidConfiguration }
        try await waitForRestore()
        check(preferences.restoreState == .failed && preferences.errorMessage != nil && remote.features.isEmpty,
              "denial disables remote requests and offers retry")
        preferences.restore { MaxRemoteProfile() }
        try await waitForRestore()
        check(!remote.isRemote && preferences.restoreState == .idle && preferences.errorMessage == nil,
              "no saved endpoint selects the local model and clears the error")
    }

    static func main() async throws {
        guard let port = CommandLine.arguments.last.flatMap(UInt16.init), port != 0 else { exit(2) }
        let profile = try MaxRemoteProfile().editing(baseURL: "http://127.0.0.1:\(port)/v1", model: "fixture",
                                                      newKey: "test-only", clearKey: false)
        try await checkRestore(profile)
        let client = try profile.makeClient()
        let clock = ManualScheduler()
        let store = SidebarStore(clock: clock)
        let sid = store.spaces.keys.first!
        let address = "https://example.test/hidden-route?token=hidden-id#hidden-fragment"
        let remote = MaxRemote.shared
        let tabs = TidyTabsService.shared
        let browser = BrowserManager()
        store.settings.askOnPage = true
        store.settings.tidyTabs = true
        store.settings.tidyTabTitles = true
        store.settings.fiveSecondPreviews = true
        let ask = AskOnPageService(browsers: browser, settingsStore: store, enabled: { store.settings.askOnPage }, clock: clock)
        let preview = LinkSummaryService(fetch: { request in
            .init(html: "<html><head><title>Opening hours</title></head><body>"
                  + String(repeating: "The observatory is open every day from 09:30 until 18:00. ", count: 25)
                  + "</body></html>", url: request.link)
        }, image: { _ in nil })
        let request = LinkSummaryRequest(link: URL(string: address)!, profilePath: nil, httpsOnly: true,
                                         searchQuery: "hidden-search", language: "English")
        for index in 0..<6 {
            let url = address + "\(index)"
            store.createTab(url: url, title: index == 0 ? url : "Project tab \(index)", in: sid, select: false)
        }
        check(!tabs.currentModelAvailable && !tabs.offers(sid, store: store), "Apple model disabled")
        remote.configure(client: client, isRemote: true, features: [])
        check(!ask.ask("No permission?", language: "English") && browser.pending == nil, "no page access without a grant")
        check(tabs.tidy(sid, store: store) == nil && !preview.isAvailable, "no requests without grants")
        check(!ResponsiveTitles.available(incognito: false, local: true), "a remote route cannot fall back to Apple")
        let unapproved = await ResponsiveTitles.ask(title: "A title that must never leave the Mac", characters: 16)
        check(unapproved == nil, "no title request without its grant")
        let before = remote.revision
        var watchChanges = 0
        store.notifyMeChanged = { enabled in
            check(enabled && remote.allows(.notifyMe), "background checks start only after the grant is saved")
            watchChanges += 1
        }
        if let updated = profile.settingAll(true, in: store.settings, save: { next in
            remote.configure(client: client, isRemote: next.isRemote, features: next.features)
            return true
        }) { store.settings = updated }
        check(remote.revision == before + 1 && watchChanges == 1, "one bulk action, one route change and one watch transition")
        check(MaxRemoteFeature.allCases.allSatisfy { remote.allows($0) && store.settings[keyPath: $0.setting] },
              "the bulk action enables every remote feature in the live store")
        check(tabs.offers(sid, store: store) && !tabs.currentModelAvailable, "independent of Apple Intelligence")
        let task = tabs.tidy(sid, store: store)
        await task?.value
        clock.advance(by: TidyTabs.minimumRun)
        let groups = store.tabGroups(in: sid)
        check(Set(groups.compactMap(\.title)) == ["Research", "Projects"] && groups.allSatisfy { $0.children.count == 3 },
              "Tidy Tabs applied validated groups")
        check(store.integrityProblems().isEmpty, "sidebar remains valid")

        let id = store.createTab(url: address, title: "Swift structured concurrency documentation", in: sid, select: false).id
        let titles = TidyTitlesService()
        store.tabPinned = { [weak store] id in
            if let store { titles.tabPinned(id, store: store) }
        }
        store.pinTab(id)
        for _ in 0..<500 where store.item(id)?.title == nil {
            try await Task.sleep(for: .milliseconds(10))
            clock.advance(by: 0.1)
        }
        check(store.item(id)?.title == "Concurrency", "Tidy Tab Titles renamed the pinned tab after a compact retry")

        check(ask.ask("When does it open?", language: "English"), "Ask on Page can read the fixture")
        browser.reply(.init(url: address, title: "Observatory", text: "The observatory opens at 09:30. It closes at 18:00."))
        for _ in 0..<500 where ask.isLoading {
            try await Task.sleep(for: .milliseconds(10))
            clock.advance(by: 0.02)
        }
        let answer = ask.messages.first?.answer
        check(answer?.text == "It opens at 09:30." && answer?.hasVerifiedQuote == true, "Ask on Page verified the streamed citation")

        let pages = [
            OruSplitPrompt.Source(number: 1, page: .init(url: address, title: "hidden-first", text: "The library opens at 08:00.")),
            OruSplitPrompt.Source(number: 3, page: .init(url: address, title: "hidden-third", text: "The museum opens at 10:00."))
        ]
        guard let comparison = try await OruSplitPrompt.fit(pages, question: "Which opens earlier?", language: "English",
            inputLimit: 3072, countTokens: MaxRemotePage.estimatedTokens, estimated: true) else { fatalError("missing comparison") }
        var updates: [String] = []
        let compared = try await AskOnPageService.generateAnswer(comparison) { updates.append($0.answer ?? "") }
        check(updates.count >= 2 && compared.answer == "The library [1] opens two hours before the museum [3].",
              "Split View streamed a comparison with the original page numbers")

        var cards: [LinkSummaryService.Card] = []
        await preview.load(request) { cards.append($0) }
        check(cards.last?.finished == true && cards.last?.result?.quickSummary == "Daily observatory opening hours",
              "5-Second Previews rendered a summary")
        check(cards.contains { !$0.finished && $0.result != nil }, "preview included a partial update")
        check(preview.cached(request) != nil, "completed preview cached")
        check(!ResponsiveTitles.available(incognito: true, local: true), "private titles are excluded")
        check(ResponsiveTitles.available(incognito: false, local: false), "sidebar can shorten without an Apple model")
        let row = NSObject()
        let font = NSFont.systemFont(ofSize: 13)
        let service = ResponsiveTitles.shared
        remote.onChange = { service.configurationChanged() }
        defer { remote.onChange = nil }
        let original = "Field guide to the northern sky and the best times to observe the planets"
        var label = original
        func show(_ title: String, page: String = address) {
            label = service.title(for: title, page: page, width: 148, font: font, row: row) { label = $0 }
        }
        show(original, page: "file:///hidden-document")
        check(service.measuredWidth(of: row) == nil, "no upload of a local document title")
        let hidden = await ResponsiveTitles.ask(title: address, characters: 24)
        check(hidden == nil, "a URL masquerading as a title is dropped")
        show(original)
        for _ in 0..<500 where label == original { try await Task.sleep(for: .milliseconds(10)) }
        check(label == "Northern sky", "the actual row gets a short, measured title")
        remote.configure(client: client, isRemote: true, features: [.responsiveTabTitles])
        show(original)
        check(label == "Northern sky", "unrelated switches do not cause another paid request")
        let bad = await ResponsiveTitles.ask(title: "Unusable model result example", characters: 18)
        check(bad == nil, "reject an invalid title field")
        remote.configure(client: client, isRemote: true, features: [])
        check(label == original && service.measuredWidth(of: row) == nil, "revocation restores the original and clears the queue")
        remote.configure(client: nil, isRemote: false, features: [])
        ask.refresh()
        check(preview.cached(request) == nil && ask.messages.isEmpty, "switching providers clears cached results and history")
    }
}
