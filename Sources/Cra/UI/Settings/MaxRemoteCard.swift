import SwiftUI

/// Editing is staged. Typing an address never sends a request or changes a running feature.
struct MaxRemoteCard: View {
    @Environment(SidebarStore.self) private var store
    private var preferences: MaxRemotePreferences { .shared }
    @State private var editing = false
    @State private var confirmingRemoval = false

    var body: some View {
        let profile = preferences.profile
        VStack(alignment: .leading, spacing: 8) {
            SettingsCard {
                SettingsCardRow {
                    HStack(spacing: 10) {
                        Image(systemName: profile.isRemote ? "network" : "desktopcomputer")
                            .font(.system(size: Design.TypeSize.rowTitle)).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("Max model")).font(.system(size: Design.TypeSize.body, weight: .medium))
                            if profile.isRemote {
                                Text(verbatim: "\(profile.model) · \(profile.baseURL)")
                                    .lineLimit(2).textSelection(.enabled)
                            } else {
                                Text(L10n.tr("Apple Intelligence"))
                            }
                        }
                    }
                } trailing: {
                    Button(L10n.tr("OpenAI-compatible API…")) { editing = true }
                        .controlSize(.small)
                }
                if profile.isRemote {
                    SettingsCardDivider()
                    featureControls(profile)
                }
                if profile.isRemote || !profile.baseURL.isEmpty || preferences.errorMessage != nil {
                    SettingsCardDivider()
                    HStack {
                        Button(L10n.tr("Forget configuration…"), role: .destructive) { confirmingRemoval = true }
                        Spacer()
                        if profile.isRemote {
                            Button(L10n.tr("Use Apple Intelligence")) {
                                var next = profile
                                next.isRemote = false
                                next.features = []
                                preferences.save(next)
                            }
                        }
                    }
                    .controlSize(.small).padding(10)
                }
            }
            if let error = preferences.errorMessage {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: Design.TypeSize.tooltip))
        .sheet(isPresented: $editing) { MaxRemoteEditor(saved: preferences.profile) }
        .confirmationDialog(L10n.tr("Forget the endpoint, API key and remote permissions?"),
                            isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button(L10n.tr("Forget"), role: .destructive) { preferences.forget() }
            Button(L10n.tr("Cancel"), role: .cancel) {}
        }
    }

    private func featureControls(_ profile: MaxRemoteProfile) -> some View {
        let count = profile.enabledCount(in: store.settings)
        let total = MaxRemoteFeature.allCases.count
        let turnOn = count < total
        return SettingsCardRow {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.tr("Remote features · \(count) of \(total) on"))
                    .font(.system(size: Design.TypeSize.body, weight: .medium))
                    .monospacedDigit()
                Text(L10n.tr("Enabled features can send questions, searches, page excerpts, titles and filenames to this endpoint. Automatic requests, including background checks of saved watches, may incur charges."))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } trailing: {
            Button(turnOn ? L10n.tr("Turn On All") : L10n.tr("Turn Off All")) {
                guard preferences.profile == profile,
                      let updated = profile.settingAll(turnOn, in: store.settings, save: preferences.save) else { return }
                store.settings = updated
            }
            .buttonStyle(.borderedProminent)
            .tint(turnOn ? Color.accentColor : .gray)
            .fixedSize()
            .accessibilityIdentifier("maxRemoteAll")
        }
    }
}

private struct MaxRemoteEditor: View {
    @Environment(\.dismiss) private var dismiss
    private let saved: MaxRemoteProfile
    @State private var baseURL: String
    @State private var model: String
    @State private var newKey = ""
    @State private var clearKey = false
    @State private var test: Task<Void, Never>?
    @State private var failure: String?
    @State private var tested = false

    init(saved: MaxRemoteProfile) {
        self.saved = saved
        _baseURL = State(initialValue: saved.baseURL)
        _model = State(initialValue: saved.model)
    }

    private var hasKey: Bool {
        !saved.apiKey.isEmpty && baseURL.trimmingCharacters(in: .whitespacesAndNewlines) == saved.baseURL
    }

