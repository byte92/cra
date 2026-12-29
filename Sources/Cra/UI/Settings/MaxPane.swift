import AppKit
import SwiftUI

/// The same Max button controls both modes. Remote grants belong to the configured endpoint on this Mac.
struct MaxPane: View {
    let nav: SettingsNavigation
    @Environment(SidebarStore.self) private var store
    private var service: TidyTabsService { TidyTabsService.shared }
    private var notifier: PageWatchNotifier { PageWatchNotifier.shared }
    /// Max's mark in Arc's tile: Apple's, or sparkles before macOS 15.1.
    static var glyph: String { SettingsTab.ai.symbol }

    private func toggle(_ feature: MaxRemoteFeature) -> Binding<Bool> {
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

    var body: some View {
        @Bindable var store = store
        let available = service.status == .available
        let remote = MaxRemote.shared.isRemote
        let watching = store.settings.notifyMe && (remote ? MaxRemote.shared.allows(.notifyMe) : available)
        SettingsScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MaxBanner()
                VStack(alignment: .leading, spacing: 0) {
                    MaxRemoteCard()
                        .settingsSearchTarget("OpenAI-compatible API")
                        .padding(.top, 16)
                    MaxMasterCard()
                    SettingsFeatureCard {
                        SettingsSwitchRow("Ask on Page",
                            detail: "Press ⌘F on any page to ask a question and let Max answer it for you in seconds.",
                            isOn: toggle(.askOnPage), enabled: remote || available) {
                            AskOnPagePicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Sends your question, conversation, page title, domain and a page excerpt.")) }
                        }
                        SettingsCardDivider()
                        SettingsSwitchRow("Tidy Tabs",
                            detail: Text(L10n.tr("Press the \(L10nSlots.at(0)) icon to let your Sidebar organize itself whenever you have six or more Today Tabs."),
                                         slots: [Text(Image(nsImage: BroomGlyph.image).renderingMode(.template))]),
                            isOn: toggle(.tidyTabs), enabled: remote || available) {
                            TidyTabsPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Sends tab titles, domain fallbacks and group names when you organize tabs.")) }
                        }
                        SettingsCardDivider()
                        SettingsSwitchRow("Tidy Tab Titles",
                            detail: "Have your tabs automatically renamed with tidier, shorter titles when you Pin them.",
                            isOn: toggle(.tidyTabTitles), enabled: remote || available) {
                            TidyTabTitlesPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Sends the title and domain when you pin a tab.")) }
                        }
                        SettingsCardDivider()
                        SettingsSwitchRow("5-Second Previews",
                            detail: "Hover links on Google, X and Hacker News for a summary, or any link with Shift held.",
                            isOn: toggle(.fiveSecondPreviews), enabled: remote || available) {
                            FiveSecondPreviewsPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Hovering can send the linked page’s title, domain and text automatically.")) }
                        }
                        SettingsCardDivider()
                        SettingsSwitchRow(InstantLinks.settingsTitle, detail: InstantLinks.settingsDetail,
                                          isOn: toggle(.instantLinks), enabled: remote || available) {
                            InstantLinksPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Sends your search when you press ⇧↩. The resulting queries also go to your search engine.")) }
                        }
                        SettingsCardDivider()
                        SettingsSwitchRow("Responsive tab titles",
                                          detail: "Tab titles too long for the sidebar get a shorter version that fits its width.",
                                          isOn: toggle(.responsiveTabTitles), enabled: remote || available) {
                            ResponsiveTabTitlesPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Automatically sends long page titles when they do not fit the sidebar.")) }
                        }
                        SettingsCardDivider()
                        SettingsSwitchRow("Tidy Downloads",
                                          detail: "Keep your many files more organized with smartly renamed downloads — and make them a little easier to find later.",
                                          isOn: toggle(.tidyDownloads), enabled: remote || available) {
                            TidyDownloadsPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Can send the filename, source page title and domain when downloading. No file contents are uploaded.")) }
                        }
                        SettingsCardDivider()
                        // The folder ⌘-clicked links make (Tabs ▸ New tabs ▸ "Group links you ⌘-click") named by Max.
                        SettingsSwitchRow("Tidy Group Names",
                                          detail: "Folders from ⌘-clicked links are named after their tabs.",
                                          isOn: toggle(.tidyGroupNames), enabled: remote || available) {
                            TidyGroupNamesPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Automatically sends tab titles and domains to name groups created by ⌘-clicking links.")) }
                            if remote && !store.settings.groupCommandClickedLinks { prerequisite("Group links you ⌘-click") }
                        }
                        SettingsCardDivider()
                        // Cra's own, after Dia, beside Tidy Group Names: a group in Today on Open folders on cards gets an emoji
                        // (GroupEmoji).
                        SettingsSwitchRow("Add emoji to new tab groups",
                                          detail: "New tab groups get an emoji from their tab titles.",
                                          isOn: toggle(.groupEmoji), enabled: remote || available) {
                            GroupEmojiPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Can send tab titles from new groups to suggest an emoji.")) }
                            if remote && !store.settings.folderCards { prerequisite("Open folders on cards") }
                        }
                        SettingsCardDivider()
                        // Cra's own, beside Tidy Group Names: a new group on Open folders on cards gets one of Dia's colors from its
                        // pages (GroupAutoColor).
                        SettingsSwitchRow("Add color to new tab groups",
                                          detail: "New tab groups get a color that fits their pages.",
                                          isOn: toggle(.groupAutoColor), enabled: remote || available) {
                            GroupAutoColorPicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Can send tab titles from new groups and a list of candidate colors.")) }
                            if remote && !store.settings.folderCards { prerequisite("Open folders on cards") }
                        }
                        SettingsCardDivider()
                        // Cra's own, after Safari's: pages checked in the background for what you described.
                        SettingsSwitchRow("Notify Me",
                                          detail: "Cra watches a page for you and tells you when it changes.",
                                          isOn: toggle(.notifyMe), enabled: remote || available) {
                            NotifyMePicture()
                        } below: {
                            if remote { remoteNote(L10n.tr("Background checks for existing and new watches can send your conditions, page excerpts and changes. Each check may make multiple requests.")) }
                            if watching, notifier.permission == .denied {
                                Text(L10n.tr("Notifications for Cra are turned off in System Settings, so matches will show in Cra only."))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        SettingsCardDivider()
                        // Arc's last Max row (gptSiteSearchEnabled, #828). It needs no Apple Intelligence: the message goes
                        // to chatgpt.com as a page.
                        SettingsSwitchRow(ChatGPTCommandBar.settingsTitle,
                                          detail: ChatGPTCommandBar.settingsDetail(shortcut: KeyBindingRegistry.shared.action(ChatGPTCommandBar.actionID)?.primary?.display),
                                          isOn: $store.settings.chatGPTInCommandBar, enabled: true) {
                            ChatGPTPicture()
                        }
                    }
                    .padding(.top, 9)
                    if watching {
                        NotifyMeWatchList().padding(.top, 14)
                    }
                    MaxFooter(status: service.status, instantLinks: store.settings.instantLinks, chatGPT: store.settings.chatGPTInCommandBar)
                        .padding(.top, 14)
                }
                .padding(.horizontal, SettingsMetrics.paneInset)
                .padding(.bottom, SettingsMetrics.paneBottom)
            }
        }
        .scrollIndicators(.automatic)
        // Coming back from System Settings brings Cra to the front, which reads the status again;
        // a model still downloading gets there without that.
        // The window is kept when it closes, so the pane is still there then.
        .task(id: nav.isOpen) {
            while nav.isOpen, !Task.isCancelled {
                service.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func remoteNote(_ note: String) -> some View {
        Label(note, systemImage: "network")
            .font(.system(size: Design.TypeSize.caption)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Show the dependent setting without changing the user's sidebar or link behavior.
    @ViewBuilder
    private func prerequisite(_ title: String) -> some View {
        if let entry = SettingsIndex.entries.first(where: { $0.title == title }) {
            Button { nav.reveal(entry) } label: {
                Label(L10n.tr("Also turn on") + " “" + L10n.lookup(entry.title) + "”", systemImage: "arrow.up.right")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.link)
            .font(.system(size: Design.TypeSize.caption))
        }
    }
}

/// Arc's original Max card, shared by Apple Intelligence and the selected endpoint.
private struct MaxMasterCard: View {
    @Environment(SidebarStore.self) private var store
    private var service: TidyTabsService { .shared }
    private var preferences: MaxRemotePreferences { .shared }

    var body: some View {
        let profile = preferences.profile
        let features = MaxMasterSwitch.features(in: store.settings, profile: profile)
        if profile.isRemote {
            SettingsBlurb("Max can send questions, searches, page excerpts, titles and filenames to this endpoint. Automatic previews and background checks of saved watches may incur charges.")
                .padding(.top, 20)
        } else {
            SettingsBlurb("Let Cra do more for you with Max, so you can do less. Power up your browsing with Apple Intelligence on this Mac and spend time on the things that matter — on or off screen.")
                .padding(.top, 20)
        }
        // Arc's "Enable Max" with its button: Turn On All / Turn On Max / Turn Off Max, by how many are on.
        SettingsCard {
            SettingsCardRow {
                HStack(spacing: 10) {
                    Image(systemName: MaxPane.glyph).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(Color(.sRGB, red: 0.22, green: 0.24, blue: 1)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr("Enable Max")).font(.system(size: 13))
                        // Why the button and the switches below stay greyed, where they are pressed (#1964).
                        if !profile.isRemote, let reason = MaxMasterSwitch.reason(service.status) {
                            Text(reason)
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .maxReasonProbe(reason)
                            if service.status.canOpenSettings {
                                Button { service.openSystemSettings() } label: {
                                    Text(L10n.tr("Turn on Apple Intelligence in System Settings")).font(.system(size: 11)).underline()
                                }
                                .buttonStyle(.link)
                            }
                        }
                    }
                }
            } trailing: {
                let on = MaxMasterSwitch.pressTurnsOn(features)
                Button(MaxMasterSwitch.title(features)) {
                    guard profile == preferences.profile, profile.isRemote == MaxRemote.shared.isRemote else { return }
                    if profile.isRemote {
                        if let updated = profile.settingAll(on, in: store.settings, save: preferences.save) {
                            store.settings = updated
                        }
                        return
                    }
                    store.settings.tidyTabs = on
                    store.settings.tidyTabTitles = on
                    store.settings.responsiveTabTitles = on
                    store.settings.tidyDownloads = on
                    store.settings.tidyGroupNames = on
                    store.settings.groupEmoji = on
                    store.settings.groupAutoColor = on
                    store.settings.fiveSecondPreviews = on
                    store.settings.askOnPage = on
                    store.settings.instantLinks = on
                    store.settings.chatGPTInCommandBar = on
                    store.settings.notifyMe = on
                }
                .buttonStyle(.borderedProminent)
                .tint(MaxMasterSwitch.isEmphasised(features) ? Color(.sRGB, red: 0.2, green: 0.22, blue: 0.98) : .gray)
                .disabled(!profile.isRemote && service.status != .available)
                .accessibilityIdentifier(profile.isRemote ? "maxRemoteAll" : "maxMasterSwitch")
            }
        }
        .padding(.top, 20)
    }
}

/// Under the card, where Arc says Max sends data to its AI partners: what runs where. Why Max can't run, and the way to
/// System Settings ▸ Apple Intelligence & Siri, stand under "Enable Max" instead (#1964).
private struct MaxFooter: View {
    let status: TidyTabsService.Status
    let instantLinks: Bool
    let chatGPT: Bool

    var body: some View {
        VStack(spacing: 3) {
            if !MaxRemote.shared.isRemote, let footnote = MaxMasterSwitch.footnote(status) {
                Text(footnote)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if instantLinks, MaxRemote.shared.isRemote ? MaxRemote.shared.allows(.instantLinks) : status == .available {
                Text(L10n.tr("Instant Links sends what it searches for to your search engine, as a search would."))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if chatGPT {
                Text(L10n.tr("ChatGPT in the Command Bar sends what you ask to chatgpt.com, as opening the page would."))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// ChatGPT in the Command Bar's picture: the bar scoped to ChatGPT, its pill in Arc's #75A99C and "Send a Message…".
private struct ChatGPTPicture: View {
    private let teal = Color(red: 0x75 / 255, green: 0xA9 / 255, blue: 0x9C / 255)
    var body: some View {
        ZStack {
            teal.opacity(0.85)
            HStack(spacing: 3) {
                Image(systemName: "magnifyingglass").font(.system(size: 4.5, weight: .semibold)).foregroundStyle(Color(white: 0.75))
                Text("ChatGPT").font(.system(size: 4.5, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 3).padding(.vertical, 1.5)
                    .background(Capsule().fill(teal))
                Text(L10n.tr("Send a Message…")).font(.system(size: 4.5, weight: .semibold)).foregroundStyle(Color(white: 0.6)).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5).padding(.vertical, 5)
            .frame(width: 72)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(red: 0.18, green: 0.17, blue: 0.15)))
        }
    }
}

/// Arc's Ask on Page picture (AskOnPagePreview): a find card with its Ask button on pink.
private struct AskOnPagePicture: View {
    var body: some View {
        ZStack {
            Color(red: 0.96, green: 0.62, blue: 0.62)
            VStack(alignment: .trailing, spacing: 0) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.white.opacity(0.9))
                    .frame(width: 48, height: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1).fill(Color(white: 0.85)).frame(width: 30, height: 2)
                    Spacer(minLength: 0)
                    Text(L10n.tr("Ask")).font(.system(size: 4.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Color(red: 0.22, green: 0.24, blue: 1)))
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
                .frame(width: 70)
                .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.white))
                .padding(.top, 5)
            }
            .frame(width: 70)
        }
    }
}

/// Arc's Tidy Downloads picture: the "Download renamed to:" card on blue.
private struct TidyDownloadsPicture: View {
    private let grey = Color(white: 0.55)
    var body: some View {
        ZStack {
            Color(red: 0.16, green: 0.20, blue: 0.93)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    Text(L10n.tr("Download renamed to:")).font(.system(size: 4)).foregroundStyle(grey).lineLimit(1).fixedSize()
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 4.5, weight: .semibold)).foregroundStyle(grey)
                    Image(systemName: "xmark").font(.system(size: 4.5, weight: .semibold)).foregroundStyle(grey)
                }
                Text("Navan Itinerary.pdf").font(.system(size: 6, weight: .medium)).foregroundStyle(.black).lineLimit(1).fixedSize()
                Text("387494875.pdf").font(.system(size: 4.5)).strikethrough().foregroundStyle(grey).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 5).padding(.vertical, 4)
            .frame(width: 70)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white))
        }
    }
}

