import Foundation

/// The test selects a synthetic non-Google search engine. No Chromium page should ever be created.
public final class CraBrowser {
    public var isCreated = false
    public var hasCommittedLoad = false
    public var isLoading = false
    public init(agentURL: String, profilePath: String?) { fatalError("Unexpected browser load") }
    public func close() {}
    public func setAudioMuted(_ muted: Bool) {}
    public func sendDevToolsMethod(_ method: String, params: String, completion: @escaping (String?, Error?) -> Void) {}
}
