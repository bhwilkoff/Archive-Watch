#if os(tvOS)
import SwiftUI
import SwiftData

@main
struct ArchiveWatchApp: App {
    @State private var store = AppStore()
    @State private var router = Router()
    @State private var account = AccountStore()   // #11 Sign in with Apple
    private let modelContainer: ModelContainer

    init() {
        // Session separator for the diag file: multiple launches append when
        // pulls race truncation, and unattributed sessions cost a proof.
        awdiag("AWLIFE LAUNCH %@ pid=%d",
               Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?",
               ProcessInfo.processInfo.processIdentifier)
        LaunchDiag.watchFocus()
        URLCache.shared = URLCache(
            memoryCapacity: 100_000_000,
            diskCapacity: 500_000_000
        )
        modelContainer = Self.makeModelContainer()
    }

    var body: some Scene {
        WindowGroup {
            // AW_BARE_PLAYER=<url>: play that URL and start NOTHING else --
            // no store, no router, no account, no catalog, no sync. See
            // BareAudioProbe for why this control exists.
            if let raw = ProcessInfo.processInfo.environment["AW_BARE_PLAYER"],
               let u = URL(string: raw) {
                BareAudioProbe(url: u)
            } else {
                ContentView()
                    #if DEBUG && SHOTS
                    .shotsGallery()
                    #endif
                    .modifier(LibraryStoreWarning())
                    .environment(store)
                    .environment(router)
                    .environment(account)
                    // AW_FRAME_TRACE=1 samples the render loop, so "very,
                    // very slow" on an older Apple TV can be MEASURED rather
                    // than argued about. Off otherwise, and free when off.
                    .task { FrameTrace.shared.start(label: "app") }
                    // AVKit reaches MediaPlayer on the MAIN thread the moment
                    // a player view enters the window, and a cold mediaremoted
                    // there is a 0x8BADF00D watchdog kill. Pay for it here.
                    .task { NowPlayingWarmup.start() }
            }
        }
        .modelContainer(modelContainer)
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run()
        }
    }

    // SwiftData's default store lives in Application Support, which tvOS does
    // not let apps write to (it crashes on device with a permission error).
    // Prefer the App Group container — writable, persistent, and shared with
    // the Top Shelf extension — then fall back to the platform-default
    // location (Caches on tvOS), and finally to an in-memory store so the app
    // always launches.
    private static func makeModelContainer() -> ModelContainer {
        let schema = Schema([ContentItem.self, WatchProgress.self, Favorite.self,
                             Playlist.self, UserChannel.self, ChannelArrangement.self, Tombstone.self])
        // cloudKitDatabase: .none is REQUIRED. Once the app carries the iCloud
        // entitlement, SwiftData otherwise tries to AUTO-mirror the store to
        // CloudKit (.automatic) — which crashes at store load because our models
        // use @Attribute(.unique) and non-optional fields, both unsupported by
        // CloudKit mirroring. We sync manually instead (CloudKitSyncService +
        // CKRecord), so the automatic mirror must be explicitly off.
        #if SHOTS
        return LibraryStore.open(schema, [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true,
                                                            cloudKitDatabase: .none)])
        #else
        return LibraryStore.open(schema, [
            ModelConfiguration(schema: schema,
                               groupContainer: .identifier(TopShelfSnapshot.appGroup),
                               cloudKitDatabase: .none),
            ModelConfiguration(schema: schema, cloudKitDatabase: .none),
        ])
        #endif
    }
}

#endif
