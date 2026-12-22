#if os(tvOS)
import SwiftUI
import SwiftData

// Top-level shell. Uses tvOS 26's native TabView with
// .sidebarAdaptable — Apple's own adaptive sidebar. This is the only
// navigation pattern where tvOS's focus engine reliably lets you walk
// back and forth between the sidebar and the content with arrow keys.
// Every custom attempt broke that traversal in a different way.
//
// Each Tab hosts a NavigationStack bound to a path on the Router, so:
//   • Pushing a DetailView or filtered BrowseView appends to the
//     current tab's path via .navigationDestination(for:).
//   • Pressing Back on the Siri Remote pops naturally.
//   • NavigationStack preserves the underlying view's scroll + focus
//     state when popping — no custom state persistence to manage.
//   • Switching tabs and returning restores that tab's exact spot.


#if DEBUG
extension RootView {
    /// Ask the signed-in token several questions and print every answer.
    /// Reads only — nothing here creates anything on the host's channel, and
    /// the token itself is never logged.
    static func probeYouTube() async {
        guard StudioPlatformAuth.isSignedIn(.youtube) else {
            awdiag("AWPROBE not signed in to YouTube"); return
        }
        let calls: [(String, String)] = [
            ("channel-status", "channels?part=status,contentDetails,auditDetails&mine=true"),
            ("channel-status-only", "channels?part=status&mine=true"),
            ("liveBroadcasts", "liveBroadcasts?part=id&mine=true"),
            ("liveStreams",    "liveStreams?part=id&mine=true"),
        ]
        for (name, path) in calls {
            do {
                let body = try await StudioPlatformAuth.youTubeRawGET(path)
                awdiag("AWPROBE %@ -> %@", name, String(body.prefix(600)))
            } catch {
                awdiag("AWPROBE %@ FAILED %@", name, String(describing: error))
            }
        }
    }
}
#endif

struct RootView: View {
    #if DEBUG
    static var harnessTypeSize: DynamicTypeSize? {
        switch ProcessInfo.processInfo.environment["AW_TYPE_SIZE"] {
        case "xxxLarge": .xxxLarge
        case "accessibility2": .accessibility2
        case "accessibility5": .accessibility5
        default: nil
        }
    }
    #endif
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    private let inbox = IntentInbox.shared

    // #83 idle screensaver. Opt-in (store.screensaverIdleEnabled) and gated on
    // !isPlayingVideo so it can NEVER appear over a video. Counts 30s ticks of
    // low activity; resets on tab switch, scene change, or playback start/stop.
    /// A reference, so that counting does not redraw the app.
    private final class IdleClock { var seconds = 0 }
    @State private var idle = IdleClock()
    @State private var showSaver = false
    // Screenshot/dev affordance only (AW_START_CHANNEL): opens a channel-context
    // player to verify the VHS overlay over live video. No-op in production.
    @State private var devChannelItems: [Catalog.Item] = []
    @State private var showDevChannel = false
    @State private var showCaptionDiag = false
    /// tvOS-DESIGN §2.1a: false until the shell is on screen. A path set on a tab's NavigationStack before the
    /// launch-focus host appeared left Home in the focus tree under the pushed page, so launch links and doors wait.
    @State private var shellReady = false
    #if DEBUG
    /// Harness door: AW_IDLE=<seconds> turns the idle screensaver on, that soon.
    private static let idleDoor = ProcessInfo.processInfo.environment["AW_IDLE"].flatMap(Int.init)
    #else
    private static let idleDoor: Int? = nil
    #endif
    private let idleThreshold = idleDoor ?? 300   // 5 minutes

