import AppKit
import SwiftUI

extension MainWindowController {
    func oruAskSplit(_ pane: UUID) {
        guard let window, window.attachedSheet == nil else { return }
        guard store.settings.askOnPage, AskOnPageService.modelAvailable else {
            let feature = L10n.tr("Ask on Page")
            showToast(OruText.pick("请在设置 › Max 中启用「\(feature)」并检查模型。",
                                   "Enable \(feature) in Settings › Max and check the model."))
            return
        }
        let pages = oruSplitPages(pane)
        guard pages.count >= 2 else {
            showToast(OruText.pick("请在同一配置中打开至少两个已加载的普通网页。",
                                   "Open at least two loaded, non-private pages in the same profile."))
            return
        }
        var destination: String?
        if MaxRemote.shared.isRemote {
            let origin = MaxRemotePage.origin(MaxRemotePreferences.shared.profile.baseURL)
            guard !origin.isEmpty else {
                showToast(OruText.pick("请先检查 Max 的接口地址。", "Check the endpoint in Max settings."))
                return
            }
            destination = origin
        }
        let session = OruSplitAskSession(owner: self, pages: pages, destination: destination)
        let panel = OruSplitAskPanel(session: session, glass: store.settings.liquidGlassCommandBar)
        session.sheet = panel
        window.beginSheet(panel) { _ in session.reset() }
    }
}

final class OruSplitAskPanel: NSPanel {
    let session: OruSplitAskSession

    init(session: OruSplitAskSession, glass: Bool) {
        self.session = session
        super.init(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        title = OruText.pick("询问整个分屏", "Ask About Split View")
        let host = NSHostingController(rootView: OruSplitAskView(session: session, glass: glass))
        contentViewController = host
        setContentSize(host.view.fittingSize)
    }

    override func cancelOperation(_ sender: Any?) { session.close() }
}

private struct OruSplitAskView: View {
    @Bindable var session: OruSplitAskSession
    let glass: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(OruText.pick("询问整个分屏", "Ask About Split View"), systemImage: "sparkles")
                    .font(.title3.weight(.semibold))
                Spacer()
                Text("\(session.selected.count) / \(session.visibleCount)")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(session.pages) { page in
                        Toggle(isOn: selection(page)) {
                            HStack(spacing: 6) {
                                Text("[\(page.number)]").foregroundStyle(.secondary).monospacedDigit()
                                Text(verbatim: page.title).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 4)
                                Text(verbatim: page.origin).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 172, alignment: .trailing)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }.padding(.vertical, 2)
            }
            .frame(height: CGFloat(min(4, session.pages.count) * 26))
            .disabled(session.loading)
            if session.pages.count < session.visibleCount {
                Text(OruText.pick("已略过未加载、私密或其他配置的页面。", "Unloaded, private or other-profile pages are excluded."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                preset(OruText.pick("对比差异", "Compare"), OruText.pick("这些页面的主要异同是什么？", "Compare the main similarities and differences."))
                preset(OruText.pick("逐页摘要", "Summarize"), OruText.pick("请逐页概括核心内容。", "Summarize the key points of each page."))
                preset(OruText.pick("找出分歧", "Find conflicts"), OruText.pick("各页有哪些互相矛盾的说法？", "Where do the pages disagree?"))
            }.controlSize(.small).disabled(session.loading)
            TextField(OruText.pick("输入关于所选网页的问题…", "Ask about the selected pages…"), text: $session.question, axis: .vertical)
                .lineLimit(1...3).textFieldStyle(.roundedBorder).controlSize(.large).focused($typing)
                .disabled(session.loading)
            response
                .frame(maxWidth: .infinity, alignment: .topLeading).padding(12)
                .background { responseBackground }
            HStack(spacing: 8) {
                if session.loading {
                    ProgressView().controlSize(.small)
                    Text(session.reading ? OruText.pick("正在读取…", "Reading…") : OruText.pick("正在回答…", "Answering…"))
                        .foregroundStyle(.secondary)
                } else if !session.answer.isEmpty {
                    Button(OruText.pick("复制回答", "Copy Answer")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(session.answer, forType: .string)
                    }
                }
                Spacer()
                Button(OruText.pick("关闭", "Close")) { session.close() }.keyboardShortcut(.cancelAction)
                if session.loading {
                    Button(OruText.pick("停止", "Stop")) { session.reset() }
                } else {
                    Button(OruText.pick("发送", "Send")) { session.send() }
                        .keyboardShortcut(.defaultAction).disabled(!session.canSend)
                }
            }
        }
        .padding(20).frame(width: 496)
        .onAppear { typing = true }
        .onReceive(NotificationCenter.default.publisher(for: AskOnPage.disabledNotification)) { _ in session.close() }
        .onReceive(NotificationCenter.default.publisher(for: AskOnPage.unavailableNotification)) { _ in session.close() }
        .onReceive(NotificationCenter.default.publisher(for: AskOnPage.profileChangedNotification)) { _ in session.refresh() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                session.refresh()
            }
        }
    }

    @ViewBuilder private var responseBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Design.Radius.popover, style: .continuous)
        if #available(macOS 26.0, *), glass, !opaque {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.quaternary.opacity(0.55))
        }
    }

    private var response: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let destination = session.destination {
                Text(OruText.pick("发送后，所选网页的正文摘录和问题将交给 \(destination)。",
                                  "Send shares text excerpts and your question with \(destination)."))
            } else {
                Text(OruText.pick("发送后，Apple 智能会在本机处理所选网页的正文摘录和问题。",
                                  "Send uses Apple Intelligence on this Mac to process excerpts and your question."))
            }
            Divider()
            ScrollView {
                let empty = session.selected.count < 2
                    ? OruText.pick("至少选择两个页面。", "Select at least two pages.")
                    : OruText.pick("回答会显示在这里。", "The answer will appear here.")
                Text(verbatim: session.message ?? (session.answer.isEmpty ? empty : session.answer))
                    .foregroundStyle(session.answer.isEmpty ? Color.secondary : Color.primary)
                    .font(.body).lineSpacing(3).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 128)
            if session.partial {
                Text(OruText.pick("部分页面较长，回答仅依据截取的内容。", "Long pages were shortened to fit the model."))
            }
        }.foregroundStyle(.secondary).font(.caption)
    }

    private func selection(_ page: OruSplitPage) -> Binding<Bool> {
        Binding(get: { session.selected.contains(page.id) }, set: { selected in
            session.reset()
            if selected { session.selected.insert(page.id) } else { session.selected.remove(page.id) }
        })
    }

    private func preset(_ label: String, _ question: String) -> some View {
        Button(label) { session.question = question; typing = true }
    }
}