/// Arc's Tidy Tab Titles picture: a renamed tab, "Double-click to rename" under it, sparkles round
/// it, on mauve.
private struct TidyTabTitlesPicture: View {
    private let ink = Color(red: 0.42, green: 0.27, blue: 0.62)
    var body: some View {
        ZStack {
            Color(red: 0.61, green: 0.48, blue: 0.62)
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color(red: 0.32, green: 0.12, blue: 0.36))
                    .frame(width: 8, height: 6)
                VStack(alignment: .leading, spacing: 0) {
                    Text(L10n.tr("Interior Design Book")).font(.system(size: 6, weight: .medium)).foregroundStyle(ink)
                        .lineLimit(1).fixedSize()
                    Text(L10n.tr("Double-click to rename")).font(.system(size: 4.5)).foregroundStyle(ink.opacity(0.8))
                        .lineLimit(1).fixedSize()
                }
            }
            .padding(.horizontal, 5).padding(.vertical, 2.5)
            .background(Capsule().fill(Color.white))
            ForEach(0..<9, id: \.self) { i in
                Circle().fill(Color.white.opacity(i % 2 == 0 ? 0.9 : 0.6))
                    .frame(width: i % 3 == 0 ? 1.6 : 1.1, height: i % 3 == 0 ? 1.6 : 1.1)
                    .offset(x: [-33, -20, -6, 9, 22, 34, -26, 15, 30][i], y: [-12, 13, -14, 12, -13, 10, 9, -11, -6][i])
            }
        }
    }
}

