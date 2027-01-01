import AppKit

extension MainWindowController {
    /// Exercise the sheet against fixture documents only. Never log the question, sites or text.
    func debugOruSplitAsk(_ action: String) {
        guard let panel = window?.attachedSheet as? OruSplitAskPanel else {
            CraLog.note("oru ask: closed")
            return
        }
        let session = panel.session
        switch action {
        case "send":
            session.question = "Compare the pages"
            session.send()
        case "cancel":
            session.question = "Summarize the pages"
            session.send()
            session.reset()
        case "toggle":
            if let id = session.pages.last?.id { session.selected.formSymmetricDifference([id]) }
        case "close": session.close()
        default: break
        }
        CraLog.note("oru ask: pages=\(session.pages.count) selected=\(session.selected.count) loading=\(session.loading) answer=\(!session.answer.isEmpty) error=\(session.message != nil)")
    }
}