    var body: some View {
        // Tabs are split into builder groups; one 12-tab TabView closure trips the
        // SwiftUI type-checker's "unable to type-check in reasonable time" limit.
        // #17: feeds completed + in-progress IDs into the store. Mounted at the
        // ROOT, not inside Home — watched state is a badge on every poster now
        // (owner, 2026-08-17), so a launch that lands on any other tab must
        // still have it. It used to live in HomeView, where it only had to be
        // right for Home's hide-watched filter; opening Library directly left
        // the set empty and every finished film looked unwatched.
        shell
        .preferredColorScheme(.dark)
        #if DEBUG
        // Harness door: AW_TYPE_SIZE renders the app at that Text Size (tvOS 27
        // Dynamic Type) without touching the television's settings.
        .dynamicTypeSize(Self.harnessTypeSize.map { $0 ... $0 } ?? (.xSmall ... .accessibility5))
        #endif
        .overlay { WatchedHomeSync() }
        // Keeps the Top Shelf snapshot (App Group) in sync with the
        // catalog + watch progress. No-ops until the App Group exists.
        .background { TopShelfUpdater() }
        // Siri / Shortcuts requests (Decision 015). Handle one set before
        // we appeared (cold launch via "Hey Siri…") and any set while live.
        .task { handleIntent(inbox.request) }
        .onChange(of: shellReady) { _, _ in handleIntent(inbox.request) }
        // DEBUG door for MOVING THE TOKEN between Google accounts/channels.
        //
        // Google offers its Brand Account chooser only at CONSENT, and an app
        // cannot switch a host's channel afterwards — so the only way to change
        // which identity the television broadcasts as is to sign out and
        // consent again. This presses nothing on the host's behalf: it clears
        // the stored token and PRESENTS Apple's hand-off; a human approves on
        // their own phone and picks the channel there.
        //
        // IT LIVES HERE, NOT ON THE GO-LIVE SHEET, and both halves of that were
        // learned the hard way. Presented while the film autoplays, the session
        // dies with kInvalidatedErr ("View service invalidated before
        // completing") about ten seconds in, because the view hierarchy moves
        // underneath it. Presented WITHOUT autoplay, the go-live sheet never
        // appears at all and the door never runs — the owner got no prompt
        // whatsoever. The root view is on screen either way.
        #if DEBUG
        // `AW_ROOM_JOIN=<code>` with AW_START_ITEM + AW_AUTOPLAY: join a room
        // the way the join grid hands it over (RoomJoinTV), so an Apple TV
        // guest can be run without a remote — the iOS and macOS doors' twin.
        .task {
            let env = ProcessInfo.processInfo.environment
            if let code = env["AW_ROOM_JOIN"], !code.isEmpty {
                RoomJoinTV.shared.pending = code
                RoomJoinTV.shared.pendingFilm = env["AW_START_ITEM"]
                // The door drives the product's chain (Decision 133): read the
                // room so the player built next plays the HOST's copy.
                _ = await StudioRoomCopy.prime(code: code)
                awdiag("AWFOLLOW door will join room %@", code)
            }
        }
        #endif
        .task {
            #if DEBUG
            let authDoor = StudioDoors.authDoor
            // Unconditional, one line, DEBUG only: says whether this task runs
            // at all and WHAT it saw. Added because two delivery channels failed
            // in a row and the difference between "the door is shut" and "the
            // task never ran" is invisible without it.
            // PROBE: ask the token what it can actually do, before changing
            // anything. The owner has had live streaming enabled on this
            // channel for days and YouTube still answers
            // `liveStreamingNotEnabled`, which is a documented case of that
            // error not reflecting the real state. One reason code is not a
            // diagnosis, so this asks several endpoints and prints each answer.
            if authDoor == "probe-youtube" {
                await Self.probeYouTube()
                return
            }

            if await StudioDoors.runStateProbeIfAsked() { return }

            guard authDoor == "resignin-youtube" else { return }
            StudioPlatformAuth.signOut(.youtube)
            awdiag("AWAUTH signed out of YouTube; signedIn now=%@",
                   StudioPlatformAuth.isSignedIn(.youtube) ? "true" : "false")
            do {
                awdiag("AWAUTH presenting YouTube sign-in — approve on a nearby phone, "
                       + "and CHOOSE THE CHANNEL when Google offers the account list")
                try await StudioPlatformAuth.signInToYouTube()
                awdiag("AWAUTH YouTube sign-in returned; signedIn=%@",
                       StudioPlatformAuth.isSignedIn(.youtube) ? "true" : "false")
                if let who = try? await StudioPlatformAuth.youTubeAccount() {
                    awdiag("AWAUTH token now resolves to id=%@ title=%@", who.id, who.title)
                }
                awdiag("AWAUTH readiness now=%@",
                       String(describing: try? await StudioPlatformAuth.readiness(for: .youtube)))
            } catch {
                awdiag("AWAUTH YouTube sign-in FAILED: %@", String(describing: error))
            }
            #endif
        }
        // Ask once whether this device has speech models at all — an Apple TV
        // ships the API and none of the assets, and the app must not claim
        // otherwise (see CaptionCapability).
        .task { CaptionCapability.shared.probe() }
        .onChange(of: inbox.request) { _, req in handleIntent(req) }
        // #11: best-effort CloudKit sync on launch (no-ops until the entitlement
        // is configured — CloudSync.entitlementConfigured).
        .task { await CloudKitSyncService.shared.sync(modelContext) }
        // Screenshot/dev affordance: `AW_START_ITEM=<archiveID>` deep-opens that
        // item's Detail once the DB is ready; add `AW_AUTOPLAY=1` to also start
        // playback, which is how the Top Shelf's Play route is exercised on a
        // simulator (`simctl openurl` raises a system "Open in…?" prompt that
        // needs a Simulator GUI to dismiss). Both unset in production (no-op).
        .task(id: shellReady) {
            guard shellReady else { return }
            // `AW_START_TAB=<tab>` lands directly on a tab, the tvOS twin of the
            // macOS hook. Verifying a Library change otherwise means driving the
            // sidebar blind over the remote, and the standing rule here is that
            // the glass is the test — so the harness needs to reach a surface
            // without depending on focus luck. Unset in production (no-op).
            // `AW_OPEN_COLLECTION=<id>` opens that collection's page (the iOS
            // door's twin), for checking a collection page on the glass.
            if let cid = ProcessInfo.processInfo.environment["AW_OPEN_COLLECTION"] {
                router.tab = .collections
                router.push(BrowseFilter(collection: cid))
            }
            if let raw = ProcessInfo.processInfo.environment["AW_START_TAB"],
               let tab = Router.Tab(rawValue: raw) {
                router.tab = tab
            }
            // `AW_SET_TRANSCRIBE=1|0` sets the transcribe-when-missing default
            // deterministically. The Settings toggle proved undrivable by
            // remote presses (three warmed selects on the focused row, fresh
            // reboot included, never flipped it) and a harness that cannot
            // restore state it disturbed is a harness that lies. Unset in
            // production (no-op).
            if let v = ProcessInfo.processInfo.environment["AW_SET_TRANSCRIBE"] {
                LiveCaptions.transcribeWhenMissing = (v == "1")
                awdiag("[AWCAP] transcribeWhenMissing set to %@ via env", v)
            }
            #if DEBUG
            PlaylistTestDoor.sweep(modelContext)
            if let list = PlaylistTestDoor.makeList(modelContext) {
                router.tab = .favorites
                router.favoritesPath.append(PlaylistRoute(id: list))
            }
            #endif
            guard let id = ProcessInfo.processInfo.environment["AW_START_ITEM"] else { return }
            openDeepLinkedItem(
                id, autoplay: ProcessInfo.processInfo.environment["AW_AUTOPLAY"] == "1")
        }
        // Dev affordance: `AW_CAPTION_DIAG=1` runs the caption probe at launch
        // with every line printed to stdout — which, with the app launched via
        // `devicectl device process launch --console`, makes a paired Apple TV
        // readable from the development Mac. That closes the gap this bug
        // lived in: three caption fixes shipped on Mac-only evidence because
        // the one device that could falsify them had no readable console.
        // The diagnostics UI is PRESENTED, not just run: the first headless
        // run couldn't rule out generation being gated on active rendering,
        // and the visible player makes the probe match real playback anyway.
        // Unset in production (no-op).
        .task {
            guard ProcessInfo.processInfo.environment["AW_CAPTION_DIAG"] == "1" else { return }
            showCaptionDiag = true
            try? await Task.sleep(nanoseconds: 1_000_000_000)   // let the cover land
            await CaptionDiagnostics.shared.run()
        }
        // Dev affordance: `AW_UI_AUDIT=1` exercises every tab's data spine,
        // every Browse facet/sort, and every Settings toggle's consumption,
        // printing PASS/FAIL per check — the T1 tier of docs/TVOS-AUDIT.md,
        // read from the dev Mac via `devicectl launch --console`. Unset in
        // production (no-op).
        .task {
            guard FunctionalAudit.enabled else { return }
            await FunctionalAudit.run(store: store)
        }
        // Dev affordance: `AW_STUDIO_LAB=1` measures Watch Together Studio's
        // decode + composite + encode chain on THIS box and publishes it to
        // AW_STUDIO_DEST, printing a line a second (docs/WATCH-TOGETHER.md
        // §8.2). The Apple TV is a Studio target via Continuity Camera, and
        // the 2nd-generation unit is the hardware floor. No-op in production.
        .task {
            guard StudioLab.enabled else { return }
            await StudioLab.run()
        }
        .fullScreenCover(isPresented: $showCaptionDiag) { CaptionDiagnosticsView() }
        // Screenshot/dev affordance: `AW_START_MODE=kids|party|saver` lands on that
        // immersive tab once the catalog is ready (`saver` also opens the running
        // screensaver directly). Unset in production (no-op).
        .task(id: shellReady) {
            guard shellReady, let m = ProcessInfo.processInfo.environment["AW_START_MODE"] else { return }
            let route: ModeRoute? = ["kids": .cartoons, "party": .party, "saver": .saver][m]
            guard let route else { return }
            for _ in 0..<150 {
                if store.isReady {
                    router.tab = .surprise
                    router.push(route)
                    if m == "saver" { showSaver = true }
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        // Screenshot/dev affordance: `AW_START_CHANNEL` opens a channel-context
        // player (VHS overlay over live video) once the DB is ready. No-op in prod.
        .task {
            guard ProcessInfo.processInfo.environment["AW_START_CHANNEL"] != nil else { return }
            for _ in 0..<150 {
                if store.isReady {
                    let items = store.dbBrowse(contentType: "feature-film", sort: .popular, limit: 12)
                        .filter { $0.videoURLParsed != nil }
                    if !items.isEmpty { devChannelItems = items; showDevChannel = true; return }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .fullScreenCover(isPresented: $showDevChannel) {
            if let screen = PlayerScreen(lineup: devChannelItems, channelContext: true) {
                screen
            }
        }
        // #83 idle screensaver (opt-in, never over playback).
        .fullScreenCover(isPresented: $showSaver) { ScreensaverView() }
        // Native structured-concurrency idle tick (replaces a Combine Timer.publish): cancelled on
        // disappear; reads observable/@State live each iteration. The reset onChanges below still zero
        // the counter on any activity.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { break }
                guard store.screensaverIdleEnabled || Self.idleDoor != nil, !store.isPlayingVideo,
                      // Not scenePhase: this closure keeps the value it had at launch,
                      // "inactive", and the screensaver never came.
                      UIApplication.shared.applicationState == .active, !showSaver else { idle.seconds = 0; continue }
                idle.seconds += 30
                if idle.seconds >= idleThreshold { idle.seconds = 0; showSaver = true }
            }
        }
        // Any press or swipe on the remote is someone being here: only a change
        // of tab had counted, so five minutes of browsing was an empty room.
        .background { RemoteActivity { idle.seconds = 0 } }
        .onChange(of: router.tab) { _, _ in idle.seconds = 0 }
        .onChange(of: store.isPlayingVideo) { _, _ in idle.seconds = 0 }
        .onChange(of: scenePhase) { _, _ in idle.seconds = 0 }
        .onChange(of: showSaver) { _, shown in if !shown { idle.seconds = 0 } }
    }

    /// tvOS-DESIGN §2.1a: the system sidebar, hosted so launch focus can be handed to Home.
    /// AW_LAUNCH_FOCUS=system (measurement only) leaves the bare TabView, the negative control.
    @ViewBuilder private var shell: some View {
        if LaunchDiag.systemSidebar {
            tabs.onAppear { shellReady = true }
        } else {
            SidebarLaunchFocusHost(onAppear: { shellReady = true }) { tabs }.ignoresSafeArea()
        }
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            browseTabs
            libraryTabs
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    /// Route a Siri/Shortcuts request into the live navigation state.
    private func handleIntent(_ request: IntentInbox.Request?) {
        guard shellReady, let request else { return }
        switch request {
        case .surprise:
            router.surprisePath = NavigationPath()
            router.tab = .surprise
        case .randomFilm:
            if let film = store.dbRandomFeatureFilm() {
                router.homePath = NavigationPath()
                router.tab = .home
                router.homePath.append(film)
            }
        case .publicDomainDay:
            router.tab = .home
            router.homePath = NavigationPath()
            router.homePath.append(PublicDomainRoute())
        case .randomCategory:
            if let category = store.featured?.categories.randomElement() {
                router.browsePath = NavigationPath()
                router.tab = .browse
                router.browsePath.append(BrowseFilter(category: category.id))
            }
        case .openItem(let id):
            openDeepLinkedItem(id, autoplay: false)
        case .playItem(let id):
            openDeepLinkedItem(id, autoplay: true)
        case .openSharedList(let shared):
            // No catalogue wait and no retry, unlike a deep-linked ITEM: the
            // playlist travelled inside the link, so there is nothing to
            // resolve before showing it. The films inside resolve one by one as
            // the catalogue fills, and the view re-reads them when it swaps.
            // `.favorites` is the tab the sidebar labels "Library" — the case
            // name predates the label.
            router.favoritesPath = NavigationPath()
            router.tab = .favorites
            router.favoritesPath.append(SharedListRoute(name: shared.name,
                                                        archiveIDs: shared.archiveIDs))
        }
        inbox.request = nil
    }

    /// Open a title arriving from a deep link (Top Shelf tap, Handoff, Siri).
    ///
    /// Retries while the full catalog swaps in: a cold launch paints from the
    /// lean bundled seed, which holds only a few thousand of the ~40k titles, so
    /// resolving once would silently drop the tap for most of the catalog and
    /// look exactly like a broken tile.
    private func openDeepLinkedItem(_ id: String, autoplay: Bool) {
        func land(_ item: Catalog.Item) {
            if autoplay { router.autoplayItemID = item.archiveID }
            router.homePath = NavigationPath()
            router.tab = .home
            router.homePath.append(item)
        }
        if let item = store.dbItem(id) { land(item); return }
        // Wait for the CATALOG, not for a fixed time: a cold launch on a slow
        // link can take far longer than five seconds to swap the full DB in.
        // Each swap bumps dbGeneration; give up once the full catalog is open
        // and still has no such title, or after two minutes.
        Task {
            var seen = store.dbGeneration
            for _ in 0..<600 {
                try? await Task.sleep(for: .milliseconds(200))
                guard store.dbGeneration != seen else { continue }
                seen = store.dbGeneration
                if let item = store.dbItem(id) { land(item); return }
                let onSeed = store.dbPath.map { $0.hasSuffix("/seed.sqlite") } ?? true
                if !onSeed { return }
            }
        }
    }

    /// Sidebar tab selection always lands at that tab's root view.
    /// Three cases, all handled the same way — reset the incoming
    /// tab's NavigationPath:
    ///   • Switching tabs (old != new): clear both paths.
    ///   • Re-selecting the current tab while on a pushed view
    ///     (old == new): pop back to that tab's root — matches the
    ///     standard iOS/tvOS tab-bar convention where tapping the
    ///     current tab takes you to top.
    /// On tvOS, the TabView binding setter fires for both cases
    /// (same-value writes are not suppressed by SwiftUI here).
    @TabContentBuilder<Router.Tab>
    private var browseTabs: some TabContent<Router.Tab> {
        @Bindable var router = router
        Tab("Home", systemImage: "house.fill", value: Router.Tab.home) {
            NavigationStack(path: $router.homePath) { HomeView().attachDestinations() }
        }
        Tab("Movies", systemImage: "film.fill", value: Router.Tab.browse) {
            NavigationStack(path: $router.browsePath) { BrowseView().attachDestinations() }
        }
        Tab("TV Shows", systemImage: "tv.fill", value: Router.Tab.tvShows) {
            NavigationStack(path: $router.tvShowsPath) { TVShowsView().attachDestinations() }
        }
        Tab("Channels", systemImage: "play.tv.fill", value: Router.Tab.channels) {
            NavigationStack(path: $router.channelsPath) { ChannelsView().attachDestinations() }
        }
    }

    @TabContentBuilder<Router.Tab>
    private var libraryTabs: some TabContent<Router.Tab> {
        @Bindable var router = router
        Tab("Collections", systemImage: "square.stack.3d.up.fill", value: Router.Tab.collections) {
            NavigationStack(path: $router.collectionsPath) { CollectionsView().attachDestinations() }
        }
        Tab("Search", systemImage: "magnifyingglass", value: Router.Tab.search, role: .search) {
            NavigationStack(path: $router.searchPath) { SearchView().attachDestinations() }
        }
        Tab("Library", systemImage: "books.vertical.fill", value: Router.Tab.favorites) {
            NavigationStack(path: $router.favoritesPath) { FavoritesView().attachDestinations() }
        }
        Tab("Surprise", systemImage: "dice.fill", value: Router.Tab.surprise) {
            NavigationStack(path: $router.surprisePath) { SurpriseView().attachDestinations() }
        }
        // JOINING A ROOM NEEDS NO CAMERA (§11.10). Decision 132 removed the
        // Watch Together entry from devices that cannot HOST; a television is
        // the best device to JOIN from, which is a different question.
        Tab("Watch Together", systemImage: "person.2.wave.2.fill",
            value: Router.Tab.watchTogether) {
            NavigationStack { JoinRoomTV() }
        }
        Tab("Settings", systemImage: "gearshape.fill", value: Router.Tab.settings) {
            NavigationStack(path: $router.settingsPath) { SettingsView().attachDestinations() }
        }
    }

    private var tabSelection: Binding<Router.Tab> {
        Binding(
            get: { router.tab },
            set: { newTab in
                if newTab != router.tab {
                    resetPath(for: router.tab)
                }
                resetPath(for: newTab)
                router.tab = newTab
            }
        )
    }

    private func resetPath(for tab: Router.Tab) {
        switch tab {
        case .home:        router.homePath = NavigationPath()
        case .browse:      router.browsePath = NavigationPath()
        case .tvShows:     router.tvShowsPath = NavigationPath()
        case .channels:    router.channelsPath = NavigationPath()
        case .cartoons:    router.cartoonsPath = NavigationPath()
        case .party:       router.partyPath = NavigationPath()
        case .screensaver: router.screensaverPath = NavigationPath()
        case .collections: router.collectionsPath = NavigationPath()
        case .search:      router.searchPath = NavigationPath()
        case .favorites:   router.favoritesPath = NavigationPath()
        case .surprise:    router.surprisePath = NavigationPath()
        case .settings:    router.settingsPath = NavigationPath()
        // It has no stack of its own (see `Router.push`), so there is
        // nothing to reset — leaving Home's alone, which belongs to Home.
        case .watchTogether: break
        }
    }
}

extension View {
    func attachDestinations() -> some View {
        self
            .navigationDestination(for: Catalog.Item.self) { item in
                // Only real series cards (with a seriesID populated by the
                // exporter) route to SeriesDetailView for the lazy
                // /series/{seriesID}.json fetch. Individual tv-series-
                // classified items that fell out of clustering stay on
                // the regular DetailView and play as single items.
                if item.contentType == "tv-series" && item.seriesID != nil {
                    SeriesDetailView(seriesCard: item)
                } else {
                    DetailView(item: item)
                }
            }
            .navigationDestination(for: BrowseFilter.self) { filter in
                BrowseView(filter: filter)
            }
            .navigationDestination(for: PublicDomainRoute.self) { _ in
                PublicDomainView()
            }
            // Cartoons, Party Play and the cover-art wall open from Surprise,
            // as on every other platform (owner, 2026-09-28), not the sidebar.
            .navigationDestination(for: ModeRoute.self) { route in
                switch route {
                case .cartoons: KidsModeView()
                case .party:    PartyView()
                case .saver:    ScreensaverHomeView()
                }
            }
            .navigationDestination(for: PlaylistRoute.self) { route in
                PlaylistDetailView(playlistID: route.id)
            }
            .navigationDestination(for: SharedListRoute.self) { route in
                SharedListView(shared: route.shared)
            }
    }
}

// MARK: - Launch diagnostics (env-gated; a Release build reads it too)

/// AW_LAUNCH_DIAG=1: every focus move is written with the milliseconds since the process
/// started (`AWFOCUS`), and players start muted. Without the variable nothing happens.
nonisolated enum LaunchDiag {
    static let enabled = ProcessInfo.processInfo.environment["AW_LAUNCH_DIAG"] == "1"
    static let systemSidebar = ProcessInfo.processInfo.environment["AW_LAUNCH_FOCUS"] == "system"

    private static let started: Date? = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return nil }
        let t = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }()

    static func mark(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        awdiag("AWFOCUS %d %@", Int(Date().timeIntervalSince(started ?? Date()) * 1000), message())
    }

    static func watchFocus() {
        guard enabled else { return }
        NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main) { note in
            let box = SidebarLaunchNote(note)
            MainActor.assumeIsolated {
                let context = box.value.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
                let item = context?.nextFocusedItem
                let label = (item as? UIView)?.accessibilityLabel ?? ""
                mark("update \(item.map { String(describing: type(of: $0)) } ?? "nil") \(label)")
            }
        }
    }
}

// MARK: - Launch focus (tvOS-DESIGN §2.1a)

/// The TabView inside a hosting controller that can answer the focus engine at launch. tvOS hands the
/// `sidebarAdaptable` sidebar first focus, and while the sidebar is open Home's items are not in the focus tree, so no
/// SwiftUI focus API reaches them; the sidebar keeps focus about 8 s, until its own timer. UIKit honors a focus request
/// only from an environment containing the focused item; this controller contains the sidebar and Home, so the moment
/// the sidebar takes focus without a press it names Home's `SidebarLaunchAnchor` as its preferred environment for one
/// update. Focus in the content collapses the sidebar into its pill, and the anchor hands focus to Home's default.
struct SidebarLaunchFocusHost<Content: View>: UIViewControllerRepresentable {
    @Environment(\.self) private var environment
    let onAppear: () -> Void
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> SidebarLaunchFocusController {
        let controller = SidebarLaunchFocusController(rootView: root())
        controller.onAppear = onAppear
        return controller
    }

    func updateUIViewController(_ controller: SidebarLaunchFocusController, context: Context) {
        controller.onAppear = onAppear
        controller.rootView = root()
    }

    private func root() -> AnyView {
        let source = environment
        return AnyView(content().transformEnvironment(\.self) { $0 = source })
    }
}

private nonisolated struct SidebarLaunchNote: @unchecked Sendable {
    let value: Notification
    init(_ value: Notification) { self.value = value }
}

final class SidebarLaunchFocusController: UIHostingController<AnyView> {
    private weak var preferred: (any UIFocusEnvironment)?
    private var observer: (any NSObjectProtocol)?
    private var retries: Task<Void, Never>?
    private var finished = false
    var onAppear: (() -> Void)?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onAppear?()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        preferred.map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        observer = NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil,
                                                          queue: .main) { [weak self] note in
            let box = SidebarLaunchNote(note)
            MainActor.assumeIsolated { self?.focusDidUpdate(box.value) }
        }
        // The hand-off is for launch only: past 5 s the sidebar keeps whatever the system gives it.
        retries = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.finish("timeout")
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) { finish("menu") }
        super.pressesBegan(presses, with: event)
    }

    private func focusDidUpdate(_ note: Notification) {
        guard !finished, let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext,
              let next = context.nextFocusedItem else { return }
        // A swipe has a heading; the system's own launch focus has none.
        if !context.focusHeading.isEmpty { finish("swipe"); return }
        if Self.inSidebar(next) {
            DispatchQueue.main.async { [weak self] in self?.takeBack() }
        } else if !(next is SidebarLaunchAnchor.View) {
            finish("content")
        }
    }

    private func takeBack(attempt: Int = 1) {
        guard !finished, let window = view.window, let system = UIFocusSystem.focusSystem(for: window),
              let focused = system.focusedItem, Self.inSidebar(focused) else { return }
        guard let anchor = SidebarLaunchAnchor.View.current, anchor.window === window, anchor.holds else {
            finish("no anchor")
            return
        }
        preferred = anchor
        system.requestFocusUpdate(to: self)
        system.updateFocusIfNeeded()
        preferred = nil
        let held = system.focusedItem === anchor
        LaunchDiag.mark("launchfocus.takeback \(attempt) held=\(held)")
        if !held, attempt < 20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.takeBack(attempt: attempt + 1) }
        }
    }

    private func finish(_ why: String) {
        guard !finished else { return }
        finished = true
        SidebarLaunchAnchor.View.launchOver = true
        retries?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        SidebarLaunchAnchor.View.current?.release()
        LaunchDiag.mark("launchfocus.done \(why)")
    }

    private static func inSidebar(_ item: any UIFocusItem) -> Bool {
        var environment: (any UIFocusEnvironment)? = item
        while let current = environment {
            if current is UICollectionView { return true }
            environment = current.parentFocusEnvironment
        }
        return false
    }
}

