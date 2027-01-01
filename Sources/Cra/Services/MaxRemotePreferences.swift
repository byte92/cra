import Foundation
import Observation
import Security

/// One non-synchronizing Keychain item per data directory. This keeps the API key and the
/// destination it belongs to together and out of settings.json, the sync mirror and diagnostics.
@MainActor @Observable
final class MaxRemotePreferences {
    static let shared = MaxRemotePreferences()
    private(set) var profile = MaxRemoteProfile()
    private(set) var errorMessage: String?
    enum RestoreState { case idle, waiting, failed }
    private(set) var restoreState = RestoreState.idle
    var isRestoring: Bool { restoreState == .waiting }

    private nonisolated static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Cra") + ".max.openai",
            kSecAttrAccount as String: AppPaths.supportDir.path,
            kSecAttrSynchronizable as String: false
        ]
    }

    private func apply(_ next: MaxRemoteProfile) throws {
        let client = next.isRemote ? try next.makeClient() : nil
        profile = next
        restoreState = .idle
        errorMessage = nil
        MaxRemote.shared.configure(client: client, isRemote: next.isRemote, features: next.features)
    }

    private nonisolated static func readKeychain() throws -> MaxRemoteProfile {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &item)
        if status == errSecItemNotFound { return MaxRemoteProfile() }
        guard status == errSecSuccess, let data = item as? Data else { throw MaxRemoteError.invalidConfiguration }
        return try JSONDecoder().decode(MaxRemoteProfile.self, from: data)
    }

    /// SecurityAgent may wait indefinitely for the user. Keep that wait off both the main
    /// thread and Swift's cooperative executor. Only the decoded profile crosses queues.
    func restore(read: @escaping @Sendable () throws -> MaxRemoteProfile = { try readKeychain() }) {
        guard !isRestoring else { return }
        restoreState = .waiting
        errorMessage = nil
        // No grants and no local fallback until we know which model the user chose.
        MaxRemote.shared.configure(client: nil, isRemote: true, features: [])
        DispatchQueue.global(qos: .userInitiated).async {
            let result = try? read()
            DispatchQueue.main.async { self.finishRestore(result) }
        }
    }

    private func finishRestore(_ result: MaxRemoteProfile?) {
        do {
            guard let result else { throw MaxRemoteError.invalidConfiguration }
            try apply(result)
        } catch {
            try? apply(MaxRemoteProfile())
            restoreState = .failed
            errorMessage = L10n.tr("Could not load Max settings from Keychain. Remote requests are off.")
        }
    }

    /// Do not activate a new destination, key or grant if the write failed.
    @discardableResult
    func save(_ next: MaxRemoteProfile) -> Bool {
        guard !isRestoring else { return false }
        do {
            if next.isRemote { _ = try next.makeClient() }
            let data = try JSONEncoder().encode(next)
            let updates = [kSecValueData as String: data]
            var status = SecItemUpdate(Self.query as CFDictionary, updates as CFDictionary)
            if status == errSecItemNotFound {
                var item = Self.query
                item[kSecValueData as String] = data
                item[kSecAttrLabel as String] = "Cra Max • OpenAI"
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                status = SecItemAdd(item as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw MaxRemoteError.invalidConfiguration }
            try apply(next)
            return true
        } catch {
            // Honour a revocation immediately, even if Keychain was locked while disabling.
            if !next.isRemote || !profile.features.isSubset(of: next.features) {
                try? apply(MaxRemoteProfile())
            }
            errorMessage = L10n.tr("Keychain could not save this change. Check access and save again before restarting.")
            return false
        }
    }

    func forget() {
        guard !isRestoring else { return }
        let status = SecItemDelete(Self.query as CFDictionary)
        try? apply(MaxRemoteProfile())
        if status != errSecSuccess && status != errSecItemNotFound {
            errorMessage = L10n.tr("Keychain could not remove the configuration. Check access and try again.")
        }
    }
}
