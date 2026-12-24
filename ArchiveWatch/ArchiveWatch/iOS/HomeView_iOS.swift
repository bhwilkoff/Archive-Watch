#if os(iOS)
import SwiftUI
import SwiftData

// Home: a paging hero carousel + horizontally-scrolling shelves (resolved from
// featured.json via the prebuilt item_shelves map) + Continue Watching. Touch
// idiom — swipe + tap, no focus engine. Settings lives behind a nav-bar cog,
// not a tab (Router.Tab dropped .settings).
struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(Router.self) private var router
    @Query(sort: \WatchProgress.lastWatchedAt, order: .reverse) private var progress: [WatchProgress]
    @Query(sort: \Favorite.addedAt, order: .reverse) private var favorites: [Favorite]

    // Seeded once per Home lifetime so the hero pool + per-shelf shuffles are
    // stable across body recomputes (don't reshuffle on every scroll tick).
    @State private var heroSeed = UInt64.random(in: 0..<UInt64.max)
    @State private var shelfSeed = UInt64.random(in: 0..<UInt64.max)
    @State private var heroItems: [Catalog.Item] = []
    // Featured shelves in the canonical Apple-TV order, ALL rendered before the
    // dynamic block (tvOS parity) — see rebuild()'s render-order dedup.
    @State private var featuredPayloads: [ShelfPayload] = []
    @State private var gems: [Catalog.Item] = []
    @State private var topRated: [Catalog.Item] = []
    @State private var watchingNow: [Catalog.Item] = []
    @State private var communityFavorites: [Catalog.Item] = []
    @State private var mostDiscussed: [Catalog.Item] = []
    @State private var pdItems: [Catalog.Item] = []
    @State private var directorShelves: [(name: String, items: [Catalog.Item])] = []
    /// Continue Watching, resolved once per change of the progress records
    /// (not on every render), each card with the id its progress is STORED
    /// under — a merged-away id resolves to its survivor (Decision 040).
    @State private var continueEntries: [(storedID: String, item: Catalog.Item)] = []
    /// Top Rated as `rebuild` last read it, so a snapshot asks the DB once.
    @State private var widgetTopRated: [Catalog.Item] = []
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.scenePhase) private var scenePhase

    /// The films that entered the public domain this January 1 (Decision 137:
    /// year + 96, following the calendar).
    private let pdYear = StudioRights.lastPublicDomainYear()

    // Phone shelves are narrow (~3 tiles visible). Below this a row reads as a
    // half-empty stub, so drop it rather than show a ragged shelf.
    private let minPerShelf = 6

    private var shelves: [Featured.Shelf] { store.featured?.shelves ?? [] }
    private var continueItems: [Catalog.Item] { continueEntries.map(\.item) }

    private func resolveContinue() {
        if Showcase.isOn { continueEntries = []; return }
        continueEntries = store.storedItems(continueKey)
    }

    /// Progress keyed by the CARD's id, from the record stored under any id.
    private var continueProgress: [String: WatchProgress] {
        let byStored = Dictionary(progress.map { ($0.archiveID, $0) }, uniquingKeysWith: { a, _ in a })
        return Dictionary(continueEntries.compactMap { e in byStored[e.storedID].map { (e.item.archiveID, $0) } },
                          uniquingKeysWith: { a, _ in a })
    }

    /// Changes when a title enters or leaves Continue Watching — not on the
    /// five-second position writes of a playing film.
    private var continueKey: [String] {
        progress.filter { !$0.isComplete && $0.positionSeconds > 2 }.prefix(12).map(\.archiveID)
    }

    @ViewBuilder private var publicDomainRow: some View {
        if !pdItems.isEmpty {
            Shelf(title: "Public Domain Day", subtitle: PublicDomainDay.rowSubtitle(pdYear), items: pdItems) {
                router.push(PublicDomainRoute())
            }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if !heroItems.isEmpty {
                    HeroCarousel(items: heroItems)
                }
                if PublicDomainDay.isSeason() { publicDomainRow }
                if !continueItems.isEmpty {
                    Shelf(title: "Continue Watching", subtitle: nil, items: continueItems,
                          progressByID: continueProgress)
                }
                CategoryTilesRow().id("categories")
                // Featured shelves (canonical order), then the dynamic block in the SAME order as
                // Apple TV: Public Domain Day, Top Rated, Watching Now, Community Favorites, Most
                // Discussed, Hidden Gems — then Directors (owner 2026-06-29 shelf parity).
                ForEach(featuredPayloads) { payload in
                    Shelf(title: payload.shelf.title, subtitle: payload.shelf.subtitle, items: payload.items)
                }
                if !PublicDomainDay.isSeason() { publicDomainRow }
                if !topRated.isEmpty {
                    Shelf(title: "Top Rated",
                          subtitle: "Highest rated on IMDb", items: topRated)
                }
                if !watchingNow.isEmpty {
                    Shelf(title: "Watching Now",
                          subtitle: "Most-viewed on archive.org this month", items: watchingNow)
                }
                if !communityFavorites.isEmpty {
                    Shelf(title: "Community Favorites",
                          subtitle: "Most-favorited by archive.org viewers", items: communityFavorites)
                }
                if !mostDiscussed.isEmpty {
                    Shelf(title: "Most Discussed",
                          subtitle: "Most reviewed on archive.org", items: mostDiscussed)
                }
                if !gems.isEmpty {
                    Shelf(title: "Hidden Gems",
                          subtitle: "Rarely watched on archive.org", items: gems)
                }
                ForEach(directorShelves, id: \.name) { shelf in
                    Shelf(title: "Directed by \(shelf.name)", subtitle: nil, items: shelf.items)
                }
                // Last row, matching tvOS Home (owner direction 2026-06-11:
                // "move the browse by era to the bottom of the shelves").
                DecadeTilesRow().id("decades")
            }
            .padding(.vertical)
        }
        #if DEBUG
        // Harness door: AW_HOME_SCROLL=categories|decades scrolls there.
        .task {
            guard let target = ProcessInfo.processInfo.environment["AW_HOME_SCROLL"] else { return }
            try? await Task.sleep(for: .seconds(2))
            proxy.scrollTo(target, anchor: .top)
        }
        #endif
        }
        .navigationTitle("Archive Watch")
        .toolbar {
            // The sidebar lists Surprise (IPAD-DESIGN §10); without one (the
            // phone, the open Duo's landscape strip) the button stays here.
            if !router.showsSidebarPlaces {
                ToolbarItem(placement: .topBarLeading) {
                    Button { router.push(SurpriseRoute()) } label: {
                        Label("Surprise Me", systemImage: "shuffle")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { router.showSettings = true } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .id(store.dbVersion)   // re-query when the DB swaps (seed → full)
        .task(id: store.dbVersion) { rebuild() }
        .onChange(of: continueKey) { resolveContinue() }
        // The widgets read a snapshot; refresh it when a film closes (its
        // progress has just been written) and as the app leaves the screen.
        .onReceive(NotificationCenter.default.publisher(for: .awPlayerClosed)) { _ in
            resolveContinue()
            writeWidgetSnapshot()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { writeWidgetSnapshot() }
        }
        .task {
            if !Showcase.isOn, let id = await Tonight.load() {
                heroItems = Tonight.lead(heroItems, with: store.item(id))
            }
        }
        // The Settings sheet is attached OUTSIDE that .id on purpose. Every
        // Settings toggle bumps dbVersion (it changes what every query
        // returns), and while the sheet sat inside the identified subtree
        // SwiftUI tore the sheet down and rebuilt it on each flip — so turning
        // off a category threw the viewer back to the top of a long Settings
        // page mid-edit (measured on the iPhone 12, 2026-08-28: the row was
        // gone from the tree 30s later because it had scrolled away, while the
        // app itself stayed responsive throughout).
        #if DEBUG
        // Harness door: AW_OPEN_SETTINGS=1 opens Settings for the device sweep.
        .onAppear {
            if ProcessInfo.processInfo.environment["AW_OPEN_SETTINGS"] == "1" { router.showSettings = true }
        }
        #endif
        .sheet(isPresented: Binding(get: { router.showSettings }, set: { router.showSettings = $0 })) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { router.showSettings = false }.keyboardShortcut(.cancelAction)
                        }
                    }
            }
        }
    }

    private struct ShelfPayload: Identifiable {
        let shelf: Featured.Shelf
        let items: [Catalog.Item]
        var id: String { shelf.id }
    }

    private func rebuild() {
        // Feed the store's watched set (the iOS WatchedHomeSync — HomeView already
        // owns the WatchProgress @Query) so hide-watched (#17) works on iOS.
        // isWatched (durable), not isComplete — a rewatch must not un-mark it.
        store.completedArchiveIDs = Set(progress.filter(\.isWatched).map(\.archiveID))
        heroItems = loadHero()
        resolveContinue()

        // ONE ordered seen-set across EVERY home shelf so no title repeats anywhere
        // (keyed on dedupKey, not archiveID — also collapses re-uploads of the same
        // film). Claimed in the EXACT render order of `body`: hero + Continue
        // Watching seed it; the featured shelves are split around the dynamic
        // shelves (top two, then the dynamic block, then the rest).
        var used = Set<String>()
        heroItems.forEach { used.insert($0.dedupKey) }
        continueItems.forEach { used.insert($0.dedupKey) }

        // Claim up to `limit` fresh items from a pool (deduping within the pool too),
        // and only keep the shelf if it clears `min` — mirrors macOS `add()`, so a
        // shelf that overlaps an earlier one shrinks and HIDES instead of repeating.
        func take(_ pool: [Catalog.Item], limit: Int = 20, min: Int = minPerShelf) -> [Catalog.Item] {
            var taken: [Catalog.Item] = []
            var seen = Set<String>()
            for it in pool {
                let k = it.dedupKey
                if used.contains(k) || seen.contains(k) { continue }
                seen.insert(k); taken.append(it)
                if taken.count >= limit { break }
            }
            guard taken.count >= min else { return [] }
            used.formUnion(seen)
            return taken
        }

        // A featured shelf is chosen from LIGHT rows (id + dedup key, the art
        // gate in SQL) and only the twenty it shows are decoded.
        let hidden = store.hideWatchedOnHome ? store.completedArchiveIDs : []
        func featuredPayload(_ shelf: Featured.Shelf) -> ShelfPayload? {
            var keys = store.shelfKeys(shelf.id, allowStandaloneTV: shelf.isTV)
                .filter { !hidden.contains($0.id) }
            var rng = SplitMix(seed: shelfSeed &+ UInt64(bitPattern: Int64(shelf.id.hashValue)))
            keys.shuffle(using: &rng)
            var chosen: [String] = []
            var seen = Set<String>()
            for k in keys where !used.contains(k.dedupKey) && !seen.contains(k.dedupKey) {
                seen.insert(k.dedupKey); chosen.append(k.id)
                if chosen.count >= 20 { break }
            }
            guard chosen.count >= minPerShelf else { return nil }
            let items = store.itemsByIDs(chosen)
            guard items.count >= minPerShelf else { return nil }
            used.formUnion(seen)
            return ShelfPayload(shelf: shelf, items: items)
        }

        // Claim in render order (tvOS parity): ALL featured shelves first (canonical order), then the
        // dynamic block — Public Domain Day, Top Rated, Watching Now, Community Favorites, Most
        // Discussed, Hidden Gems — then Directors.
        func publicDomain() -> [Catalog.Item] {
            take(store.filteringWatched(
                store.browse(year: pdYear, sort: .popular, limit: 120).filter { $0.hasProfessionalArtwork && $0.isRecommendable }))
        }
        // In its two weeks the row claims its films before any other.
        let early = PublicDomainDay.isSeason() ? publicDomain() : nil
        featuredPayloads = (store.featured?.orderedHomeShelves ?? []).compactMap(featuredPayload)
        pdItems = early ?? publicDomain()
        let rated = store.topRated()
        topRated = take(store.filteringWatched(rated.filter(\.hasProfessionalArtwork)))
        watchingNow = take(store.filteringWatched(store.watchingNow().filter(\.hasProfessionalArtwork)))
        communityFavorites = take(store.filteringWatched(store.communityFavorites().filter(\.hasProfessionalArtwork)))
        mostDiscussed = take(store.filteringWatched(store.mostDiscussed().filter(\.hasProfessionalArtwork)))
        gems = take(store.filteringWatched(store.hiddenGems().filter(\.hasProfessionalArtwork)))
        directorShelves = store.topDirectors().compactMap { d in
            let items = take(store.filteringWatched(store.byDirector(d.name).filter(\.hasProfessionalArtwork)))
            return items.isEmpty ? nil : (name: d.name, items: items)
        }
        widgetTopRated = rated
        writeWidgetSnapshot()
    }

    /// Feed the home-screen + Lock Screen + Control widgets (App Group snapshot).
    private func writeWidgetSnapshot() {
        let rated = widgetTopRated.isEmpty ? store.topRated() : widgetTopRated
        // Continue Watching progress fractions, keyed by id (timecode "min left").
        let progressByID = Dictionary(
            progress.compactMap { p -> (String, Double)? in
                guard p.durationSeconds > 0 else { return nil }
                return (p.archiveID, min(0.98, max(0.02, p.positionSeconds / p.durationSeconds)))
            }, uniquingKeysWith: { a, _ in a })
            .merging(continueProgress.compactMap { id, p -> (String, Double)? in
                guard p.durationSeconds > 0 else { return nil }
                return (id, min(0.98, max(0.02, p.positionSeconds / p.durationSeconds)))
            }, uniquingKeysWith: { a, _ in a })

        // Pick of the Day: a deterministic daily rotation through designed-art picks
        // (an editorial invitation the user can predict — not an opaque "for you").
        let pickPool = (store.items(forShelf: "editors-picks") + rated)
            .filter { $0.hasProfessionalArtwork && ($0.backdropURL != nil || $0.posterURL != nil) }
        let day = Int(Date().timeIntervalSince1970 / 86_400)
        let pick = WidgetSnapshotWriter.pickOfDay(from: pickPool, dayNumber: day)

        let favItems = store.itemsByIDs(favorites.prefix(8).map(\.archiveID))
            .filter(\.hasDesignedArtwork)
        let surprise = rated.filter(\.hasProfessionalArtwork)

        WidgetSnapshotWriter.write(continueWatching: continueItems,
                                   progressByID: progressByID,
                                   pickOfDay: pick,
                                   favorites: favItems,
                                   surprisePool: surprise)
    }

    /// Hero pool: popular, home-eligible, designed (non-generated) art, preferring
    /// wide TMDb backdrops so the full-bleed banner isn't a blown-up poster.
    private func loadHero() -> [Catalog.Item] {
        if Showcase.isOn {
            return Showcase.hero(from: store.itemsByIDs(store.dbHeroCandidates().prefix(400).map(\.id)))
        }
        // The pool, its artwork, backdrop, rights and recommendation gates are
        // ONE SQLite query (CatalogDB.heroCandidates, the tvOS loop v1.42.849):
        // only the seven shown are decoded, where this decoded 3,000 items to
        // keep seven.
        let hidden = store.hideWatchedOnHome ? store.completedArchiveIDs : []
        let pool = store.dbHeroCandidates().filter { !hidden.contains($0.id) }
        // The marquee must never feature a title that doesn't play (owner:
        // "should certainly not be highlighted on the home screen"). Prefer
        // byte-verified items; fall back to the full pool while probe coverage
        // is still climbing, so the hero can never go empty.
        let verified = pool.filter(\.playable)
        let heroPool = (verified.count >= 7 ? verified : pool).map(\.id)
        var rng = SplitMix(seed: heroSeed)
        let picked = heroPool.shuffled(using: &rng).prefix(7).compactMap { store.item($0) }
        return Tonight.lead(picked,
                            with: Tonight.currentID.flatMap { store.item($0) })
    }

}