/// Add emoji to new tab groups' picture: a group's header on its card, with the emoji it got, on amber.
private struct GroupEmojiPicture: View {
    var body: some View {
        ZStack {
            Color(red: 0.96, green: 0.76, blue: 0.42)
            HStack(spacing: 3) {
                Text("✈️").font(.system(size: 7))
                Text(L10n.tr("Weekend in Rome")).font(.system(size: 6, weight: .semibold)).foregroundStyle(Color.black.opacity(0.8))
                    .lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").font(.system(size: 4, weight: .black)).foregroundStyle(Color.black.opacity(0.35))
            }
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.white))
        }
    }
}

/// Add color to new tab groups' picture: three pages' colors, two blue and one amber, and the group's header in Dia's blue
/// on its card, on light blue.
private struct GroupAutoColorPicture: View {
    private let blue = Color(.displayP3, red: 0x32 / 255, green: 0x77 / 255, blue: 0xAC / 255)
    var body: some View {
        ZStack {
            Color(red: 0.72, green: 0.84, blue: 0.95)
            HStack(spacing: 4) {
                HStack(spacing: 1.5) {
                    ForEach(Array([blue, Color(red: 0.89, green: 0.67, blue: 0.22), blue].enumerated()), id: \.offset) { _, c in
                        Circle().fill(c).frame(width: 4, height: 4)
                    }
                }
                Text(L10n.tr("Lisbon Trip")).font(.system(size: 6, weight: .semibold)).foregroundStyle(blue).lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").font(.system(size: 4, weight: .black)).foregroundStyle(blue)
            }
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.white))
        }
    }
}

