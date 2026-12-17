#if os(iOS)
import SwiftUI
import SwiftData

// Native iOS shell: a bottom TabView (iPhone). Each tab is a NavigationStack with a
// shared `navigationDestination` for Catalog.Item → Detail. Search is its own tab
// (`role: .search` on iOS 26). iPad adaptivity (NavigationSplitView) is Phase 2.
struct RootView: View {
    #if DEBUG
    static var harnessTypeSize: DynamicTypeSize? {
        switch ProcessInfo.processInfo.environment["AW_TYPE_SIZE"] {
        case "xxxLarge": .xxxLarge
        case "accessibility2": .accessibility2
        case "accessibility3": .accessibility3
        default: nil
        }
    }
    #endif
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(AccountStore.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @State private var startItemOpened = false
    private let inbox = IntentInbox.shared

    private let network = NetworkMonitor.shared

    var body: some View {
        // Listening starts at launch, not once the catalog is ready: a SharePlay
        // continuation COLD-LAUNCHES the app, and gating the listener behind
        // `store.isReady` left nobody listening during the loading screen.
        VStack(spacing: 0) {
            offlineBanner
            shell
        }
        // The Studio's DEBUG doors. iOS has its OWN root, and the auth door
        // lived only in the tvOS one — so on a phone it was not shut, it was
        // absent (StudioDoors).
        .task { _ = await StudioDoors.runStateProbeIfAsked() }
        #if DEBUG
        // `AW_ROOM_JOIN=<code>` with AW_START_ITEM + AW_AUTOPLAY: join a
        // Studio room the way the join sheet hands it over — the code waits
        // for the player, which consumes it when built.
        .task {
            if let code = ProcessInfo.processInfo.environment["AW_ROOM_JOIN"], !code.isEmpty {
                RoomJoin_iOS.shared.pending = code
                // The door drives the product's chain (Decision 133): read the
                // room so the player built next plays the HOST's copy.
                _ = await StudioRoomCopy.prime(code: code)
                awdiag("AWFOLLOW door will join room %@", code)
            }
        }
        #endif
        .task { WatchTogether.shared.listen() }
        .task { network.start() }
        // Dev affordance: `AW_STUDIO_LAB=1` measures Watch Together Studio's
        // chain on THIS phone and publishes it to AW_STUDIO_DEST, printing a
        // line a second (docs/WATCH-TOGETHER.md §8.2). No-op in production.
        .task {
            guard StudioLab.enabled else { return }
            await StudioLab.run()
        }
        // Dev affordance: `AW_GOLIVE_DEMO=<archiveID>` presents the Go Live
        // sheet on a real catalog item as soon as the catalog is ready, so the
        // sheet can be SEEN on the glass (`devicectl device capture
        // screenshot`) rather than merely compiled. No-op in production.
        .task(id: store.dbVersion) {
            guard let id = ProcessInfo.processInfo.environment["AW_GOLIVE_DEMO"],
                  !id.isEmpty, store.isReady else { return }
            goLiveDemoFilm = store.db?.itemsByIDs([id]).first
        }
        .sheet(item: $goLiveDemoFilm) { film in
            GoLiveSheet(film: film) { req in
                print("[AWGOLIVE] request platform=\(req.platform.rawValue) layout=\(req.layout.rawValue) title=\(req.title)")
            }
        }
        // Dev affordance: `AW_STUDIO_IOS=<archiveID>` with `AW_STUDIO_DEST`
        // starts the REAL Studio on the product's own path, so what the
        // engine does on a phone can be measured instead of inferred.
        //
        // It exists because everything measured on the iPhone so far came from
        // `StudioLab`, a debug screen that configures its own audio session
        // and its own destination — so the PRODUCT path had never run here.
        // A `.custom` destination needs no client id, which is what makes this
        // possible before the owner registers one. Gated on the rights audit
        // exactly as the sheet is: a door must not skip a gate the product
        // enforces. No-op in production.
        .task(id: store.dbVersion) {
            guard !studioDoorFired else { return }
            guard let id = ProcessInfo.processInfo.environment["AW_STUDIO_IOS"],
                  !id.isEmpty, store.isReady,
                  let dest = ProcessInfo.processInfo.environment["AW_STUDIO_DEST"],
                  let server = URL(string: dest),
                  let film = store.db?.itemsByIDs([id]).first else { return }
            if let why = StudioRights.refusal(rightsBucket: film.rightsBucket,
                                              contentType: film.contentType,
                                              year: film.year) {
                print("[AWSTUDIOIOS] refused: \(why)")
                return
            }
            studioDoorFired = true
            awdiag("AWSTUDIOIOS door requests the Studio for %@", film.archiveID)
            studioDoor = StudioDoorShow(film: film, request: GoLiveRequest(
                archiveID: film.archiveID, platform: .custom,
                title: film.title, category: "", privacy: .unlisted,
                layout: .corner, customServer: server,
                customKey: ProcessInfo.processInfo.environment["AW_STUDIO_KEY"] ?? "awbench"))
        }
        // THE FILM TRAVELS IN THE ITEM. The cover used to read a SECOND piece
        // of @State for the film, and a presentation closure can see that
        // state as it was before it was set — so the first presentation drew
        // nothing (a black screen, 2026-09-24) and only a later re-request,
        // after the film already existed, showed the Studio. That is what
        // made the iPhone proof harness look intermittent.
        .fullScreenCover(item: $studioDoor) { show in
            StudioPlayerContainer(item: show.film, request: show.request) {
                studioDoor = nil
            }
            .onAppear { awdiag("AWSTUDIOIOS door: the Studio is on screen") }
        }
        // Dev affordance: `AW_STUDIO_CONTROLS_DEMO=1` shows the live health
        // capsule over the shell and opens the controls sheet, so both can be
        // screenshot without a real broadcast. No-op in production.
        .overlay(alignment: .topLeading) {
            if studioControlsDemo {
                StudioHealthCapsule(health: demoHealth, filmFramesPerSecond: 0,
                                    cameraFramesPerSecond: 0) {
                    showStudioControls = true
                }
            }
        }
        .sheet(isPresented: $showStudioControls) {
            StudioControlsSheet(
                layout: $demoLayout, filmGain: $demoFilmGain, micGain: $demoMicGain,
                filmMuted: $demoFilmMuted, micMuted: $demoMicMuted,
                duckEnabled: $demoDuck,
                card: $demoCard, showLowerThird: $demoLowerThird,
                audio: demoAudio, health: demoHealth, filmFramesPerSecond: 0,
                cameraFramesPerSecond: 0,
                onEnd: { showStudioControls = false })
        }
        .task {
            guard studioControlsDemo else { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            showStudioControls = true
        }
    }

    @State private var goLiveDemoFilm: Catalog.Item?
    @State private var showStudioControls = false
    @State private var demoLayout: StudioLayout = .corner
    @State private var demoDuck = true
    @State private var demoFilmGain = 1.0
    @State private var demoMicGain = 1.0
    @State private var studioDoor: StudioDoorShow?
    /// One show per launch: a later catalog refresh must not open another.
    @State private var studioDoorFired = false
    @State private var demoFilmMuted = false
    @State private var demoMicMuted = false
    @State private var demoCard: StudioOverlay.Card?
    @State private var demoLowerThird = true

    private var studioControlsDemo: Bool {
        ProcessInfo.processInfo.environment["AW_STUDIO_CONTROLS_DEMO"] == "1"
    }
    /// Plausible live numbers, including the frozen-film case, so the capsule
    /// is judged in the state it exists to report.
    private var demoHealth: StudioHealth {
        var h = StudioHealth()
        h.isRunning = true
        h.programFramesEncoded = 30 * 47
        h.encodedBytes = 4_700_000 / 8 * 47
        h.thermalState = "fair"
        h.publisher.state = .publishing
        h.publisher.videoFramesDropped = 3
        return h
    }
    private var demoAudio: StudioAudioHealth {
        var a = StudioAudioHealth()
        a.filmLevel = 0.42
        a.micLevel = 0.61
        a.ducking = true
        return a
    }

    /// One slim bar, and only when there is no network (Decision 099).
    ///
    /// It says what still works rather than what broke: the catalog is a local
    /// SQLite file, so browsing, searching and every downloaded film carry on
    /// exactly as before — the only thing that cannot happen is streaming.
    /// Saying "no connection" alone would read as "the app is broken", which is
    /// the opposite of what this feature made true.
    @ViewBuilder private var offlineBanner: some View {
        if !network.isOnline {
            HStack(spacing: 8) {
                Image(systemName: "wifi.slash")
                Text("Offline — your downloads still play")
                    .font(.footnote.weight(.medium))
                Spacer(minLength: 0)
                Button("Downloads") { router.tab = .library }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(.orange.opacity(0.22))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // IPAD-DESIGN §10: the phone's five tabs, then the sidebar's places. The
    // places are hidden from the tab bar and the Browse/Library roots from the
    // sidebar, so the iPhone's bar is exactly what it was.
    @TabContentBuilder<Router.Tab>
    private var phoneTabs: some TabContent<Router.Tab> {
        @Bindable var router = router
        Tab(Router.Tab.home.title, systemImage: Router.Tab.home.systemImage, value: Router.Tab.home) {
            Deferred {
                NavigationStack(path: $router.homePath) { HomeView().withItemDestination() }
                .tracksStack(.home, router)
            }
        }
        .customizationID("home")
        .customizationBehavior(.disabled, for: .sidebar, .tabBar)
        Tab(Router.Tab.browse.title, systemImage: Router.Tab.browse.systemImage, value: Router.Tab.browse) {
            Deferred {
                NavigationStack(path: $router.browsePath) { BrowseView().withItemDestination() }
                .tracksStack(.browse, router)
            }
        }
        .customizationID("browse")
        .defaultVisibility(.hidden, for: .sidebar)
        Tab(Router.Tab.channels.title, systemImage: Router.Tab.channels.systemImage,
            value: Router.Tab.channels) {
            Deferred {
                NavigationStack(path: $router.channelsPath) { ChannelsView().withItemDestination() }
                .tracksStack(.channels, router)
            }
        }
        .customizationID("channels")
        Tab(Router.Tab.search.title, systemImage: Router.Tab.search.systemImage,
            value: Router.Tab.search, role: .search) {
            Deferred {
                NavigationStack(path: $router.searchPath) { SearchView().withItemDestination() }
                .tracksStack(.search, router)
            }
        }
        .customizationID("search")
        Tab(Router.Tab.library.title, systemImage: Router.Tab.library.systemImage, value: Router.Tab.library) {
            Deferred {
                NavigationStack(path: $router.libraryPath) { LibraryView().withItemDestination() }
                .tracksStack(.library, router)
            }
        }
        .customizationID("library")
        .defaultVisibility(.hidden, for: .sidebar)
    }

    @TabContentBuilder<Router.Tab>
    private var sidebarPlaces: some TabContent<Router.Tab> {
        TabSection("Browse") {
            place(.films) { BrowseView(fixedScope: .films) }
            place(.tv) { BrowseView(fixedScope: .tv) }
            place(.collections) { BrowseView(fixedScope: .collections) }
        }
        .customizationID("section.browse")
        .defaultVisibility(.hidden, for: .tabBar)
        TabSection("Library") {
            place(.downloads) { LibraryView(place: .downloads) }
            place(.favorites) { LibraryView(place: .favorites) }
                // §12.2: a film dropped on Favorites is favorited.
                .dropDestination(for: URL.self) { urls in addFavorites(urls) }
            place(.history) { LibraryView(place: .history) }
            place(.playlists) { LibraryView(place: .playlists) }
            place(.clips) { LibraryView(place: .clips) }
        }
        .customizationID("section.library")
        .defaultVisibility(.hidden, for: .tabBar)
        place(.surprise) { SurpriseView() }
            .defaultVisibility(.hidden, for: .tabBar)
        place(.together) { WatchTogetherLanding() }
            .defaultVisibility(.hidden, for: .tabBar)
    }

    private func place<V: View>(_ tab: Router.Tab, @ViewBuilder _ content: @escaping () -> V)
        -> some TabContent<Router.Tab> {
        Tab(tab.title, systemImage: tab.systemImage, value: tab) {
            Deferred {
                NavigationStack(path: router.path(for: tab)) { content().withItemDestination() }
                .tracksStack(tab, router)
            }
        }
        .customizationID(tab.rawValue)
        // Each place, not only its section: the open Duo's landscape strip is
        // a tab bar, and a section-level rule left Films and TV in it beside
        // Browse (two film icons). Browse's scopes and Library's rows reach
        // them there, as on the phone.
        .defaultVisibility(.hidden, for: .tabBar)
    }

    private func addFavorites(_ urls: [URL]) {
        let ids = urls.compactMap(FilmTransfer.archiveID(from:)).filter { store.item($0) != nil }
        guard !ids.isEmpty else { return }
        let have = Set(((try? modelContext.fetch(FetchDescriptor<Favorite>())) ?? []).map(\.archiveID))
        for id in ids where !have.contains(id) { modelContext.insert(Favorite(archiveID: id)) }
        try? modelContext.save()
        SyncNudge.nudge(modelContext)
    }

    // §10.3: people may hide and reorder sidebar entries; kept across launches.
    @AppStorage("sidebarCustomization") private var sidebarCustomizationData = Data()
    private var sidebarCustomization: Binding<TabViewCustomization> {
        Binding(
            get: { (try? JSONDecoder().decode(TabViewCustomization.self, from: sidebarCustomizationData))
                   ?? TabViewCustomization() },
            set: { sidebarCustomizationData = (try? JSONEncoder().encode($0)) ?? Data() })
    }

    private var showsPlaces: Bool { hSize == .regular && router.sidebarAvailable != false }

    @ViewBuilder
    private var shell: some View {
        @Bindable var router = router
        if let error = store.loadError {
            ContentUnavailableView("Catalog unavailable", systemImage: "wifi.slash",
                                   description: Text(error))
        } else if !store.isReady {
            ProgressView("Loading the archive…")
        } else {
            TabView(selection: $router.tab) {
                phoneTabs
                // Sidebar places only at regular width: hidden "for: .tabBar"
                // they still counted toward the phone's bar, which grew a More
                // tab and pushed Library into it (seen on the iPhone 12).
                // And only while there IS a sidebar: the open iPhone Duo in
                // landscape puts the tabs in its vertical strip, which shows
                // every tab whatever its visibility, so Films and TV sat beside
                // Browse and Collections fell into the overflow (§2.8).
                if showsPlaces { sidebarPlaces }
            }
            // Neutral chrome (iOS-DESIGN §7.1a): tabs, sidebar, toolbar icons
            // and links. The page's one primary button names its own orange,
            // and a white switch would hide its white knob.
            // A sidebar fills its selected row with the tint and writes on it in
            // white, so there the tint is a gray: white on white hid "Home".
            .tint(showsPlaces ? Color(.systemGray2) : Color.primary)
            .toggleStyle(SwitchToggleStyle(tint: Brand.primary))
            // A window that loses the sidebar places (narrowed to compact
            // width, the Duo closed or turned to its strip) hands a selected
            // place over to the tab that holds it.
            .onChange(of: showsPlaces, initial: true) { _, shows in
                router.showsSidebarPlaces = shows
                guard !shows else { return }
                // Closing the Duo keeps the person where they were: the
                // place's stack moves onto the tab that holds it.
                let place = router.tab
                let path = router.sidePaths[place] ?? NavigationPath()
                switch place {
                case .films, .tv, .collections:
                    router.browsePath = path
                    router.tab = .browse
                case .downloads, .favorites, .history, .playlists, .clips:
                    var lib = NavigationPath()
                    if let section = LibraryView.Section(rawValue: place.rawValue) {
                        lib.append(LibraryPlaceRoute(place: section))
                    }
                    router.libraryPath = lib
                    router.tab = .library
                case .surprise:
                    router.homePath = NavigationPath()
                    router.homePath.append(SurpriseRoute())
                    router.tab = .home
                case .together: router.tab = .home
                default: break
                }
            }
            .tabViewCustomization(sidebarCustomization)
            // Adapts per form factor: a bottom tab bar on iPhone, a sidebar on
            // iPad/regular width (the same control tvOS uses). Native idiom for
            // both without a separate NavigationSplitView code path.
            .tabViewStyle(.sidebarAdaptable)
            #if DEBUG
            // Harness door: AW_TYPE_SIZE=xxxLarge|accessibility2 renders the app
            // at that Dynamic Type size, so the sweep can check large type
            // without touching the phone's settings.
            .dynamicTypeSize(Self.harnessTypeSize.map { $0 ... $0 } ?? (.xSmall ... .accessibility5))
            #endif
            // Siri/Shortcuts + deep links land in the inbox; act once foreground.
            .onChange(of: inbox.request) { handle(inbox.request) }
            .task { handle(inbox.request) }
            // A deep-linked item that is not in the catalog YET (cold start on
            // the bundled seed; the full DB swaps in seconds later) stays in
            // the inbox and is retried on every catalog swap.
            .task(id: store.dbVersion) { handle(inbox.request) }
            .task { CaptionCapability.shared.probe() }
            // On-device end-to-end audit of offline downloads (AW_DOWNLOAD_AUDIT=1).
            // No-op otherwise; see tools/download_audit.py.
            .task {
                guard DownloadAudit.enabled else { return }
                await DownloadAudit.run(store: store, container: modelContext.container)
            }
            // A SharePlay session someone else started names a film; route to it
            // so DetailView can start playback and join the group. Without this
            // the session was joined and then nothing happened — the app opened
            // and sat there (owner, 2026-09-01). iOS has no `playItem` inbox
            // case like tvOS, so the routing is explicit here.
            //
            // Keyed on dbVersion as well as the id: a session that arrives during
            // a cold launch sets pendingJoin BEFORE this view exists, and onChange
            // only fires for changes it was present for — so the arrival would be
            // missed exactly in the continuation case. The id survives until
            // consumed, so re-reading it on each catalog swap also covers a film
            // held only in the full catalog, not the bundled seed.
            .task(id: store.dbVersion) { routeSharePlayJoin() }
            .onChange(of: WatchTogether.shared.pendingJoin) { routeSharePlayJoin() }
            #if DEBUG
            // AW_SYNC_CHURN=<seconds>: what a no-change sync does to the local
            // store — reassign a watch record's fields to themselves and save —
            // on a short clock, so its effect on open menus can be measured
            // without an iCloud account on the test phone.
            .task {
                guard let s = Double(ProcessInfo.processInfo.environment["AW_SYNC_CHURN"] ?? "") else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(s))
                    for w in (try? modelContext.fetch(FetchDescriptor<WatchProgress>())) ?? [] {
                        w.firstWatchedAt = w.firstWatchedAt
                    }
                    for f in (try? modelContext.fetch(FetchDescriptor<Favorite>())) ?? [] {
                        f.addedAt = f.addedAt
                    }
                    try? modelContext.save()
                    awdiag("AWCHURN saved")
                }
            }
            #endif
            // Screenshot/dev affordance (the tvOS RootView hooks, iOS twin):
            // AW_START_TAB=channels lands on a tab, AW_START_ITEM=<archiveID>
            // deep-opens that Detail. No-ops unless the env vars are set.
            // Re-runs on dbVersion so an item only in the FULL catalog (not the
            // bundled seed) opens once the downloaded DB swaps in.
            .task(id: store.dbVersion) {
                let env = ProcessInfo.processInfo.environment
                #if DEBUG
                PlaylistTestDoor.sweep(modelContext)
                _ = PlaylistTestDoor.makeList(modelContext)
                // AW_RESET_TABS=1: forget the sidebar's saved customization.
                if env["AW_RESET_TABS"] == "1", !sidebarCustomizationData.isEmpty {
                    awdiag("AWTABS customization was %d bytes; reset", sidebarCustomizationData.count)
                    sidebarCustomizationData = Data()
                }
                #endif
                if let raw = env["AW_START_TAB"], let t = Router.Tab(rawValue: raw) {
                    router.tab = t
                }
                if !startItemOpened, let id = env["AW_START_ITEM"],
                   let item = store.item(id)
                    ?? store.seriesCard(seriesID: id.replacingOccurrences(of: "series:", with: "")) {
                    startItemOpened = true
                    router.openDetail(item)
                }
                // AW_OPEN_COLLECTION=<id> opens a Collection; AW_OPEN_CATEGORY=<contentType> a category grid.
                // With AW_START_TAB=collections it opens inside that sidebar place.
                if let cid = env["AW_OPEN_COLLECTION"], router.activeTabAtRoot || router.tab == .home,
                   let meta = CollectionMetadata.all.first(where: { $0.id == cid }) {
                    if router.tab != .collections { router.tab = .browse }
                    router.push(CollectionRef(id: meta.id, title: meta.title, blurb: meta.blurb))
                }
                if let ct = env["AW_OPEN_CATEGORY"], router.homePath.isEmpty {
                    router.tab = .home
                    router.push(BrowseFilterRoute(title: ContentType.label(ct), contentType: ct))
                }
                // AW_OPEN_SCHEDULE=<channel id> opens that channel's day.
                if let cid = env["AW_OPEN_SCHEDULE"], router.channelsPath.isEmpty {
                    router.tab = .channels
                    router.push(ChannelScheduleRoute(channelID: cid))
                }
            }
            // #11b live sync, the tvOS ContentView triggers mirrored (the iPhone
            // previously synced only at launch + after local edits, so Library
            // changes made on the Apple TV never arrived mid-session). Gated on
            // sign-in: Decision 022 — nothing leaves the device until opted in.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                if account.isSignedIn {
                    Task { await CloudKitSyncService.shared.sync(modelContext) }
                }
                // load() is memoized and runs once per process; without this a
                // resumed app keeps serving its cold-launch catalog.
                Task { await store.returned() }
            }
            // Keyed on scenePhase deliberately: an unkeyed .task captures the
            // View struct once, so the `scenePhase` it read was frozen at
            // appear time — if the view first appeared while .inactive (common
            // on cold launch), the guard never passed again and periodic sync
            // silently never ran for the whole session.
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                    if account.isSignedIn {
                        await CloudKitSyncService.shared.sync(modelContext)
                    }
                }
            }
        }
    }

    private func routeSharePlayJoin() {
        guard let id = WatchTogether.shared.pendingJoin,
              let item = store.item(id) else { return }
        router.tab = .home
        router.openDetail(item)
    }

    private func handle(_ request: IntentInbox.Request?) {
        guard let request else { return }
        switch request {
        case .surprise, .randomFilm:
            if let item = store.dbRandomFeatureFilm() {
                router.tab = .home
                router.openDetail(item)
            }
        case .randomCategory:
            router.tab = .browse
        case .publicDomainDay:
            // Its own stack, or a tap while the page is open stacks a second.
            router.tab = .home
            router.homePath = NavigationPath()
            router.homePath.append(PublicDomainRoute())
        case .openSharedList(let shared):
            // No catalogue wait and no retry, unlike a deep-linked ITEM: the
            // playlist travelled inside the link, so there is nothing to
            // resolve before showing it. The films inside fill in as the
            // catalogue swaps, and the view re-reads them when it does.
            router.tab = .library
            router.libraryPath = NavigationPath()
            router.libraryPath.append(SharedListRoute(name: shared.name,
                                                      archiveIDs: shared.archiveIDs))
        case .joinRoom(let code, let film):
            // Same wait-for-the-catalog rule as a deep-linked item: a link
            // opens the app COLD and the film resolves once the catalog is up.
            guard let item = store.item(film) else {
                if store.dbVersion > 1 { inbox.request = nil }
                return
            }
            // The code waits for the player; Detail starts it (JoinRoomSheet's
            // hand-off, reached from a link instead of the keyboard).
            RoomJoin_iOS.shared.pending = code
            RoomJoin_iOS.shared.pendingFilm = item.archiveID
            router.tab = .home
            router.openDetail(item)
        case .openItem(let id), .playItem(let id):
            guard let item = store.item(id) else {
                // Not resolvable yet — keep the request for the next catalog
                // swap rather than consuming it into nothing. A film that is
                // in NO catalog is dropped once the full DB is in.
                if store.dbVersion > 1 { inbox.request = nil }
                return
            }
            router.tab = .home
            if item.contentType == "tv-series" {
                router.push(SeriesRef(card: item))
            } else {
                // Detail starts it (the hand-off Play a Surprise Film uses).
                if case .playItem = request { router.autoplayItemID = item.archiveID }
                router.openDetail(item)
            }
        }
        inbox.request = nil
    }
}

