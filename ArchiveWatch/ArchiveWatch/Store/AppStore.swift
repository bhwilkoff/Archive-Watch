#if os(tvOS)
import SwiftUI

@MainActor
@Observable
final class AppStore {

    var featured: Featured?
    var loadError: String?

    /// Read-only SQLite catalog (Decision 017). Opened from the bundled
    /// seed.sqlite for instant first paint, then swapped to the downloaded
    /// full DB. The view layer migrates to querying this instead of holding
    /// the whole catalog in `visibleItems`.
    private(set) var db: CatalogDB?
    /// Bumped whenever `db` is swapped (seed → downloaded), so views relying
    /// on it can refresh via `.task(id:)`.
    private(set) var dbGeneration = 0

    // Decision 012: adult-content items are hidden by default on this shared
    // 10-foot device; a Settings toggle opts back in. The filter is an isAdult
    // column + WHERE clause in the DB (CatalogDB.hideAdult), computed at build
    // from featured.json.adultCollections — set on DB swap + toggle. Bumping
    // dbGeneration re-queries every db-backed view.
    var hideAdultContent: Bool = AppStore.loadHideAdultDefault() {
        didSet {
            UserDefaults.standard.set(hideAdultContent, forKey: Self.hideAdultKey)
            db?.hideAdult = hideAdultContent
            dbGeneration += 1
        }
    }
    // #4: content categories the user has hidden in Settings. Maps to the
    // CatalogDB type filter, applied app-wide. Persisted; re-queries on change.
    var hiddenCategories: Set<String> = AppStore.loadHiddenCategories() {
        didSet {
            UserDefaults.standard.set(Array(hiddenCategories), forKey: Self.hiddenCategoriesKey)
            db?.hiddenTypes = Self.contentTypes(for: hiddenCategories)
            dbGeneration += 1
        }
    }
    private static let hiddenCategoriesKey = "hiddenCategories"
    private static func loadHiddenCategories() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: hiddenCategoriesKey) ?? [])
    }
    /// A hidden "tv-series" category covers series cards, specials and episodes.
    static func contentTypes(for categories: Set<String>) -> Set<String> {
        var types = categories
        if categories.contains("tv-series") { types.formUnion(["tv-special", "tv-episode"]) }
        return types
    }

    private static let hideAdultKey = "hideAdultContent"
    private static func loadHideAdultDefault() -> Bool {
        // First launch (no stored value) → ON. Default-deny for a TV.
        guard UserDefaults.standard.object(forKey: hideAdultKey) != nil else { return true }
        return UserDefaults.standard.bool(forKey: hideAdultKey)
    }

    // #17 (tvOS-DESIGN §10.3): completed titles are hidden from Home shelves +
    // hero by default; a Settings toggle shows them again. They stay everywhere
    // else (Search/Browse/Library). Continue Watching is exempt — it shows
    // in-progress, not completed (it filters !isComplete itself).
    //
    // Watched state lives in SwiftData (WatchProgress), separate from the SQLite
    // catalog, so the set of completed archiveIDs is fed in by an invisible
    // @Query-owning view (WatchedHomeSync) — keeping @Query out of HomeView to
    // avoid the macro cascade. Filtering happens app-side in HomeView.
    var hideWatchedOnHome: Bool = AppStore.loadHideWatchedDefault() {
        didSet { UserDefaults.standard.set(hideWatchedOnHome, forKey: Self.hideWatchedKey) }
    }
    /// archiveIDs the user has finished watching. Maintained by WatchedHomeSync.
    var completedArchiveIDs: Set<String> = []
    /// archiveIDs currently in progress (the Continue Watching row). Maintained by
    /// WatchedHomeSync so HomeView can exclude them from the dynamic shelves below
    /// without importing the SwiftData @Query macro.
    var continueArchiveIDs: Set<String> = []

    private static let hideWatchedKey = "hideWatchedOnHome"
    private static func loadHideWatchedDefault() -> Bool {
        guard UserDefaults.standard.object(forKey: hideWatchedKey) != nil else { return true }
        return UserDefaults.standard.bool(forKey: hideWatchedKey)
    }

    // #10: global autoplay-next default for the movie player (off by default —
    // the user opts in). A per-video override lives in the player's transport.
    var autoplayMode: AutoplayMode = AppStore.loadAutoplayMode() {
        didSet { UserDefaults.standard.set(autoplayMode.rawValue, forKey: Self.autoplayKey) }
    }
    private static let autoplayKey = "autoplayMode"
    private static func loadAutoplayMode() -> AutoplayMode {
        AutoplayMode(rawValue: UserDefaults.standard.string(forKey: autoplayKey) ?? "") ?? .off
    }

    // Channels: play vintage PD commercials between programs (the 1990s-TV feel).
    // On by default — it's the point of the commercials. Toggle in Settings.
    var channelCommercialBreaks: Bool = AppStore.loadCommercialBreaks() {
        didSet { UserDefaults.standard.set(channelCommercialBreaks, forKey: Self.commercialBreaksKey) }
    }
    private static let commercialBreaksKey = "channelCommercialBreaks"
    private static func loadCommercialBreaks() -> Bool {
        guard UserDefaults.standard.object(forKey: commercialBreaksKey) != nil else { return true }
        return UserDefaults.standard.bool(forKey: commercialBreaksKey)
    }

    /// Max length of a commercial break, in seconds. The player cuts a longer ad
    /// off at this point and moves to the next full title. 0 = play the ad in full
    /// (no cap). User-set from the Channels view + Settings; default 60s.
    var commercialBreakMaxSeconds: Int = {
        UserDefaults.standard.object(forKey: "commercialBreakMaxSeconds") != nil
            ? UserDefaults.standard.integer(forKey: "commercialBreakMaxSeconds") : 60
    }() {
        didSet { UserDefaults.standard.set(commercialBreakMaxSeconds, forKey: "commercialBreakMaxSeconds") }
    }

    // #83 idle screensaver. Transient flag set by the players so the idle
    // trigger can NEVER fire over a video. Opt-in (default off) so it can't
    // surprise anyone; RootView watches it.
    var isPlayingVideo = false
    var screensaverIdleEnabled: Bool = UserDefaults.standard.bool(forKey: "screensaverIdleEnabled") {
        didSet { UserDefaults.standard.set(screensaverIdleEnabled, forKey: "screensaverIdleEnabled") }
    }

    // Optional analog VHS/CRT veneer on channel playback (the retro-TV experience,
    // alongside commercial breaks). On by default — for archival film/TV the tape
    // look reads as more authentic, not less. Toggled from the Channels header and
    // Settings; applied as an overlay over the channel player.
    var channelVHS: Bool = AppStore.loadVHSDefault() {
        didSet { UserDefaults.standard.set(channelVHS, forKey: "channelVHS") }
    }
    private static func loadVHSDefault() -> Bool {
        // Off by default — it's an opt-in retro effect, not the default viewing
        // experience.
        UserDefaults.standard.bool(forKey: "channelVHS")
    }

    /// Drop completed titles from a Home list when the setting is on. No-op
    /// otherwise. Used by HomeView's hero + shelves.
    func filteringWatched(_ items: [Catalog.Item]) -> [Catalog.Item] {
        guard hideWatchedOnHome, !completedArchiveIDs.isEmpty else { return items }
        return items.filter { !completedArchiveIDs.contains($0.archiveID) }
    }

    func loadBundledData() async {
        // STEP 1 — synchronous bundle load. Unblocks the UI within a
        // second; the user never sees "Loading catalog…" hang waiting
        // on the actor hop or a network fetch. Before this refactor,
        // an empty disk cache + slow JSON decode in the actor could
        // leave the spinner up indefinitely.
        //
        // IMPORTANT: featured is loaded FIRST so CategoryTilesRow +
        // accent colors are populated by the time Home first renders.
        // The catalog assignment triggers rebuildDerived() which can
        // take 100ms+ on the full catalog; if featured isn't set yet,
        // Home flashes with no categories during that blocking
        // rebuild and the user experiences "categories don't show
        // until catalog loads".
        let bundleStart = Date()
        do {
            // featured.json is small (categories + shelf metadata) and stays
            // JSON. The catalog ITSELF is no longer decoded into memory — the
            // SQLite DB (seed → downloaded full) is the source now (Decision
            // 017). This is the memory win: we never hold ~26k full items in RAM.
            featured = try CatalogLoader.loadFeatured()
            awdiag("AWPERF featured %.3fs", Date().timeIntervalSince(bundleStart))
            print("[AppStore] featured loaded in \(String(format: "%.2fs", Date().timeIntervalSince(bundleStart)))")
            // FIRST PAINT: prefer the CACHED full catalog over the bundled seed.
            //
            // Opening either is `sqlite3_open_v2` on a local file plus one
            // `itemCount` query — the 165 MB is paged in on demand, never read
            // up front — so the cached DB is no slower to open than the 25 MB
            // seed. Painting the seed first and swapping a moment later is
            // exactly the "double loading" the owner reported: the hero row and
            // Continue Watching render from the seed's 2,797 items, then
            // re-render from ~27k a few seconds later, and a recently-watched
            // film that is not among the seed's items pops in on the second
            // pass. The seed is for the FIRST launch, when no cache exists yet.
            #if SHOTS
            let cachedPath: String? = nil   // pictures come from the bundled seed
            #else
            let cachedPath = await CatalogRefreshService.shared.cachedDatabasePath()
            #endif
            awdiag("AWPERF cache lookup %.3fs found=%@", Date().timeIntervalSince(bundleStart), cachedPath == nil ? "no" : "yes")
            if let cached = cachedPath,
               let fullDB = CatalogDB(path: cached) {
                awdiag("AWPERF cached DB open %.3fs items=%d", Date().timeIntervalSince(bundleStart), fullDB.itemCount)
                swapDB(fullDB, path: cached)
                awdiag("AWPERF ready %.3fs", Date().timeIntervalSince(bundleStart))
                print("[AppStore] cached full DB: \(fullDB.itemCount) items")
            } else if let seed = Bundle.main.path(forResource: "seed", ofType: "sqlite"),
                      let seedDB = CatalogDB(path: seed) {
                swapDB(seedDB, path: seed)
                print("[AppStore] seed.sqlite: \(seedDB.itemCount) items")
            } else {
                loadError = "Missing bundled seed.sqlite"
                return
            }
        } catch CatalogLoader.LoadError.bundleMissing(let name) {
            loadError = "Missing bundled resource: \(name)"
            return
        } catch CatalogLoader.LoadError.decodeFailed(let name, let err) {
            loadError = "Failed to decode \(name): \(err.localizedDescription)"
            return
        } catch {
            loadError = error.localizedDescription
            return
        }

        // Full SQLite catalog (Decision 017). Open the cached DB if we
        // already downloaded one (upgrades from the bundled seed), then fetch a
        // fresh copy from the release in the background and swap it in.
        // `onlyIfChanged: true` — the plain call returns the CACHED path on a 304,
        // which we have already opened above, so it swapped a second time and
        // bumped dbGeneration for content that had not changed at all: every view
        // re-queried and the shelves visibly reshuffled for nothing. Now a swap
        // happens only when the bytes actually changed.
        #if !SHOTS
        Task { [weak self] in
            guard let path = await CatalogRefreshService.shared.downloadDatabase(onlyIfChanged: true),
                  let fullDB = CatalogDB(path: path) else { return }
            await MainActor.run {
                guard let self, CatalogDB.isPlausibleReplacement(
                    itemCount: fullDB.itemCount, replacing: self.db?.itemCount ?? 0) else { return }
                self.swapDB(fullDB, path: path)
                print("[AppStore] swapped to full DB: \(fullDB.itemCount) items")
            }
        }
        #endif
    }

    /// Re-check the release for a newer catalog and swap it in. Called on
    /// foreground: the launch path above runs once per process, so without
    /// this a resumed app serves the catalog from its last cold launch
    /// forever. Throttled by the service's TTL and a no-op when unchanged.
    func refreshCatalogIfStale() async {
        #if SHOTS
        return
        #endif
        guard isReady else { return }
        // Editorial config first: it's small, and swapDB() reads `featured` for
        // demotedIDs, so a fresh curation lands with the same swap.
        if let fresh = await CatalogLoader.refreshFeatured() {
            featured = fresh
            if let db {                       // no new DB? re-apply to the live one
                db.demotedIDs = Set(fresh.deprioritizedSeries ?? [])
                dbGeneration += 1
            }
        }
        // Until the release has answered: the first try comes as the television
        // wakes, often before its network does, and one try left a resumed app on
        // an old catalog until it was quit (owner, 2026-12-16).
        for wait in [0, 5, 15, 60, 180] {
            try? await Task.sleep(for: .seconds(wait))
            if Task.isCancelled { return }
            if let path = await CatalogRefreshService.shared.refreshIfStale(),
               let fullDB = CatalogDB(path: path),
               CatalogDB.isPlausibleReplacement(itemCount: fullDB.itemCount,
                                                 replacing: db?.itemCount ?? 0) {
                swapDB(fullDB, path: path)
                awdiag("AWDB refreshed on return items=%d", fullDB.itemCount)
                return
            }
            if await !CatalogRefreshService.shared.isStale() { return }
            awdiag("AWDB refresh had no answer; trying again")
        }
    }

    // MARK: - Coming back (tvOS-DESIGN §16)

    /// Bumped when the viewer returns after hours: Home is chosen afresh.
    private(set) var visits = 0
    private var leftAt: Date?
    private static let newVisitAfter: TimeInterval = 3 * 3600

    func left() { leftAt = Date() }

    /// Everything a long suspension can take, checked rather than assumed.
    func returned() async {
        guard isReady else { return }
        var away = leftAt.map { Date().timeIntervalSince($0) } ?? 0
        leftAt = nil
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let h = env["AW_AWAY_HOURS"].flatMap(Double.init), away > 0 { away = h * 3600 }
        if env["AW_FAULT"] == "server", away > 0 { LocalMediaServer.shared.dropSilently() }
        if env["AW_FAULT"] == "db", away > 0, let dbPath { truncate(dbPath, 200_000) }
        #endif
        awdiag("AWRETURN away=%.0fs", away)
        if let db, !db.canBeRead { reopenCatalog() }
        if away >= Self.newVisitAfter, !isPlayingVideo { visits += 1 }
        await LocalMediaServer.shared.revive()
        await refreshCatalogIfStale()
    }

    private var reopening = false

    /// The open catalog stopped answering. The same file opened again, if it
    /// reads; else the one in the app, while a whole one downloads.
    private func reopenCatalog() {
        guard !reopening else { return }
        reopening = true
        Task {
            defer { reopening = false }
            if let p = dbPath, let again = CatalogDB(path: p), again.canBeRead {
                swapDB(again, path: p, reopened: true)
                awdiag("AWDB reopened the same file")
                return
            }
            await CatalogRefreshService.shared.discardCachedDatabase(reason: "unreadable")
            if let seed = Bundle.main.path(forResource: "seed", ofType: "sqlite"),
               let seedDB = CatalogDB(path: seed) { swapDB(seedDB, path: seed) }
            awdiag("AWDB on the bundled catalog while a new one downloads")
            for wait in [0, 5, 15, 60, 180] {
                try? await Task.sleep(for: .seconds(wait))
                if let path = await CatalogRefreshService.shared.downloadDatabase(onlyIfChanged: true),
                   let full = CatalogDB(path: path), full.canBeRead {
                    swapDB(full, path: path)
                    awdiag("AWDB replaced items=%d", full.itemCount)
                    return
                }
            }
        }
    }

    /// Items assigned to the given shelf id (SQLite, Decision 017).
    func items(forShelf shelfID: String, allowStandaloneTV: Bool = false) -> [Catalog.Item] {
        db?.shelf(shelfID, allowStandaloneTV: allowStandaloneTV) ?? []
    }

    // MARK: - SQLite-backed queries (Decision 017)
    // Thin wrappers so views call the store; the store owns the db + adult
    // state. Each returns [] when the db isn't open yet (first frames before
    // the seed loads), which views render as an empty state.

    /// The file currently open as `db`. Tracked so a swap to the SAME file is a
    /// no-op: `dbGeneration` drives a re-query of every db-backed view, so
    /// bumping it for an identical catalog is a visible reshuffle that shows the
    /// user nothing new.
    private(set) var dbPath: String?

    func swapDB(_ newDB: CatalogDB, path: String? = nil, reopened: Bool = false) {
        if let path, path == dbPath, db != nil, !reopened { return }   // same file — nothing to do
        newDB.hideAdult = hideAdultContent
        newDB.hiddenTypes = Self.contentTypes(for: hiddenCategories)
        newDB.demotedIDs = Set(featured?.deprioritizedSeries ?? [])
        newDB.onUnreadable = { [weak self] in self?.reopenCatalog() }
        db = newDB
        ArchiveVersions.mergedIDs = { [weak newDB] id in newDB?.mergedIDs(into: id) ?? [] }
        dbPath = path
        dbGeneration += 1
    }

    func dbBrowse(contentType: String? = nil, decade: Int? = nil, genre: String? = nil,
                  year: Int? = nil, sort: CatalogDB.Sort = .popular, limit: Int = 60,
                  offset: Int = 0, homeOnly: Bool = false,
                  runtime: RuntimeBand? = nil) -> [Catalog.Item] {
        db?.browse(contentType: contentType, decade: decade, genre: genre, year: year,
                   sort: sort, limit: limit, offset: offset, homeOnly: homeOnly,
                   runtime: runtime) ?? []
    }
    func dbSearch(_ q: String) -> [Catalog.Item] { db?.search(q) ?? [] }
    func dbSeriesCards() -> [Catalog.Item] { db?.seriesCards() ?? [] }
    func dbTVSpecialsCount() -> Int { db?.tvSpecialsCount() ?? 0 }
    func dbItem(_ id: String) -> Catalog.Item? { db?.item(id) }
    func dbRelated(to item: Catalog.Item) -> [Catalog.Item] { db?.related(to: item) ?? [] }
    func dbPipelineRelated(to item: Catalog.Item) -> [Catalog.Item] { db?.pipelineRelated(to: item) ?? [] }
    func dbDecadeCounts() -> [Int: Int] { db?.decadeCounts() ?? [:] }
    /// Live count of searchable titles in the loaded DB (tracks seed→full + rebuilds).
    var dbSearchableCount: Int { db?.searchableCount ?? 0 }
    func dbItemsByIDs(_ ids: [String]) -> [Catalog.Item] { db?.itemsByIDs(ids) ?? [] }
    /// `CatalogDB.storedItems`: titles for saved ids, with the id as stored.
    func dbStoredItems(_ ids: [String]) -> [(storedID: String, item: Catalog.Item)] {
        db?.storedItems(ids) ?? []
    }
    func dbStoredCount(_ ids: [String]) -> Int { db?.storedCount(ids) ?? 0 }
    func dbUnservedCount(_ ids: [String]) -> Int { db?.unservedCount(ids) ?? 0 }
    func dbShelfKeys(_ shelfID: String, allowStandaloneTV: Bool = false) -> [CatalogDB.ShelfKey] {
        db?.shelfKeys(shelfID, allowStandaloneTV: allowStandaloneTV) ?? []
    }
    func dbHiddenGems() -> [Catalog.Item] { db?.hiddenGems() ?? [] }
    func dbTopRated() -> [Catalog.Item] { db?.topRated() ?? [] }
    func dbMostDiscussed() -> [Catalog.Item] { db?.mostDiscussed() ?? [] }
    func dbCommunityFavorites() -> [Catalog.Item] { db?.communityFavorites() ?? [] }
    func dbWatchingNow() -> [Catalog.Item] { db?.watchingNow() ?? [] }
    func dbHeroCandidates() -> [(id: String, playable: Bool)] { db?.heroCandidates() ?? [] }
    func dbTopDirectors() -> [(name: String, count: Int)] { db?.topDirectors() ?? [] }
    func dbByDirector(_ name: String, homeOnly: Bool = false) -> [Catalog.Item] { db?.byDirector(name, homeOnly: homeOnly) ?? [] }
    func dbByPerson(_ name: String, id: Int? = nil) -> [Catalog.Item] { db?.byPerson(name, id: id) ?? [] }   // #4
    /// Raw JSON for a browse page — fast SQLite read on main; decode off-main.
    func dbBrowsePageJSON(_ facets: CatalogFacets, sort: CatalogDB.Sort = .popular,
                          limit: Int = 300, offset: Int = 0) -> [String] {
        db?.browsePageJSON(facets, sort: sort, limit: limit, offset: offset) ?? []
    }
    func dbBrowse(_ facets: CatalogFacets, sort: CatalogDB.Sort = .popular, limit: Int = 60) -> [Catalog.Item] {
        db?.browse(facets, sort: sort, limit: limit) ?? []
    }
    func dbBrowseCount(_ facets: CatalogFacets) -> Int { db?.browseCount(facets) ?? 0 }
    func dbFacetOptions(_ facet: CatalogFacet, given facets: CatalogFacets) -> [FacetOption] {
        db?.facetOptions(facet, given: facets) ?? []
    }
    func dbByCollection(_ id: String, limit: Int = 2000) -> [Catalog.Item] { db?.byCollection(id, limit: limit) ?? [] }
    func dbCollectionPosters(_ id: String) -> [URL] { db?.collectionPosters(id) ?? [] }
    func dbCollectionCount(_ id: String) -> Int { db?.collectionCount(id) ?? 0 }
    func dbRandomPlayable(contentType: String? = nil) -> Catalog.Item? { db?.randomPlayable(contentType: contentType) }
    func dbRandomFeatureFilm() -> Catalog.Item? { db?.randomFeatureFilm() }
    func dbRandomCommercials(limit: Int = 12) -> [Catalog.Item] { db?.randomCommercials(limit: limit) ?? [] }

    // Immersive-mode lineups (#2 cartoon / #3 party), shared by Surprise + Home so
    // both launch identical sessions.

    /// #2 Cartoon/Kids: COLOR cartoons kids enjoy — animation, never silent (those
    /// are pre-1930 B&W for older viewers), color-era leaning (year-weighted), with
    /// real artwork. Scary subjects are filtered out for a kid-safe set.
    func cartoonLineup() -> [Catalog.Item] {
        kidsCartoonPool(limit: 250)
    }

    /// Shared kid-friendly color-cartoon pool (used by cartoonLineup + Kids Mode).
    func kidsCartoonPool(limit: Int) -> [Catalog.Item] {
        let pool = dbBrowse(contentType: "animation", sort: .popular, limit: 600).filter { it in
            guard it.videoURLParsed != nil, it.hasDesignedArtwork, it.isRecommendable else { return false }
            if it.isSilentFilm == true { return false }   // Cartoon MODE excludes silent
            return !KidsRules.excluded(it)
        }
        // Color leads; B&W (non-silent, e.g. Betty Boop) stays available but de-emphasized.
        return Array(colorEmphasizedAnimation(pool).prefix(max(limit, 120)))
    }

    /// True for animation that is black-and-white or silent. Prefers the
    /// frame-verified color flag (Decision 025); falls back to silent + a pre-1930
    /// year for the few items not yet classified.
    func isBlackAndWhiteOrSilent(_ it: Catalog.Item) -> Bool {
        if it.isColor == true { return false }
        if it.isBlackAndWhite { return true }
        if it.isSilentFilm == true { return true }
        if let y = it.year, y < 1930 { return true }
        return false
    }

    /// Color-emphasis ordering for the cartoon surfaces (Cartoon Mode + the
    /// Cartoon channel): all COLOR animation first (shuffled for freshness), then
    /// a capped MINORITY of B&W/silent appended — so color leads and dominates the
    /// composition, while classic B&W/silent stays available but not emphasized.
    func colorEmphasizedAnimation(_ items: [Catalog.Item], bwFraction: Double = 0.15) -> [Catalog.Item] {
        let color = items.filter { !isBlackAndWhiteOrSilent($0) }.shuffled()
        let bw = items.filter { isBlackAndWhiteOrSilent($0) }.shuffled()
        let cap = max(3, Int(Double(color.count) * bwFraction))
        return color + Array(bw.prefix(cap))
    }

    /// #3 Party Play: muted background eye-candy — COLOR (never silent B&W), SHORT
    /// (≤ ~15 min so the wall keeps changing), and visually-engaging by subject
    /// (abstract / animation / nature / dance / light, etc.). Ranked so the most
    /// visual content leads.
    func partyLineup() -> [Catalog.Item] {
        let visual = Self.partyVisualKeywords
        var seen = Set<String>()
        var scored: [(Catalog.Item, Int)] = []
        let raw = dbBrowse(contentType: "animation", sort: .popular, limit: 250)
            + dbBrowse(contentType: "short-film", sort: .popular, limit: 250)
            + dbBrowse(genre: "Animation", sort: .popular, limit: 120)
        for it in raw {
            guard it.videoURLParsed != nil, it.hasDesignedArtwork, it.isRecommendable else { continue }
            guard it.isSilentFilm != true else { continue }           // color only
            guard !it.isBlackAndWhite else { continue }               // drop frame-classified B&W
            if let r = it.runtimeSeconds, r > 0, r > 15 * 60 { continue }   // short only
            guard seen.insert(it.archiveID).inserted else { continue }
            let blob = (it.genres + it.subjects + [it.title]).map { $0.lowercased() }.joined(separator: " ")
            let hits = visual.reduce(0) { $0 + (blob.contains($1) ? 1 : 0) }
            let isAnim = it.contentType == "animation"
            scored.append((it, hits * 3 + (isAnim ? 2 : 0) + (it.popularityScore ?? 0) / 25))
        }
        // Keep the most-visual 220, then shuffle so a session isn't identical.
        let ranked = scored.sorted { $0.1 > $1.1 }.prefix(220).map { $0.0 }
        return Array(ranked).shuffled()
    }

    /// Subject/genre words that signal visually-engaging, sound-optional content for
    /// Party Play (researched from the kinds of PD shorts that read well muted).
    static let partyVisualKeywords: [String] = [
        "abstract", "experimental", "avant-garde", "avant garde", "psychedelic",
        "kaleidoscope", "surreal", "animation", "animated", "cartoon", "color",
        "colour", "technicolor", "dance", "ballet", "music", "musical", "light",
        "fireworks", "nature", "scenic", "travelogue", "landscape", "flowers",
        "garden", "ocean", "underwater", "aquarium", "space", "nasa", "aurora",
        "fractal", "mandala", "op art", "oil", "liquid", "paint", "art", "visual",
        "fantasia", "rhythm", "geometric", "neon", "carnival", "parade",
    ]

    // MARK: - Kids / Cartoon Mode (#1)

    /// Well-known cartoon characters/series kids recognize, each with the
    /// distinctive title/subject term(s) that identify it. Only the ones with
    /// actual catalog matches are surfaced (see kidsCharacters()). Most Looney
    /// Tunes headliners (Bugs, Tweety) aren't public domain, but Porky, Daffy,
    /// and "Looney Tunes"-tagged items are present, so they appear.
    static let kidsCharacterDefs: [(name: String, terms: [String])] = [
        ("Popeye",              ["popeye"]),
        ("Betty Boop",          ["betty boop"]),
        ("Porky Pig",           ["porky"]),
        ("Mr. Magoo",           ["magoo"]),
        ("Looney Tunes",        ["looney tunes", "looney"]),
        ("Felix the Cat",       ["felix"]),
        ("Daffy Duck",          ["daffy"]),
        ("Bosko",               ["bosko"]),
        ("Mighty Mouse",        ["mighty mouse"]),
        ("Casper",              ["casper"]),
        ("Mickey Mouse",        ["mickey mouse"]),
        ("Superman",            ["superman"]),
        ("Little Lulu",         ["little lulu"]),
        ("Gulliver",            ["gulliver"]),
        ("Gerald McBoing-Boing", ["mcboing"]),
        ("Bimbo",               ["bimbo"]),
    ]

    /// Characters that have at least a few cartoons, each with its items + a cover.
    /// Substring match over the kid-safe cartoon pool (the FTS search was too strict
    /// and only ever surfaced Popeye + Betty Boop).
    func kidsCharacters() -> [(name: String, items: [Catalog.Item])] {
        let pool = dbBrowse(contentType: "animation", sort: .popular, limit: 1500).filter { it in
            guard it.isSilentFilm != true, it.hasDesignedArtwork, it.videoURLParsed != nil,
                  it.isRecommendable else { return false }
            return !KidsRules.excluded(it, scary: ["horror", "nightmare", "macabre"])
        }
        return Self.kidsCharacterDefs.compactMap { name, terms in
            let lc = terms.map { $0.lowercased() }
            let items = pool.filter { it in
                let hay = it.title.lowercased() + " "
                    + it.subjects.map { $0.lowercased() }.joined(separator: " ")
                return lc.contains(where: hay.contains)
            }
            return items.count >= 3 ? (name, items) : nil
        }
    }

    /// Themed cartoon collections (era + type), each non-empty, for Kids Mode.
    func kidsCollections() -> [(title: String, items: [Catalog.Item])] {
        let pool = kidsCartoonPool(limit: 600)
        func byDecade(_ d: Int) -> [Catalog.Item] { pool.filter { $0.decade == d } }
        func byWords(_ words: [String]) -> [Catalog.Item] {
            pool.filter { KidsRules.mentions(words, in: $0.genres + $0.subjects + [$0.title]) }
        }
        let groups: [(String, [Catalog.Item])] = [
            ("Color Classics",   byWords(["color", "colour", "technicolor"])),
            ("Funny Animals",    byWords(["mouse", "cat", "dog", "rabbit", "bear", "duck", "pig", "fox", "squirrel"])),
            ("Sing-Along",       byWords(["song", "music", "sing", "musical", "jazz", "band", "melody"])),
            ("Fairy Tales",      byWords(["fairy", "tale", "prince", "princess", "king", "queen", "castle", "giant", "witch", "gnome", "elf"])),
            ("Under the Sea",    byWords(["sea", "ocean", "fish", "underwater", "mermaid", "whale", "pirate", "sailor", "boat", "ship"])),
            ("Space & Robots",   byWords(["space", "rocket", "planet", "moon", "robot", "mars", "martian", "future"])),
            ("Spooky Fun",       byWords(["ghost", "spooky", "haunted", "skeleton", "goblin"])),
            ("Holidays",         byWords(["christmas", "santa", "holiday", "new year", "easter", "halloween"])),
            ("Circus & Clowns",  byWords(["circus", "clown", "carnival", "ringmaster"])),
            ("Wild West",        byWords(["cowboy", "west", "western", "ranch", "rodeo"])),
            ("Birds of a Feather", byWords(["bird", "owl", "crow", "chicken", "rooster", "penguin", "stork"])),
            ("Bugs & Bees",      byWords(["bug", "bee", "ant", "insect", "spider", "grasshopper", "fly"])),
            ("Things That Go",   byWords(["car", "auto", "airplane", "plane", "train", "truck", "race"])),
            ("Super Heroes",     byWords(["superman", "hero", "super"])),
            ("Big Adventures",   byWords(["adventure", "jungle", "island", "treasure", "explorer", "safari"])),
            ("Dance Party",      byWords(["dance", "ballet", "party", "swing"])),
            ("Fables & Morals",  byWords(["fable", "aesop", "moral", "lesson"])),
            ("Laugh-Out-Loud",   byWords(["comedy", "slapstick", "gag", "funny", "laugh"])),
            ("1930s Toons",      byDecade(1930)),
            ("1940s Toons",      byDecade(1940)),
            ("1950s Toons",      byDecade(1950)),
        ]
        // Dedupe each group and require enough to fill a row; keep declared order.
        return groups.compactMap { name, items in
            var seen = Set<String>()
            let uniq = items.filter { seen.insert($0.archiveID).inserted }
            return uniq.count >= 6 ? (name, uniq) : nil
        }
    }
    func dbRandomSeries() -> Catalog.Item? { db?.randomSeries() }
    func dbRandomByGenre(_ genres: [String]) -> Catalog.Item? { db?.randomByGenre(genres) }
    func dbSeriesCard(slug: String) -> Catalog.Item? { db?.seriesCard(slug: slug) }

    /// Catalog readiness: true once any DB (seed or full) is open. Replaces the
    /// old `catalog != nil` gate now that the JSON load is gone.
    var isReady: Bool { db != nil }

    /// Accent color for a category, parsed from `featured.json`.
    func accentColor(forCategory id: String?) -> Color {
        guard let id, let hex = featured?.category(id: id)?.accent else { return .accentColor }
        return Color(hex: hex) ?? .accentColor
    }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >>  8) & 0xFF) / 255
        let b = Double( v        & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

#endif
