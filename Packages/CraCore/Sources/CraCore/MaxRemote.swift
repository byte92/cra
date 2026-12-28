import Foundation
import Observation

/// Only these four features have remote implementations. Other Max services always use the Apple model.
public enum MaxRemoteFeature: String, Codable, CaseIterable, Sendable {
    case askOnPage, tidyTabs, tidyTabTitles, fiveSecondPreviews
}

/// Per-Mac consent is separate from the ordinary feature switches (which can arrive via settings sync).
/// Keep the destination, credentials and grants together in the app's Keychain item.
public struct MaxRemoteProfile: Codable, Equatable, Sendable {
    public private(set) var baseURL = ""
    public private(set) var model = ""
    public private(set) var apiKey = ""
    public var isRemote = false
    public var features: Set<MaxRemoteFeature> = []

    public init() {}

    public func makeClient() throws -> MaxRemoteClient {
        try MaxRemoteClient(baseURL: baseURL, model: model, apiKey: apiKey)
    }

    /// A blank field leaves the stored secret in place only for the same destination.
    /// A different provider or model must earn new grants, even if a feature was already on locally.
    public func editing(baseURL: String, model: String, newKey: String, clearKey: Bool) throws -> Self {
        var next = self
        next.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        next.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacing = !newKey.isEmpty || clearKey || next.baseURL != self.baseURL
        if replacing { next.apiKey = clearKey ? "" : newKey.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !isRemote || next.baseURL != self.baseURL || next.model != self.model || next.apiKey != apiKey {
            next.features = []
        }
        next.isRemote = true
        _ = try next.makeClient()
        return next
    }
}

/// App-wide immutable client snapshot for each request. A switch revokes pending work synchronously
/// via the host's onChange callback, including a switch off and back on in the same run-loop turn.
@MainActor @Observable
public final class MaxRemote {
    public static let shared = MaxRemote()
    public private(set) var isRemote = false
    public private(set) var revision: UInt64 = 0
    public private(set) var features: Set<MaxRemoteFeature> = []
    @ObservationIgnored private var active: MaxRemoteClient?
    @ObservationIgnored public var onChange: (() -> Void)?

    public init() {}

    public func configure(client: MaxRemoteClient?, isRemote: Bool, features: Set<MaxRemoteFeature>) {
        active = isRemote ? client : nil
        self.features = active == nil ? [] : features
        self.isRemote = isRemote
        revision &+= 1
        onChange?()
    }

    public func allows(_ feature: MaxRemoteFeature) -> Bool {
        isRemote && features.contains(feature)
    }

    public func client(for feature: MaxRemoteFeature) -> MaxRemoteClient? {
        allows(feature) ? active : nil
    }
}