extension View {
    /// Shared push destinations so every tab can open Detail, a series, a
    /// collection, or a filtered grid identically (Home's category/decade tiles
    /// and Surprise's decade action push these from outside the Browse tab).
    func withItemDestination() -> ModifiedContent<Self, ItemDestinations> {
        modifier(ItemDestinations())
    }
}

/// A concrete type rather than `some View`: resolving the opaque type of eleven
/// nested destinations on the main thread, under RootView's Debug frames, ran
/// past the stack guard at launch once the Duo showed its sidebar places.
struct ItemDestinations: ViewModifier {
    func body(content: Content) -> some View {
        // A series card is a series page wherever it was tapped (More Like
        // This, Library, a deep link), not only where a caller remembered to
        // wrap it in SeriesRef — the tvOS destination's rule.
        content.navigationDestination(for: Catalog.Item.self) { item in
            if item.contentType == "tv-series" { SeriesDetailView(card: item) } else { DetailView(item: item) }
        }
            .navigationDestination(for: SeriesRef.self) { SeriesDetailView(card: $0.card) }
            .navigationDestination(for: CollectionRef.self) { CollectionGridView(ref: $0) }
            .navigationDestination(for: BrowseFilterRoute.self) { FilteredGridView(route: $0) }
            .navigationDestination(for: SharedListRoute.self) { SharedListView(shared: $0.shared) }
            .navigationDestination(for: SurpriseRoute.self) { _ in SurpriseView() }
            .navigationDestination(for: PublicDomainRoute.self) { _ in PublicDomainView() }
            .navigationDestination(for: ChannelsRoute.self) { _ in ChannelsView() }
            .navigationDestination(for: CartoonRoute.self) { _ in CartoonView() }
            .navigationDestination(for: LibraryPlaceRoute.self) { LibraryView(place: $0.place) }
            .navigationDestination(for: ChannelScheduleRoute.self) {
                ChannelScheduleView(channelID: $0.channelID)
            }
    }
}

