import AppKit

/// The groups harness has no Chromium pages or extensions and need not rasterize an emoji.
struct TabRuntime {
    struct Browser { let navigationStarts: Int }
    let browser: Browser
    let toolbarReadLoad: Int?
}

struct EngineTabGroups {
    static let shared = EngineTabGroups()
    func sharesColor(of id: UUID) -> Bool { false }
}

struct ExtensionStore {
    static let shared = ExtensionStore()
    func groupIcon(_ extensionID: String, inProfile name: String) -> NSImage? { nil }
}

extension FaviconCache {
    func importCustomIcon(_ icon: SpaceIcon) -> String? {
        guard case .emoji(let value) = icon else { return nil }
        return "emoji-\(value)"
    }
}