/// Notify Me's picture: a notification banner with a bell, on amber.
private struct NotifyMePicture: View {
    private let ink = Color(red: 0.55, green: 0.36, blue: 0.10)
    var body: some View {
        ZStack {
            Color(red: 0.99, green: 0.80, blue: 0.45)
            HStack(spacing: 4) {
                Image(systemName: "bell.badge.fill").font(.system(size: 8)).foregroundStyle(ink)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L10n.tr("Price dropped")).font(.system(size: 5.5, weight: .semibold)).foregroundStyle(.black).lineLimit(1).fixedSize()
                    RoundedRectangle(cornerRadius: 1).fill(Color(white: 0.8)).frame(width: 30, height: 2)
                }
            }
            .padding(.horizontal, 5).padding(.vertical, 4)
            .frame(width: 70)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white))
        }
    }
}

/// Tidy Group Names' picture: a folder row, "Group 1" struck through and its new name, with sparkles, on green.
private struct TidyGroupNamesPicture: View {
    private let ink = Color(red: 0.20, green: 0.42, blue: 0.33)
    var body: some View {
        ZStack {
            Color(red: 0.70, green: 0.86, blue: 0.78)
            HStack(spacing: 4) {
                Image(systemName: "folder.fill").font(.system(size: 6.5)).foregroundStyle(ink)
                Text(L10n.tr("Group 1")).font(.system(size: 5.5)).strikethrough().foregroundStyle(ink.opacity(0.55)).fixedSize()
                Text(L10n.tr("Lisbon Trip")).font(.system(size: 6, weight: .medium)).foregroundStyle(ink).fixedSize()
            }
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(Capsule().fill(Color.white))
            ForEach(0..<7, id: \.self) { i in
                Circle().fill(Color.white.opacity(i % 2 == 0 ? 0.9 : 0.6))
                    .frame(width: i % 3 == 0 ? 1.6 : 1.1, height: i % 3 == 0 ? 1.6 : 1.1)
                    .offset(x: [-32, -18, -4, 11, 25, 34, -26][i], y: [-12, 13, -14, 12, -13, 9, 9][i])
            }
        }
    }
}