extension View {
    /// Tells the router this stack is on screen, so pushes land in it
    /// (Router.stackTab).
    func tracksStack(_ tab: Router.Tab, _ router: Router) -> some View {
        presentsShareSheet()
            .tint(.primary)
            .onAppear { router.stackAppeared(tab) }
            .onDisappear { router.stackDisappeared(tab) }
            .background { SidebarAvailabilityProbe(router: router) }
    }
}

/// Reports whether the tab view can show a sidebar (iOS 27). Below 27 it
/// reports nothing and the size class alone decides, as before.
private struct SidebarAvailabilityProbe: View {
    let router: Router
    var body: some View {
        if #available(iOS 27, *) { Probe27(router: router) } else { Color.clear }
    }
    @available(iOS 27, *)
    private struct Probe27: View {
        let router: Router
        @Environment(\.isTabViewSidebarAvailable) private var available
        var body: some View {
            Color.clear.onChange(of: available, initial: true) { _, a in
                if router.sidebarAvailable != a {
                    router.sidebarAvailable = a
                    awdiag("AWTABS sidebar available=%@", a ? "yes" : "no")
                }
            }
        }
    }
}

/// A screen made when its tab is drawn, not when the tab bar is. A tab's content is a
/// VALUE inside the bar's, and an iPad's sidebar has fifteen: five of them the Library,
/// whose queries make it large. Copied whole, they overran the main thread's stack and
/// the app closed as it opened (iPad Pro, 2026-12-16; Debug builds).
private struct Deferred<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}

/// What the Studio door presents: the film and the request TOGETHER, so the
/// cover never reads the film from a separate piece of state.
private struct StudioDoorShow: Identifiable {
    let film: Catalog.Item
    let request: GoLiveRequest
    var id: UUID { request.id }
}

#endif
