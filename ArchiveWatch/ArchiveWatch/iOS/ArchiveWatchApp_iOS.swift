#if os(iOS)
import SwiftUI
import SwiftData

@main
struct ArchiveWatchApp: App {
    @State private var store = AppStore()
    @State private var account = AccountStore()   // #11 Sign in with Apple (optional; gates sync)
    private let modelContainer: ModelContainer

    init() {
        URLCache.shared = URLCache(memoryCapacity: 64_000_000, diskCapacity: 400_000_000)
        modelContainer = Self.makeModelContainer()
        PublicDomainReminders.shared.start { IntentInbox.shared.request = .publicDomainDay }
    }

    var body: some Scene {
        WindowGroup {
            // Each window owns its navigation (IPAD-DESIGN §9.2).
            SceneRouterHost {
                RootView()
                    #if DEBUG && SHOTS
                    .shotsGallery()
                    #endif
                    .modifier(LibraryStoreWarning())
            }
                .environment(store)
                .environment(account)
                .preferredColorScheme(.dark)
                .task { await store.load() }
                // Downloads must be wired before any view reads one: this
                // re-attaches to transfers `nsurlsessiond` carried on while the
                // app was suspended or dead, and repairs rows whose file moved.
                .task { DownloadManager.shared.configure(container: modelContainer) }
                // Pull synced favorites/playlists/progress on launch — but ONLY when the
                // user has opted into sync by signing in (Decision 022: sign-in gates
                // sync). Don't touch CloudKit/XPC on a fresh, signed-out install.
                .task {
                    guard account.isSignedIn else { return }
                    await CloudKitSyncService.shared.sync(modelContainer.mainContext)
                }
                // Deep links + Universal Links. archivewatch:// surprise/random/item
                // routes go through the IntentInbox (same path Siri uses); https item
                // links resolve directly.
                // An https item/series link goes through the SAME inbox as the
                // scheme, never straight to the router: a QR scanned from a TV
                // opens the app COLD, and `store.item(id)` is nil until the
                // catalog is up — so the film was dropped and only the app
                // opened (owner, 2026-09-06). The inbox holds the request until
                // RootView can resolve it (it re-tries on every catalog swap).
                .onOpenURL { url in
                    if let request = IntentInbox.request(for: url) {
                        IntentInbox.shared.request = request
                    } else if let id = DeepLink.itemID(from: url) {
                        IntentInbox.shared.request = .openItem(id)
                    }
                }
                // Handoff from another device's film page (the same inbox, for
                // the same cold-start reason as a link).
                .onContinueUserActivity(ArchiveHandoff.viewing) { activity in
                    if let url = activity.webpageURL, let id = DeepLink.itemID(from: url) {
                        IntentInbox.shared.request = .openItem(id)
                    }
                }
        }
        .modelContainer(modelContainer)
        .commands {
            SettingsCommands_iOS()
            GoCommands_iOS(store: store)
            FilmCommands_iOS()
            HelpCommands_iOS()
        }
        // The system relaunches the app in the background when a download
        // finishes; this is where SwiftUI hands that event over. Recreating the
        // session inside `handleBackgroundEvents` is what replays the delegate
        // callbacks, so a film that completed while the app was dead is on disk
        // and in the Library by the time the viewer next opens it.
        .backgroundTask(.urlSession(DownloadManager.sessionIdentifier)) {
            await DownloadManager.shared.handleBackgroundEvents()
        }

        // A film in its own window (IPAD-DESIGN §9.1), opened by archiveID.
        WindowGroup(id: FilmWindow.id, for: String.self) { $archiveID in
            SceneRouterHost { FilmWindow(archiveID: archiveID) }
                .environment(store)
                .environment(account)
                .preferredColorScheme(.dark)
                .task { await store.load() }
        }
        .modelContainer(modelContainer)
    }

    // SwiftData store in the App Group container (shared with future widgets), then
    // the platform default, then in-memory — so the app always launches. Manual
    // CloudKit sync (cloudKitDatabase: .none) reuses the tvOS CloudKitSyncService,
    // so an iPhone signed into the same iCloud account syncs WITH the Apple TV.
    private static func makeModelContainer() -> ModelContainer {
        // DownloadedFilm is registered here but NOT synced — it names a file on
        // this device (iOS-DESIGN §9.7, Decision 099).
        let schema = Schema([WatchProgress.self, Favorite.self, Playlist.self,
                             UserChannel.self, ChannelArrangement.self, Tombstone.self, VideoClip.self,
                             DownloadedFilm.self])
        #if SHOTS
        return LibraryStore.open(schema, [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true,
                                                            cloudKitDatabase: .none)])
        #else
        let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        return LibraryStore.open(schema, [config])
        #endif
    }
}

/// Gives the window it wraps its own Router and publishes it to the menu bar.
struct SceneRouterHost<Content: View>: View {
    @State private var router = Router()
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .environment(router)
            .focusedSceneValue(\.sceneRouter, router)
    }
}

/// One film's Detail in a window of its own; the window is named for the film.
struct FilmWindow: View {
    static let id = "film"
    let archiveID: String?
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.homePath) {
            Group {
                if let archiveID, let item = store.item(archiveID) {
                    DetailView(item: item)
                        .navigationTitle(item.title)
                } else if store.isReady {
                    ContentUnavailableView("This film is not in the catalog", systemImage: "film")
                } else {
                    ProgressView()
                }
            }
            .withItemDestination()
        }
        .presentsShareSheet()
        .onAppear { router.isFilmWindow = true }
    }
}

enum DeepLink {
    /// archivewatch://item/{id} or https://…/item/{id}
    /// `/item/<archiveID>` → the id; `/series/<slug>` → `series:<slug>`, the
    /// catalog's series-card id (the same rule the Android App Link uses).
    static func itemID(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if let i = parts.firstIndex(of: "item"), i + 1 < parts.count { return parts[i + 1] }
        if let i = parts.firstIndex(of: "series"), i + 1 < parts.count { return "series:" + parts[i + 1] }
        if url.host == "item", let id = parts.first { return id }
        if url.host == "series", let slug = parts.first { return "series:" + slug }
        return nil
    }
}

#endif
