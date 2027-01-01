import SwiftUI

/// A snapshot for one rendering of Max. A master-button press belongs to the endpoint
/// the user saw, and the ChatGPT website shortcut stays separate in remote mode.
@MainActor
struct MaxFeatureControls {
    let store: SidebarStore
    let nav: SettingsNavigation
    let profile = MaxRemotePreferences.shared.profile
    let isRestoring = MaxRemotePreferences.shared.isRestoring

    var isRemote: Bool { profile.isRemote }
    var isCurrent: Bool { !isRestoring && profile == MaxRemotePreferences.shared.profile && isRemote == MaxRemote.shared.isRemote }
    var available: Bool { !isRestoring && (isRemote || TidyTabsService.shared.status == .available) }
    var features: [Bool] { MaxMasterSwitch.features(in: store.settings, profile: profile) }

    func isActive(_ feature: MaxRemoteFeature) -> Bool {
        store.settings[keyPath: feature.setting] && (isRemote ? MaxRemote.shared.allows(feature) : available)
    }

    func setAllRemote(_ on: Bool) {
        if let updated = profile.settingAll(on, in: store.settings, save: MaxRemotePreferences.shared.save) {
            store.settings = updated
        }
    }

    fileprivate func toggle(_ feature: MaxRemoteFeature) -> Binding<Bool> {
        @Bindable var store = store
        let setting = $store.settings[dynamicMember: feature.setting]
        guard MaxRemote.shared.isRemote else { return setting }
        return Binding(get: {
            setting.wrappedValue && MaxRemote.shared.allows(feature)
        }, set: { on in
            var next = MaxRemotePreferences.shared.profile
            guard next.isRemote else { return }
            if on { next.features.insert(feature) } else { next.features.remove(feature) }
            if MaxRemotePreferences.shared.save(next) { setting.wrappedValue = on }
        })
    }

    @ViewBuilder var blurb: some View {
        if isRemote {
            SettingsBlurb("Max can send questions, searches, page excerpts, titles and filenames to this endpoint. Automatic previews and background checks of saved watches may incur charges.")
        } else if !isRestoring {
            SettingsBlurb("Let Cra do more for you with Max, so you can do less. Power up your browsing with Apple Intelligence on this Mac and spend time on the things that matter — on or off screen.")
        }
    }
}

/// A feature chooses both its binding and its disclosure, so the two cannot drift apart.
extension SettingsSwitchRow where Below == MaxFeatureNote {
    init(_ title: String, detail: String, feature: MaxRemoteFeature, controls: MaxFeatureControls,
         @ViewBuilder picture: () -> Picture) {
        self.init(title, detail: Text(L10n.lookup(detail)), feature: feature, controls: controls, picture: picture)
    }

    init(_ title: String, detail: Text, feature: MaxRemoteFeature, controls: MaxFeatureControls,
         @ViewBuilder picture: () -> Picture) {
        self.init(title, detail: detail, isOn: controls.toggle(feature), enabled: controls.available,
                  picture: picture, below: { MaxFeatureNote(feature: feature, controls: controls) })
    }
}

struct MaxFeatureNote: View {
    let feature: MaxRemoteFeature
    let controls: MaxFeatureControls

    var body: some View {
        if controls.isRemote {
            Label(disclosure, systemImage: "network")
                .font(.system(size: Design.TypeSize.caption)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if feature == .tidyGroupNames && !controls.store.settings.groupCommandClickedLinks {
                prerequisite("Group links you ⌘-click")
            }
            if (feature == .groupEmoji || feature == .groupAutoColor) && !controls.store.settings.folderCards {
                prerequisite("Open folders on cards")
            }
        }
        if feature == .notifyMe, controls.isActive(.notifyMe), PageWatchNotifier.shared.permission == .denied {
            Text(L10n.tr("Notifications for Cra are turned off in System Settings, so matches will show in Cra only."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var disclosure: String {
        switch feature {
        case .askOnPage: L10n.tr("Sends your question, conversation, page title, domain and a page excerpt.")
        case .tidyTabs: L10n.tr("Sends tab titles, domain fallbacks and group names when you organize tabs.")
        case .tidyTabTitles: L10n.tr("Sends the title and domain when you pin a tab.")
        case .fiveSecondPreviews: L10n.tr("Hovering can send the linked page’s title, domain and text automatically.")
        case .instantLinks: L10n.tr("Sends your search when you press ⇧↩. The resulting queries also go to your search engine.")
        case .responsiveTabTitles: L10n.tr("Automatically sends long page titles when they do not fit the sidebar.")
        case .tidyDownloads: L10n.tr("Can send the filename, source page title and domain when downloading. No file contents are uploaded.")
        case .tidyGroupNames: L10n.tr("Automatically sends tab titles and domains to name groups created by ⌘-clicking links.")
        case .groupEmoji: L10n.tr("Can send tab titles from new groups to suggest an emoji.")
        case .groupAutoColor: L10n.tr("Can send tab titles from new groups and a list of candidate colors.")
        case .notifyMe: L10n.tr("Background checks for existing and new watches can send your conditions, page excerpts and changes. Each check may make multiple requests.")
        }
    }

    /// Show the dependent setting without changing the user's sidebar or link behavior.
    @ViewBuilder
    private func prerequisite(_ title: String) -> some View {
        if let entry = SettingsIndex.entries.first(where: { $0.title == title }) {
            Button { controls.nav.reveal(entry) } label: {
                Label(L10n.tr("Also turn on") + " “" + L10n.lookup(entry.title) + "”", systemImage: "arrow.up.right")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.link)
            .font(.system(size: Design.TypeSize.caption))
        }
    }
}
