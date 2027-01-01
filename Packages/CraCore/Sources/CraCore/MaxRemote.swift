import Foundation
import Observation

/// Stable identifiers for the per-feature grants stored on this Mac.
public enum MaxRemoteFeature: String, Codable, CaseIterable, Sendable {
    case askOnPage, tidyTabs, tidyTabTitles, fiveSecondPreviews
    case instantLinks, responsiveTabTitles, tidyDownloads, tidyGroupNames
    case groupEmoji, groupAutoColor, notifyMe

    /// Single rows and the bulk action must refer to the same synced feature switches.
    public var setting: WritableKeyPath<AppSettings, Bool> {
        switch self {
        case .askOnPage: \.askOnPage
        case .tidyTabs: \.tidyTabs
        case .tidyTabTitles: \.tidyTabTitles
        case .fiveSecondPreviews: \.fiveSecondPreviews
        case .instantLinks: \.instantLinks
        case .responsiveTabTitles: \.responsiveTabTitles
        case .tidyDownloads: \.tidyDownloads
        case .tidyGroupNames: \.tidyGroupNames
        case .groupEmoji: \.groupEmoji
        case .groupAutoColor: \.groupAutoColor
        case .notifyMe: \.notifyMe
        }
    }
}

/// Per-Mac consent is separate from the ordinary feature switches (which can arrive via settings sync).
/// Keep the destination, credentials and grants together in the app's Keychain item.
public struct MaxRemoteProfile: Codable, Equatable, Sendable {
    public private(set) var baseURL = ""
    public private(set) var model = ""
    public private(set) var apiKey = ""
    public var isRemote = false
    // The first build decodes "features" as a closed enum. Keep that field readable by
    // the old binary, even after the user enables another feature in the new build.
    private static let original: Set<MaxRemoteFeature> = [.askOnPage, .tidyTabs, .tidyTabTitles, .fiveSecondPreviews]
    private var originalGrants: Set<MaxRemoteFeature> = []
    private var additionalGrants: Set<String>?

    private enum CodingKeys: String, CodingKey {
        case baseURL, model, apiKey, isRemote, additionalGrants
        case originalGrants = "features"
    }

    public var features: Set<MaxRemoteFeature> {
        get { originalGrants.union((additionalGrants ?? []).compactMap(MaxRemoteFeature.init(rawValue:))) }
        set {
            originalGrants = newValue.intersection(Self.original)
            let additional = newValue.subtracting(Self.original)
            additionalGrants = additional.isEmpty ? nil : Set(additional.map(\.rawValue))
        }
    }

    public init() {}

    /// Save all grants together before publishing any switch changes. A single settings
    /// assignment lets services see a complete snapshot, including scheduled watches.
    public func settingAll(_ enabled: Bool, in settings: AppSettings, save: (Self) -> Bool) -> AppSettings? {
        guard isRemote else { return nil }
        var next = self
        next.features = enabled ? Set(MaxRemoteFeature.allCases) : []
        guard next == self || save(next) else { return nil }
        var updated = settings
        for feature in MaxRemoteFeature.allCases { updated[keyPath: feature.setting] = enabled }
        return updated
    }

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
    private var revisions: [MaxRemoteFeature: UInt64] = [:]
    @ObservationIgnored private var active: MaxRemoteClient?
    @ObservationIgnored public var onChange: (() -> Void)?

    public init() {}

    public func configure(client: MaxRemoteClient?, isRemote: Bool, features: Set<MaxRemoteFeature>) {
        let next = isRemote ? client : nil
        let switched = self.isRemote != isRemote || active != next
        let old = self.features
        active = next
        self.features = active == nil ? [] : features
        self.isRemote = isRemote
        revision &+= 1
        let changed = switched ? Set(MaxRemoteFeature.allCases) : old.symmetricDifference(self.features)
        for feature in changed { revisions[feature] = revision }
        onChange?()
    }

    /// A sidebar full of long titles should not be resubmitted when an unrelated switch changes.
    public func revision(for feature: MaxRemoteFeature) -> UInt64 { revisions[feature, default: 0] }

    public func allows(_ feature: MaxRemoteFeature) -> Bool {
        isRemote && features.contains(feature)
    }

    public func client(for feature: MaxRemoteFeature) -> MaxRemoteClient? {
        allows(feature) ? active : nil
    }
}

extension MaxMasterSwitch {
    /// Match the switches shown in the pane. The ChatGPT website shortcut participates
    /// in the original Apple controls but never grants access to a custom endpoint.
    public static func features(in settings: AppSettings, profile: MaxRemoteProfile) -> [Bool] {
        let grants = profile.features
        var states = MaxRemoteFeature.allCases.map {
            settings[keyPath: $0.setting] && (!profile.isRemote || grants.contains($0))
        }
        if !profile.isRemote { states.append(settings.chatGPTInCommandBar) }
        return states
    }
}
