import AppKit
import Observation

/// Window-local, never serialized. Each press of Send starts a fresh request for that selection.
@MainActor @Observable
final class OruSplitAskSession {
    let pages: [OruSplitPage]
    let destination: String?
    let visibleCount: Int
    private let revision = MaxRemote.shared.revision
    private let layout: [UUID]
    private let splitID: UUID?
    private weak var owner: MainWindowController?
    weak var sheet: NSWindow?
    var selected: Set<UUID>
    var question = ""
    private(set) var answer = ""
    private(set) var message: String?
    private(set) var partial = false
    private(set) var reading = false
    private var request: UUID?
    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private var deadline: Task<Void, Never>?

    init(owner: MainWindowController, pages: [OruSplitPage], destination: String?) {
        self.owner = owner
        self.pages = pages
        layout = owner.shell.dropLayout.ids
        visibleCount = layout.count
        splitID = pages.first.flatMap { owner.store.splitContaining($0.id)?.id }
        self.destination = destination
        selected = Set(pages.map(\.id))
    }

    var loading: Bool { request != nil }
    var canSend: Bool {
        selected.count >= 2 && !loading && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var current: Bool {
        guard let owner, let sheet, owner.window?.attachedSheet === sheet, owner.window?.isVisible == true,
              owner.store.settings.askOnPage, MaxRemote.shared.revision == revision, AskOnPageService.modelAvailable,
              owner.shell.paneIDs == layout, let splitID, let split = owner.store.item(splitID) else { return false }
        return pages.allSatisfy { split.children.contains($0.id) && owner.oruSplitContext($0.id) == $0.context }
    }

    func refresh() {
        if !current { close() }
    }

    func close() {
        reset()
        if let sheet, let parent = sheet.sheetParent { parent.endSheet(sheet) }
        sheet = nil
    }

    func reset(_ note: String? = nil) {
        request = nil
        generation?.cancel()
        generation = nil
        deadline?.cancel()
        deadline = nil
        reading = false
        answer = ""
        partial = false
        message = note
    }

    func send() {
        guard canSend else { return }
        guard current else { close(); return }
        reset()
        let id = UUID()
        request = id
        reading = true
        deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(AskOnPageService.requestTimeout))
            guard !Task.isCancelled, self?.request == id else { return }
            self?.reset(OruText.pick("请求超时，请重试。", "This request timed out. Please try again."))
        }
        read(pages.filter { selected.contains($0.id) }[...], sources: [], id: id)
    }

    private func accepts(_ id: UUID) -> Bool { request == id && current }

    private func read(_ rest: ArraySlice<OruSplitPage>, sources: [OruSplitPrompt.Source], id: UUID) {
        guard accepts(id), let owner else { return }
        guard let page = rest.first else {
            reading = false
            generate(sources, id: id)
            return
        }
        owner.readOruSplitPage(page, authorized: { [weak self] in self?.accepts(id) == true }) { [weak self] result in
            guard let self, self.accepts(id) else { return }
            guard let result else {
                self.reset(OruText.pick("无法读取第 \(page.number) 页的正文。请取消勾选该页，或等待网页加载后再试。",
                                        "Page \(page.number) has no readable text. Deselect it or wait for it to load."))
                return
            }
            self.read(rest.dropFirst(), sources: sources + [.init(number: page.number, page: result)], id: id)
        }
    }

    private func generate(_ sources: [OruSplitPrompt.Source], id: UUID) {
        let remote = destination != nil
        let count: AskOnPagePrompt.TokenCount = remote ? MaxRemotePage.estimatedTokens : AskOnPageLocalModel.tokenCount
        let contextSize = remote ? AskOnPagePrompt.contextTokens : AskOnPageLocalModel.contextSize
        let estimated = remote || AskOnPageLocalModel.estimatesTokens
        let language = Locale(identifier: "en").localizedString(forIdentifier: L10n.language) ?? "English"
        generation = Task { [weak self, question] in
            do {
                for retry in [false, true] {
                    let limit = AskOnPagePrompt.inputLimit(contextSize: contextSize, afterOverflow: retry)
                    guard let fitted = try await OruSplitPrompt.fit(sources, question: question, language: language,
                        inputLimit: limit, countTokens: count, estimated: estimated) else {
                        throw AskOnPageService.Failure.inputTooLong
                    }
                    guard self?.accepts(id) == true else { return }
                    self?.partial = fitted.isPartialPage
                    do {
                        let draft = try await AskOnPageService.generateAnswer(fitted) { [weak self] snapshot in
                            guard self?.accepts(id) == true, let text = snapshot.answer,
                                  !AskOnPagePrompt.echoesPrompt(text) else { return }
                            self?.answer = text
                        }
                        guard self?.accepts(id) == true else { return }
                        guard let result = AskOnPage.completeAnswer(draft, source: fitted.source),
                              !AskOnPagePrompt.echoesPrompt(result.text) else { throw AskOnPageService.Failure.invalidAnswer }
                        self?.answer = result.text
                        self?.request = nil
                        self?.deadline?.cancel()
                        self?.deadline = nil
                        self?.generation = nil
                        return
                    } catch AskOnPageService.Failure.contextOverflow where !retry {
                        self?.answer = ""
                    }
                }
            } catch {
                guard self?.accepts(id) == true else { return }
                let error = error as? AskOnPageService.Failure
                self?.reset(error == .inputTooLong || error == .contextOverflow
                    ? OruText.pick("请缩短问题或减少页面。", "Shorten the question or select fewer pages.")
                    : OruText.pick("Max 暂时无法回答，请检查模型设置或稍后重试。",
                                   "Max couldn’t answer. Check your model settings or try again."))
            }
        }
    }
}
