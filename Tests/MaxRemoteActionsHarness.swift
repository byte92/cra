import Foundation

@main @MainActor
enum MaxRemoteActionsHarness {
    static func main() async throws {
        guard let port = CommandLine.arguments.last.flatMap(UInt16.init), port != 0 else { exit(2) }
        let client = try MaxRemoteClient(baseURL: "http://127.0.0.1:\(port)/v1", model: "fixture", apiKey: "test-only")
        let store = SidebarStore(clock: ManualScheduler())
        let sid = store.spaces.keys.first!
        let window = store.activeWindowID
        let incognito = store.addIncognitoWindow(frame: nil)
        let remote = MaxRemote.shared
        let downloads = TidyDownloadsService.shared
        let links = InstantLinksService.shared
        remote.onChange = { links.cancelAll(); downloads.cancelAll() }
        let host = InstantLinksService.Host(windowID: window, load: { _ in })
        let engine = ChromiumSearchEngine(name: "Fixture", keyword: "fixture", url: "https://search.invalid/?q={searchTerms}")
        let fileRoot = FileManager.default.temporaryDirectory.appendingPathComponent("hidden-folder-\(UUID())")
        try FileManager.default.createDirectory(at: fileRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fileRoot) }
        let path = fileRoot.appendingPathComponent("report_456.PDF").path
        let address = "https://source.test/hidden-route?token=hidden-id#hidden-fragment"
        let contents = Data("hidden-binary".utf8)
        try contents.write(to: URL(fileURLWithPath: path))
        let history = DownloadHistory.shared.add(path: path)
        var renamed: String?
        func finish(_ owner: UUID) -> Task<Void, Never>? {
            downloads.finished(7, path: path, downloadURL: address, window: owner, store: store,
                               ownerEligible: { true }) { renamed = $0 }
        }
        func search(_ phrase: String) async throws {
            links.run(phrase: phrase, space: sid, engine: engine, store: store, host: host)
            for _ in 0..<500 where !links.pending.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            precondition(links.pending.isEmpty)
        }

        precondition(!TidyTabsService.shared.modelAvailable)
        store.settings.tidyDownloads = true
        store.settings.instantLinks = true
        remote.configure(client: client, isRemote: true, features: [])
        precondition(finish(window) == nil && !links.isAvailable(store, space: sid))
        links.run(phrase: "hidden-denied", space: sid, engine: engine, store: store, host: host)
        precondition(links.pending.isEmpty)
        remote.configure(client: client, isRemote: true, features: [.instantLinks, .tidyDownloads])
        precondition(finish(incognito.id) == nil && !links.isAvailable(store, space: incognito.focusedSpaceID))
        links.run(phrase: "hidden-incognito", space: incognito.focusedSpaceID!, engine: engine, store: store,
                  host: .init(windowID: incognito.id, load: { _ in }))
        precondition(links.pending.isEmpty)
        store.settings.instantLinks = false
        store.settings.tidyDownloads = false
        precondition(finish(window) == nil && !links.isAvailable(store, space: sid))
        store.settings.instantLinks = true
        store.settings.tidyDownloads = true

        links.prewarm(store)
        links.run(phrase: "hidden-cancel", space: sid, engine: engine, store: store, host: host)
        let cancelled = finish(window)
        remote.configure(client: client, isRemote: true, features: [.instantLinks, .tidyDownloads])
        await cancelled?.value
        precondition(links.pending.isEmpty && renamed == nil)

        try await search("find coffee and tea")
        let opened = store.looseTodayTabs(sid).compactMap { $0.tab?.url }
        precondition(Set(opened) == [engine.searchURL("coffee"), engine.searchURL("tea")])
        try await search("find music")
        precondition(store.looseTodayTabs(sid).contains { $0.tab?.url == engine.searchURL("find music") })
        try await search("find maps")
        precondition(store.looseTodayTabs(sid).contains { $0.tab?.url == engine.searchURL("find maps") })

        downloads.noteSource(7, window: window, tabID: UUID(), tab: TabData(url: address, title: address), referrer: nil)
        await finish(window)?.value
        precondition(renamed == nil && FileManager.default.fileExists(atPath: path))
        downloads.noteSource(7, window: window, tabID: UUID(), tab: TabData(url: address, title: "Annual figures"), referrer: nil)
        let occupied = fileRoot.appendingPathComponent("Annual Report.PDF")
        try Data("existing".utf8).write(to: occupied)
        await finish(window)?.value
        let expected = fileRoot.appendingPathComponent("Annual Report (1).PDF")
        precondition(renamed == expected.path && DownloadHistory.shared.entries.first { $0.id == history.id }?.path == expected.path)
        let kept = try Data(contentsOf: occupied), moved = try Data(contentsOf: expected)
        precondition(kept == Data("existing".utf8) && moved == contents)
        guard let card = downloads.card else { fatalError("Rename should offer undo") }
        let reverted = await downloads.revert(card) { _, _ in }
        precondition(reverted && FileManager.default.fileExists(atPath: path))
    }
}