/// Arc's Tidy Tabs picture: the squiggle, the broom and a ✕ on lavender.
private struct TidyTabsPicture: View {
    private let ink = Color(red: 0.55, green: 0.52, blue: 0.72)
    var body: some View {
        ZStack {
            Color(red: 0.84, green: 0.82, blue: 0.96)
            HStack(spacing: 5) {
                Squiggle()
                    .stroke(Color(red: 0.70, green: 0.67, blue: 0.90), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .frame(width: 40, height: 5)
                Image(nsImage: BroomGlyph.image).renderingMode(.template).foregroundStyle(ink)
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(ink)
            }
            .offset(x: -2)
        }
    }
}

/// Instant Links' picture: the command bar with a search and the ⇧ and ↩ keycaps, on pink.
private struct InstantLinksPicture: View {
    var body: some View {
        ZStack {
            Color(red: 0.96, green: 0.62, blue: 0.62)
            HStack(spacing: 3) {
                Image(systemName: "magnifyingglass").font(.system(size: 5, weight: .medium)).foregroundStyle(Color(white: 0.55))
                RoundedRectangle(cornerRadius: 1).fill(Color(white: 0.8)).frame(width: 20, height: 2)
                Spacer(minLength: 0)
                ForEach(["⇧", "↩"], id: \.self) { key in
                    Text(key).font(.system(size: 5.5, weight: .semibold)).foregroundStyle(Color(white: 0.35))
                        .frame(width: 8, height: 8)
                        .background(RoundedRectangle(cornerRadius: 2, style: .continuous).fill(Color(white: 0.92)))
                }
            }
            .padding(.horizontal, 5)
            .frame(width: 70, height: 16)
            .background(Capsule().fill(Color.white))
        }
    }
}

/// Arc's 5-Second Previews picture: a summary card with bullet points on teal.
private struct FiveSecondPreviewsPicture: View {
    private let grey = Color(white: 0.55)
    var body: some View {
        ZStack {
            Color(red: 0.10, green: 0.52, blue: 0.50)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 2) {
                    Image(systemName: "link").font(.system(size: 4)).foregroundStyle(grey)
                    Text("news.ycombinator.com").font(.system(size: 4.5, weight: .medium)).foregroundStyle(.black).lineLimit(1).fixedSize()
                    Spacer(minLength: 0)
                    Image(systemName: "sparkles").font(.system(size: 4)).foregroundStyle(Color(red: 0.55, green: 0.45, blue: 0.90))
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 2) {
                        Circle().fill(grey).frame(width: 1.5, height: 1.5)
                        RoundedRectangle(cornerRadius: 1).fill(grey.opacity(0.7)).frame(width: 44, height: 2)
                    }
                    HStack(spacing: 2) {
                        Circle().fill(grey).frame(width: 1.5, height: 1.5)
                        RoundedRectangle(cornerRadius: 1).fill(grey.opacity(0.7)).frame(width: 50, height: 2)
                    }
                    HStack(spacing: 2) {
                        Circle().fill(grey).frame(width: 1.5, height: 1.5)
                        RoundedRectangle(cornerRadius: 1).fill(grey.opacity(0.7)).frame(width: 34, height: 2)
                    }
                }
                .padding(.top, 1)
            }
            .padding(.horizontal, 5).padding(.vertical, 4)
            .frame(width: 70)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white))
        }
    }
}