/// A plain view behind Home (and behind Detail, for a launch straight into one) that holds focus once, at launch, for `SidebarLaunchFocusController`: focus here collapses
/// the sidebar and puts Home's items in the focus tree, and `onHeld` (Home's FocusState) moves focus to its default.
/// It is never focusable again after that, and it draws nothing.
struct SidebarLaunchAnchor: UIViewRepresentable {
    let onHeld: () -> Void

    final class View: UIView {
        static weak var current: View?
        /// Set when the launch hand-off ends: an anchor made after that (a Detail pushed later) never holds.
        static var launchOver = false
        private(set) var holds = !View.launchOver
        var onHeld: (() -> Void)?
        private var handing: Task<Void, Never>?

        override var canBecomeFocused: Bool { holds && !View.launchOver }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil, holds { View.current = self }
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            if context.nextFocusedItem === self {
                // Home may still be drawing its first frame: ask again until focus has moved on.
                handing = Task { @MainActor [weak self] in
                    for _ in 0..<50 {
                        guard let self, self.isFocused else { return }
                        self.onHeld?()
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
            } else if context.previouslyFocusedItem === self {
                release()
            }
        }

        func release() {
            handing?.cancel()
            guard holds else { return }
            holds = false
            if isFocused { setNeedsFocusUpdate() }
        }
    }

    func makeUIView(context: Context) -> View {
        let view = View()
        view.onHeld = onHeld
        return view
    }

    func updateUIView(_ view: View, context: Context) {
        view.onHeld = onHeld
    }
}
/// Hears every press and swipe on the remote without taking any.
private struct RemoteActivity: UIViewRepresentable {
    let heard: () -> Void

    func makeUIView(context: Context) -> Probe { Probe(heard) }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        private let listener: Listener
        init(_ heard: @escaping () -> Void) {
            listener = Listener(heard)
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        @available(*, unavailable) required init?(coder: NSCoder) { nil }
        override func willMove(toWindow new: UIWindow?) {
            window?.removeGestureRecognizer(listener)
            new?.addGestureRecognizer(listener)
        }
    }

    final class Listener: UIGestureRecognizer {
        private let heard: () -> Void
        init(_ heard: @escaping () -> Void) {
            self.heard = heard
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            allowedPressTypes = [UIPress.PressType.upArrow, .downArrow, .leftArrow, .rightArrow, .select, .menu, .playPause]
                .map { NSNumber(value: $0.rawValue) }
        }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) { heard(); state = .failed }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { heard(); state = .failed }
    }
}
#endif