    private var canSubmit: Bool {
        test == nil && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func draft() throws -> MaxRemoteProfile {
        try saved.editing(baseURL: baseURL, model: model, newKey: newKey, clearKey: clearKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.tr("OpenAI-compatible API")).font(.headline)
            Text(L10n.tr("Use an HTTPS Chat Completions endpoint. A connection test sends only a short test message."))
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Text(L10n.tr("Base URL"))
                    TextField("https://api.example.com/v1", text: $baseURL)
                        .accessibilityLabel(L10n.tr("Base URL"))
                }
                GridRow {
                    Text(L10n.tr("Model"))
                    TextField(L10n.tr("Model ID"), text: $model).accessibilityLabel(L10n.tr("Model"))
                }
                GridRow {
                    Text(L10n.tr("API key"))
                    SecureField(hasKey && !clearKey ? L10n.tr("Saved in Keychain") : L10n.tr("Optional"), text: $newKey)
                        .disabled(clearKey).accessibilityLabel(L10n.tr("API key"))
                }
                if hasKey {
                    GridRow {
                        Color.clear.frame(width: 0, height: 0)
                        Toggle(L10n.tr("Remove saved API key"), isOn: $clearKey)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .onChange(of: baseURL) { _, _ in newKey = ""; clearKey = false; resetTest() }
            .onChange(of: model) { _, _ in resetTest() }
            .onChange(of: newKey) { _, _ in resetTest() }
            .onChange(of: clearKey) { _, _ in newKey = ""; resetTest() }

            Text(L10n.tr("Saved in this Mac’s Keychain. After changing the endpoint, model or key, turn on each feature you want to share data with."))
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            if let failure {
                Text(failure).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            } else if tested {
                Label(L10n.tr("Connection successful"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            HStack {
                Button(L10n.tr("Test connection")) { testConnection() }.disabled(!canSubmit)
                if test != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button(L10n.tr("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L10n.tr("Save and use")) {
                    do {
                        if MaxRemotePreferences.shared.save(try draft()) { dismiss() }
                        else { failure = MaxRemotePreferences.shared.errorMessage }
                    } catch { failure = message(error) }
                }
                .keyboardShortcut(.defaultAction).disabled(!canSubmit)
            }
        }
        .padding(24).frame(width: 480)
        .onDisappear { resetTest() }
    }

    private func resetTest() {
        test?.cancel()
        test = nil
        tested = false
        failure = nil
    }

    private func testConnection() {
        resetTest()
        test = Task { @MainActor in
            defer { if !Task.isCancelled { test = nil } }
            do {
                let client = try draft().makeClient()
                try await client.testConnection()
                if !Task.isCancelled { tested = true }
            } catch {
                if !Task.isCancelled { failure = message(error) }
            }
        }
    }

    private func message(_ error: Error) -> String {
        guard let error = error as? MaxRemoteError else { return L10n.tr("Connection failed.") }
        switch error {
        case .invalidConfiguration: return L10n.tr("Check the model and base URL. Only HTTPS or local HTTP is allowed.")
        case .unauthorized: return L10n.tr("Access denied. Check your API key and model permissions.")
        case .httpStatus(404): return L10n.tr("Endpoint or model not found. Check the base URL and model name.")
        case .httpStatus(429): return L10n.tr("Rate limit or quota reached. Try again later.")
        case .httpStatus(let code): return L10n.tr("The model request failed (HTTP \(code)).")
        case .contextOverflow: return L10n.tr("The input exceeds this model’s context window.")
        case .redirectBlocked: return L10n.tr("Redirect blocked. Use the final API endpoint directly.")
        case .timedOut: return L10n.tr("The model took too long to respond.")
        case .connectionFailed: return L10n.tr("Could not connect to the model. Check the endpoint and your connection.")
        case .invalidResponse: return L10n.tr("The model returned an empty or invalid Chat Completions response.")
        case .responseTooLarge: return L10n.tr("The response exceeded the size limit.")
        }
    }
}