private struct Squiggle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let period: CGFloat = 9
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        var x: CGFloat = 0
        while x <= r.width {
            p.addLine(to: CGPoint(x: r.minX + x, y: r.midY + r.height / 2 * sin(2 * .pi * x / period)))
            x += 0.5
        }
        return p
    }
}

/// Arc's Max picture band (684 × ≈125, blue, some flowers, ending in a wavy edge) with Cra's mark and "Max" in the
/// middle (Victor, 12 Nov 2026), in the system's rounded face.
private struct MaxBanner: View {
    private static let blue = Color(.sRGB, red: 0.2, green: 0.235, blue: 1)
    private static let pink = Color(.sRGB, red: 1, green: 0.62, blue: 0.62)

    var body: some View {
        ZStack {
            Self.blue
            // Flowers round the edges, some cut by them, clear of the mark and the word.
            ForEach(Array([(-300, -8, 30.0), (-240, -38, 14.0), (-200, 28, 44.0), (-160, -30, 22.0), (165, 8, 20.0), (210, -30, 30.0), (275, 22, 24.0), (340, -26, 36.0)].enumerated()), id: \.offset) { _, f in
                Flower().fill(Self.pink).frame(width: f.2, height: f.2).offset(x: CGFloat(f.0), y: CGFloat(f.1))
            }
            HStack(spacing: 10) {
                BrandMark(size: 64)
                Text(L10n.tr("Max")).font(.system(size: 52, weight: .black, design: .rounded)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 0, x: 2, y: 2)
            }
            .offset(y: -3)
        }
        .frame(height: 125)
        .clipShape(SettingsScallopedBand())
        .accessibilityHidden(true)
    }
}

