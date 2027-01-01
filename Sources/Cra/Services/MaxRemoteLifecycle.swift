/// Install the fork's cancellation hooks before group services take their first snapshot.
/// The first snapshot has no grants. When the background read finishes, the normal
/// change observer establishes a baseline for the restored permissions.
@MainActor
enum MaxRemoteLifecycle {
    static func restore(for store: SidebarStore) {
        TidyTabsService.shared.groupsUnavailable = {
            TidyGroupNamesService.shared.cancelAll()
            GroupAutoColorService.shared.cancelAll()
            GroupEmojiService.shared.cancelAll()
        }
        // SidebarStore notifies synchronously, including a master switch or a settings replacement.
        // Track just the two disable edges, without keeping the store or a full settings copy alive.
        var titles = store.settings.responsiveTabTitles
        var links = store.settings.instantLinks
        store.onChange.append { [weak store] in
            guard let store else { return }
            let wasTitles = titles, wasLinks = links
            titles = store.settings.responsiveTabTitles
            links = store.settings.instantLinks
            if wasTitles && !titles { ResponsiveTitles.sharedIfInitialized?.reset() }
            if wasLinks && !links { InstantLinksService.shared.cancelAll() }
        }
        MaxRemotePreferences.shared.restore()
    }

    static func observeChanges(refreshGroups: @escaping () -> Void) {
        MaxRemote.shared.onChange = {
            TidyTabsService.shared.remoteConfigurationChanged()
            InstantLinksService.shared.cancelAll()
            ResponsiveTitles.sharedIfInitialized?.configurationChanged()
            // A newly authorized service should start with the groups already present as its baseline.
            refreshGroups()
        }
    }
}