// MARK: - Hero carousel (paging, auto-advance)

private struct HeroCarousel: View {
    let items: [Catalog.Item]
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var index = 0

    // iPhone portrait: a full-bleed banner ~16:9. iPad / regular width: a
    // width-capped, centered 16:9 card so a wide screen doesn't stretch a short
    // strip into an extreme crop. Heights track ~16:9 of the respective widths.
    private var isRegular: Bool { hSize == .regular }
    private var cardMaxWidth: CGFloat? { isRegular ? 760 : nil }   // nil = full width
    private var cardHeight: CGFloat { isRegular ? 428 : 232 }      // 760*9/16 ≈ 428

    var body: some View {
        TabView(selection: $index) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                Button { router.openDetail(item) } label: {
                    card(item).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel([item.archiveID == Tonight.currentID ? "Tonight" : nil, item.title,
                                     item.year.map(String.init)].compactMap { $0 }.joined(separator: ", "))
                .tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .frame(height: cardHeight + 32)   // + room for the page dots
        // Native structured-concurrency auto-advance (replaces a Combine Timer.publish whose @MainActor
        // delivery could trip a Swift-runtime executor fault). Restarts + resets on pool swap; cancelled
        // on disappear.
        .task(id: [String(reduceMotion || voiceOver)] + items.map(\.archiveID)) {
            index = 0
            // No page turns by itself under Reduce Motion or VoiceOver (WCAG 2.2.2).
            guard items.count > 1, !Showcase.isOn, !reduceMotion, !voiceOver else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(7))
                if Task.isCancelled { break }
                withAnimation(.easeInOut) { index = (index + 1) % items.count }
            }
        }
    }

    private func card(_ item: Catalog.Item) -> some View {
        // Art as .background — a fill image reports its COVER size and a
        // maxWidth:.infinity frame adopts it, widening the carousel past the
        // screen (same bug class as DetailHero; see that comment).
        Color.clear
            .frame(maxWidth: cardMaxWidth ?? .infinity)
            .frame(height: cardHeight)
            .background {
                PosterImage(url: item.backdropURLParsed)
            }
            .clipShape(.rect(cornerRadius: 16))
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    if item.archiveID == Tonight.currentID {
                        Text("TONIGHT").font(.caption.bold()).tracking(1.5).foregroundStyle(.white.opacity(0.85))
                    }
                    Text(item.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(2)
                    if let y = item.year {
                        Text(verbatim: String(y)).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.75)],
                                           startPoint: .top, endPoint: .bottom))
            }
            .clipShape(.rect(cornerRadius: 16))
            .frame(maxWidth: .infinity)   // center the (capped) card on iPad
            .padding(.horizontal)
            .padding(.bottom, 28)   // room for the page dots
    }
}

// MARK: - Shelf

private struct Shelf: View {
    let title: String
    let subtitle: String?
    let items: [Catalog.Item]
    var progressByID: [String: WatchProgress] = [:]
    /// Opens the row's own page; the heading then carries a chevron.
    var open: (() -> Void)? = nil
    @Environment(Router.self) private var router

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title).font(.title3).fontWeight(.semibold)
                if open != nil {
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
        }
        .contentShape(.rect)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if let open { Button(action: open) { heading }.buttonStyle(.plain) } else { heading }
            }
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(items) { item in
                        Button { router.openDetail(item) } label: {
                            PosterTile(item: item, progress: progressByID[item.archiveID])
                        }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            .scrollIndicators(.hidden)
        }
    }
}

extension Notification.Name {
    /// Posted when a player screen closes; its progress is already saved.
    static let awPlayerClosed = Notification.Name("AWPlayerClosed")
}

#endif