/// A flower of four lobes.
private struct Flower: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(rect.width, rect.height) * 0.28
        for (dx, dy) in [(0.0, -0.5), (0.5, 0.0), (0.0, 0.5), (-0.5, 0.0)] {
            p.addEllipse(in: CGRect(x: rect.midX + dx * rect.width * 0.55 - r, y: rect.midY + dy * rect.height * 0.55 - r, width: r * 2, height: r * 2))
        }
        return p
    }
}

/// Where the open Max page shows why its switches can't turn on, for `cra://debug?maxReason` (#1964): the reason sat under
/// the card's eleven features, below the window's bottom edge, so the greyed switches looked broken.
@MainActor
enum MaxReasonProbe {
    private(set) static var shown: (text: String, frame: CGRect)?
    static func set(_ text: String, _ frame: CGRect) { shown = (text, frame) }
    static func clear(_ text: String) { if shown?.text == text { shown = nil } }

    /// "max reason <label>: in view|out of view|none, <text>", the reason's place in a page `height` points tall.
    static func readout(_ label: String, height: CGFloat) -> String {
        guard let shown else { return "max reason \(label): none" }
        let place = shown.frame.minY >= 0 && shown.frame.maxY <= height ? "in view" : "out of view"
        return "max reason \(label): \(place) at \(Int(shown.frame.minY))-\(Int(shown.frame.maxY)) of \(Int(height)), \(shown.text)"
    }
}

private struct MaxReasonProbeModifier: ViewModifier {
    let text: String
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { MaxReasonProbe.set(text, $0) }
            .onDisappear { MaxReasonProbe.clear(text) }
    }
}

extension View {
    /// Records where this reason sits on the page for `MaxReasonProbe`.
    func maxReasonProbe(_ text: String) -> some View { modifier(MaxReasonProbeModifier(text: text)) }
}
