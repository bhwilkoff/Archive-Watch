import Foundation
import SQLite3   // system module on tvOS — no third-party package (Decision 017)

// Read-only query layer over the prebuilt catalog SQLite (Decision 017,
// docs/architecture/catalog-delivery.md). The app queries the DB on disk and
// decodes only the rows a screen needs — so resident memory is the visible
// rows, not the whole catalog. Rows come back as `Catalog.Item` decoded from
// the `item_json` blob, so the models are identical to the JSON path.
//
// Reads are fast (indexed, LIMIT-bounded) so they run synchronously on the
// main actor; downloading/swapping the DB file is async and lives in
// CatalogRefreshService.

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// How long a film runs, as a Browse filter (2026-09-26, from the Orphaned
/// Films research). Bands over the upload's own `runtimeSeconds`, chosen from
/// the catalog: of 11,006 features, ~12% run under an hour, ~60% an hour to
/// 90 minutes, ~28% longer. Labels are whole words — never abbreviated.
enum RuntimeBand: String, CaseIterable, Hashable, Sendable, Identifiable {
    case underHour, hourTo90, over90
    var id: String { rawValue }
    var label: String {
        switch self {
        case .underHour: return "Under 60 minutes"
        case .hourTo90: return "60 to 90 minutes"
        case .over90: return "Over 90 minutes"
        }
    }
    /// A SQL condition on `i.runtimeSeconds`; unknown runtimes never match.
    var sql: String {
        switch self {
        case .underHour: return "i.runtimeSeconds > 0 AND i.runtimeSeconds < 3600"
        case .hourTo90: return "i.runtimeSeconds >= 3600 AND i.runtimeSeconds <= 5400"
        case .over90: return "i.runtimeSeconds > 5400"
        }
    }
}

/// What a person has narrowed a catalog grid to. Every facet combines with
/// every other (AND), and no surface may honor only some of them.
struct CatalogFacets: Hashable, Sendable {
    var contentType: String? = nil
    var genre: String? = nil
    var decade: Int? = nil
    var runtime: RuntimeBand? = nil
    var keyword: String? = nil
    var studio: String? = nil

    var isEmpty: Bool { self == CatalogFacets() }
}

/// One choice in a filter list, with how many titles choosing it would show.
struct FacetOption: Hashable, Sendable, Identifiable {
    let value: String
    let count: Int
    var id: String { value }
}

enum CatalogFacet: String, CaseIterable, Hashable, Sendable, Identifiable {
    case type, genre, decade, length, theme, studio
    var id: String { rawValue }
    var label: String {
        switch self {
        case .type: return "Type"
        case .genre: return "Genre"
        case .decade: return "Decade"
        case .length: return "Length"
        case .theme: return "Theme"
        case .studio: return "Studio"
        }
    }
}

final class CatalogDB {
    private let handle: OpaquePointer
    private let decoder = JSONDecoder()

    /// Where a title stands in A to Z: at its first word, past a quotation mark or a bracket,
    /// and past The, A or An, as a library files it. 613 titles stood ahead of A for a quotation
    /// mark and 5,500 under T and A for an article. The same text in Swift and Kotlin
    /// (tools/test_title_order.py). Numbers and other alphabets follow, both ways:
    /// A to Z opens on A, not on 400 reel numbers.
    static let titleOrder = #"(CASE WHEN LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') LIKE 'the %' THEN LTRIM(SUBSTR(LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-'), 5), ' "''“”‘’(') WHEN LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') LIKE 'an %' THEN LTRIM(SUBSTR(LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-'), 4), ' "''“”‘’(') WHEN LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') LIKE 'a %' THEN LTRIM(SUBSTR(LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-'), 3), ' "''“”‘’(') ELSE LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') END)"#

    /// `reverseAlphabetical` (Z–A) because a 400-row grid is a long swipe from
    /// the bottom (a viewer, 2026-10-25). Raw values are the persisted choice
    /// (`SortMemory`), so they never change once shipped.
    enum Sort: String, CaseIterable { case popular, rating, alphabetical, reverseAlphabetical, newest, oldest }

    /// `browseSQL`'s ORDER BY, in Swift, for result sets that are already in
    /// memory — the person / keyword / studio routes are single capped fetches
    /// (Decision 046) and cannot be re-queried with a different order.
    ///
    /// It lives HERE, next to the SQL it mirrors, because the alternative is a
    /// copy per platform drifting away from the query. The subtle row is the
    /// year-less one: SQLite orders NULL FIRST on ASC, which is why `.oldest`
    /// carries an explicit `year IS NULL` term above, and why both cases below
    /// sort a year-less title LAST rather than letting `nil` win a comparison.
    static func ordered(_ list: [Catalog.Item], by sort: Sort) -> [Catalog.Item] {
        switch sort {
        case .popular:
            return list                     // already in the query's own order
        case .alphabetical:
            return TitleOrder.sorted(list, title: \.title)
        case .reverseAlphabetical:
            return TitleOrder.sorted(list, descending: true, title: \.title)
        case .newest:
            return list.sorted { ($0.year ?? Int.min) > ($1.year ?? Int.min) }
        case .oldest:
            return list.sorted { ($0.year ?? Int.max) < ($1.year ?? Int.max) }
        case .rating:
            // The pipeline's rank (Decision 171); a tie falls to title rather
            // than to whatever order the rows arrived in.
            return list.sorted {
                Catalog.Item.ratedBefore($0, $1)
                    ?? ($0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending)
            }
        }
    }

    /// Opens the DB read-only. Returns nil if the file is missing/corrupt.
    init?(path: String) {
        var h: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY
        guard sqlite3_open_v2(path, &h, flags, nil) == SQLITE_OK, let h else {
            if let h { sqlite3_close(h) }
            return nil
        }
        self.handle = h
        // mmap OFF: if the DB file is corrupted under disk pressure, an mmap'd read faults the process
        // (EXC_BAD_ACCESS) instead of returning a recoverable SQLITE_CORRUPT we can handle.
        sqlite3_exec(h, "PRAGMA mmap_size=0;", nil, nil, nil)
        // `playable` arrived after this app shipped, so a build running against a
        // still-cached older DB would hit "no such column" — and a failed prepare
        // returns [], silently EMPTYING the shelves that gate on it. Probe once
        // and drop the clause when it's absent; the shelf is merely ungated until
        // the next catalog refresh lands. Must be assigned before any method call
        // on self (metaInt below) — all stored properties initialized first.
        hasPlayableColumn = Self.columnExists(h, table: "items", column: "playable")
        hasHiddenGemColumn = Self.columnExists(h, table: "items", column: "hiddenGem")
        hasRelatedTable = Self.columnExists(h, table: "item_related", column: "related")
        hasDirectorRank = Self.columnExists(h, table: "director_rank", column: "rank")
        hasNoRecommendColumn = Self.columnExists(h, table: "items", column: "noRecommend")
        hasTVmazeRatingColumn = Self.columnExists(h, table: "items", column: "tvmazeRating")
        hasRatingRankColumn = Self.columnExists(h, table: "items", column: "ratingRank")
        hasRightsBucketColumn = Self.columnExists(h, table: "items", column: "rightsBucket")
        // Fail fast if it isn't actually our schema.
        guard metaInt("itemCount") != nil else {
            sqlite3_close(h); return nil
        }
    }

    /// True when `table` has `column` (PRAGMA table_info).
    private static func columnExists(_ h: OpaquePointer, table: String, column: String) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(h, "PRAGMA table_info(\(table));", -1, &stmt, nil) == SQLITE_OK
        else { return false }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 1), String(cString: c) == column { return true }
        }
        return false
    }

    private let hasPlayableColumn: Bool
    private let hasHiddenGemColumn: Bool
    private let hasRelatedTable: Bool
    private let hasDirectorRank: Bool
    private let hasNoRecommendColumn: Bool
    private let hasTVmazeRatingColumn: Bool
    private let hasRatingRankColumn: Bool
    /// The bundled seed DB (first launch only) predates the rights audit's
    /// column; the rights clauses fall back to the calendar there instead of
    /// failing to prepare and emptying Home.
    private let hasRightsBucketColumn: Bool

    /// Decision 149: never CHOSEN for the viewer (propaganda). Every surface
    /// that picks films carries this; Search, Detail and Browse do not.
    /// Empty (no-op) on an older DB.
    private var noRecAnd: String { hasNoRecommendColumn ? "AND COALESCE(i.noRecommend, 0) = 0" : "" }

    /// Restricts a surface to titles whose bytes were verified playable
    /// (tools/check_liveness.py). Applied to the most PROMINENT surfaces only —
    /// the marquee and the community shelves — so the app never showcases a
    /// title that turns out not to play, while Browse/Search keep the full
    /// catalog available as coverage climbs. Empty (no-op) on an older DB.
    private var verifiedAnd: String { hasPlayableColumn ? "AND i.playable = 1" : "" }

    deinit { sqlite3_close(handle) }

    /// Whether a downloaded catalog may replace the open one. A floor, not
    /// "at least as many": a rights audit that hides titles makes a correct
    /// catalog SMALLER, and requiring growth kept the old one forever. What it
    /// refuses is a catalog too small to be a real one.
    static func isPlausibleReplacement(itemCount new: Int, replacing current: Int) -> Bool {
        new >= min(current, 5_000)
    }

    // MARK: - Decoding

    private func decode(_ json: String) -> Catalog.Item? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? decoder.decode(Catalog.Item.self, from: data)
    }

    /// Run a query whose first column is an item_json blob → [Catalog.Item].
    /// True once a read on THIS handle came back corrupt. Per-instance rather
    /// than global: each opened file answers for itself, and it keeps the flag
    /// off shared mutable state.
    private var sawCorruption = false
    /// Told once, on the main actor, when the file behind this handle cannot be
    /// read. Discarding it and waiting for the next launch left every shelf empty
    /// until the viewer quit the app (owner, 2026-12-16).
    var onUnreadable: (@MainActor () -> Void)?

    /// Reads from the far end of the file as well as the near one: a torn
    /// download opens cleanly and fails only further in.
    var canBeRead: Bool {
        for sql in ["SELECT COUNT(*) FROM items", "SELECT json FROM item_json ORDER BY rowid DESC LIMIT 1"] {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return false }
        }
        return true
    }

    private func items(_ sql: String, _ binds: [String] = []) -> [Catalog.Item] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (i, b) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), b, -1, SQLITE_TRANSIENT)
        }
        var out: [Catalog.Item] = []
        // The step result is CHECKED, not just compared against SQLITE_ROW.
        //
        // `while sqlite3_step(...) == SQLITE_ROW` treats every non-row answer
        // as "end of results", so a torn database file ended the loop and
        // returned [] — silently empty shelves, indistinguishable from a
        // filter that matched nothing. `sqlite3_open` reads pages near the
        // START of the file and `init?` confirms the schema with one `meta`
        // lookup, so a download torn further in opens cleanly and only fails
        // HERE, on the first real query.
        //
        // Android hit this first and its `queryRaw` recovers by discarding the
        // download and its ETag. This is that fix, arriving on Apple after a
        // tvOS crash report showed `sqlite3_step` under `CatalogDB.browse`
        // from `HomeView.rebuild()` on an Apple TV 4K (2nd generation).
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                if let c = sqlite3_column_text(stmt, 0),
                   let it = decode(String(cString: c)) {
                    out.append(it)
                }
                continue
            }
            if rc != SQLITE_DONE { noteBadRead(rc) }
            break
        }
        return out
    }

    /// A read that ended in something other than DONE or ROW.
    ///
    /// Only the codes that mean THE FILE IS BAD trigger a discard. A BUSY or
    /// LOCKED read is transient and must not throw away a good catalog —
    /// deleting ~27,000 titles because one query was interrupted would be a
    /// far worse bug than the one being fixed.
    private func noteBadRead(_ rc: Int32) {
        let fatal = [SQLITE_CORRUPT, SQLITE_NOTADB, SQLITE_IOERR, SQLITE_CANTOPEN]
        guard fatal.contains(rc) else {
            print("[CatalogDB] read ended rc=\(rc) (transient; catalog kept)")
            return
        }
        guard !sawCorruption else { return }   // report once, not once per query
        sawCorruption = true
        awdiag("AWDB unreadable catalog rc=%d", Int(rc))
        // Hop rather than block the read that is already failing.
        let tell = onUnreadable
        Task { @MainActor in tell?() }
    }

    private func scalarRows(_ sql: String, _ binds: [String] = []) -> [(String, Int)] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (i, b) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), b, -1, SQLITE_TRANSIENT)
        }
        var out: [(String, Int)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let key = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            out.append((key, Int(sqlite3_column_int64(stmt, 1))))
        }
        return out
    }

    /// Two TEXT columns. `scalarRows` reads (text, integer), which cannot carry
    /// a pair of ids.
    private func pairRows(_ sql: String, _ binds: [String] = []) -> [(String, String)] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (i, b) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), b, -1, SQLITE_TRANSIENT)
        }
        var out: [(String, String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let a = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let b = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            out.append((a, b))
        }
        return out
    }

    // MARK: - Meta

    func metaInt(_ key: String) -> Int? {
        let r = scalarRows("SELECT value, 0 FROM meta WHERE key=?", [key])
        return r.first.flatMap { Int($0.0) }
    }
    func metaString(_ key: String) -> String? {
        scalarRows("SELECT value, 0 FROM meta WHERE key=?", [key]).first?.0
    }

    /// Decision 012 adult filter — set from AppStore.hideAdultContent. When
    /// true, queries exclude items the build flagged isAdult=1.
    var hideAdult = true
    private var adultAnd: String { hideAdult ? "AND i.isAdult = 0" : "" }

    /// Content-type categories the user has hidden in Settings (#4). Applied
    /// app-wide (Home + Browse + Search) like the adult filter. Values are
    /// app-defined contentType strings, so safe to inline.
    var hiddenTypes: Set<String> = []
    private var typeAnd: String {
        guard !hiddenTypes.isEmpty else { return "" }
        let list = hiddenTypes.map { "'\($0)'" }.joined(separator: ",")
        var clause = "AND i.contentType NOT IN (\(list))"
        // Documentary is a subject, so its category is found by genre (see
        // browseFilter) and must be hidden by it: by type alone the Settings
        // switch hid 12 titles of about 1,900.
        if hiddenTypes.contains("documentary") {
            clause += """
                 AND (i.contentType IN ('animation','tv-series','tv-special','tv-episode')
                      OR i.archiveID NOT IN (SELECT archiveID FROM item_genres WHERE genre = 'Documentary'))
                """
        }
        return clause
    }

    /// Editorial demotion (featured.json `deprioritizedSeries`): series whose
    /// episode rights are uncertain sort to the END of TV lists instead of
    /// leading them — still searchable and playable, just never the marquee
    /// (owner direction 2026-06-11 re: SNL). Set from AppStore on DB swap.
    var demotedIDs: Set<String> = []
    private var demoteOrder: String {
        guard !demotedIDs.isEmpty else { return "" }
        let list = demotedIDs
            .map { "'\($0.replacingOccurrences(of: "'", with: "''"))'" }
            .joined(separator: ",")
        return "(i.archiveID IN (\(list))) ASC, "
    }

    /// Home-advertising gate: keep modern, uncertain-rights movies OFF the home
    /// surfaces while still admitting everything that's confidently free to show.
    /// An item qualifies for Home if EITHER:
    ///   • its rights are explicitly public_domain / creative_commons (any year —
    ///     this is how post-1977 gov/PD content like NASA stays eligible), OR
    ///   • it has a known release year in the cinema-history window 1888–1977
    ///     (PD-by-age era; no rights tag needed).
    /// A post-1977 film with reserved/unknown rights — i.e. a modern movie we
    /// can't vouch for — fails both and is hidden from Home (measured: blocks
    /// ~230 items, drops ZERO items from any curated shelf). year-null + non-PD
    /// is also blocked (a wrong-match item whose year we nulled must not sneak
    /// back onto the marquee). NOT applied to Browse/Search — the full catalog
    /// stays available there.
    /// HOME USES THE AUDIT'S VERDICT, NOT THE UPLOADER'S CLAIM.
    ///
    /// This was `rightsStatus IN ('public_domain','creative_commons') OR year
    /// <= 1977`, and `rightsStatus` is what the ARCHIVE ITEM says about
    /// itself — a field `docs/TVOS-STUDIO-RUNBOOK.md` §3 already warns about
    /// in another context: *"Do not pick on `rightsStatus`. That field is
    /// `public_domain` for 39,164 items; the Studio gates on the AUDIT's
    /// bucket, which is narrower by an order of magnitude."* The Studio took
    /// that lesson and Home never did.
    ///
    /// Owner, 2026-09-20: *"I keep seeing nazi movies, controversial films,
    /// and things with questionable public domain status."* Measured at the
    /// top of Home's own popularity ordering: Yojimbo, The Pink Panther, The
    /// Grapes of Wrath, High and Low, Jason and the Argonauts — every one
    /// `rightsStatus = public_domain`, every one a film a studio still owns,
    /// and every one `rightsBucket = presumed_pd`, which Decision 027's audit
    /// means as "1929-1963, kept on the ERA rather than on evidence".
    ///
    /// So Home asks the audit. `renewal_zone` and `renewal_zone_bw` are the
    /// buckets the audit marks **report**, not keep — 1964-77, unresolved
    /// until somebody checks a renewal — and unresolved is not a thing to put
    /// in front of a viewer. Measured cost: 19,776 -> 17,975 eligible items,
    /// which is 9% and leaves every shelf far above `minPerShelf`.
    ///
    /// `presumed_pd` STAYS on Home, and that is a deliberate line rather than
    /// an oversight: 10,668 items turn on it, hiding them is a Decision 027
    /// content call reserved for the owner, and the marquee is protected
    /// separately by `heroSafeBuckets` below.
    /// AND `presumed_pd` DOES NOT APPLY TO FOREIGN FILMS, because a statute
    /// says so.
    ///
    /// That bucket is a US RENEWAL-LAPSE assumption: between 1929 and 1963 a
    /// work had to be renewed and a great many were not, so the audit keeps
    /// them. **The URAA (1996) restored US copyright in foreign works that had
    /// fallen into the public domain here for failure to comply with US
    /// formalities.** So for a non-US film the assumption is not merely weak
    /// evidence — it is the thing Congress specifically reversed.
    ///
    /// The measurement is its own argument. The 2,412 non-English
    /// `presumed_pd` items on Home are led by Yojimbo, High and Low, Throne of
    /// Blood, Sanjuro and The Bad Sleep Well (Toho), Tokyo Story and Harakiri
    /// (Shochiku), The Seventh Seal and Wild Strawberries (Svensk
    /// Filmindustri), The Wages of Fear and Mon Oncle. That is a Criterion
    /// shelf, and every title on it is licensed commercially today. Owner,
    /// 2026-09-20: *"things with questionable public domain status."*
    ///
    /// Cost: 17,975 -> 15,563 on Home, 13%. Items with NO language recorded
    /// stay — 1,811 of them — because absence of evidence is not evidence, and
    /// this rule should bite only where the catalogue actually says the film
    /// is foreign.
    ///
    /// Home only. Browse and Search still carry the whole catalogue, and
    /// nothing is hidden: this is about what the app PUTS IN FRONT of someone.
    private var homeAnd: String { homeRightsAnd + " " + noRecAnd }
    private var homeRightsAnd: String {
        guard hasRightsBucketColumn else {
            // The audit's keep buckets by era: by age, the presumed band, undated.
            return "AND (i.year IS NULL OR i.year <= 1963) " +
                "AND NOT (COALESCE(i.year, 0) > \(StudioRights.lastPublicDomainYear()) " +
                "AND i.language IS NOT NULL AND i.language <> '' " +
                "AND lower(i.language) NOT IN ('en','eng','english'))"
        }
        return homeRightsAuditAnd
    }
    private let homeRightsAuditAnd =
        "AND i.rightsBucket IN ('safe_pd_age','safe_gov','safe_archive_license'," +
        "'safe_cc','presumed_pd','unknown_year') " +
        "AND NOT (i.rightsBucket = 'presumed_pd' " +
        "AND i.language IS NOT NULL AND i.language <> '' " +
        "AND lower(i.language) NOT IN ('en','eng','english'))"

    /// Commercials (contentType 'commercial') are interstitial + collection
    /// content (vintage ads — see docs/design/channels-tv-guide.md). They must
    /// NEVER clutter Home/Browse/Search/Surprise-by-film. They surface ONLY via
    /// the Commercials collection (byCollection), the Random Commercial action
    /// (randomPlayable(contentType:"commercial")), and channel breaks
    /// (randomCommercials). This clause is applied to every general surface;
    /// the three intentional surfaces omit it.
    private let notCommercial = "AND i.contentType != 'commercial'"

    /// The HERO's evidence bar (`Catalog.Item.isHeroRightsSafe`) as SQL, for
    /// the three community rows (owner, 2026-09-25): they were ~90% presumed-PD
    /// studio films. `tools/test_hero_rule_parity.py` holds it to the others.
    private let heroRightsAnd =
        "AND i.rightsBucket IN ('safe_pd_age','safe_gov','safe_cc') " +
        "AND NOT (i.year >= 1978 AND i.rightsBucket <> 'safe_pd_age')"
    /// `heroRightsAnd`, or by age alone on a DB without the audit's column.
    private var heroRights: String {
        hasRightsBucketColumn ? heroRightsAnd
            : "AND i.year IS NOT NULL AND i.year <= \(StudioRights.lastPublicDomainYear())"
    }

    /// Standalone/atomic TV — tv-special (specials + un-folded episodes) and
    /// tv-episode (first-class episode items, Decision 045) — must NEVER appear
    /// on film surfaces: Home discovery shelves, Random Film, director/quality
    /// rows (owner directive 2026-06-18: "TV shows should never appear in
    /// Movies"). tv-series cards are handled per-query (they DO lead TV shelves).
    /// tv-specials surface via the TV tab's TV Specials grid; tv-episodes via the
    /// series Detail + favorites/playlists/SEARCH (episodes ARE searchable — see
    /// `search`, which keeps every type while this drops them here).
    private let notStandaloneTV = "AND i.contentType NOT IN ('tv-special','tv-episode')"

    /// Search returns EVERY content type the viewer's settings allow, TV
    /// specials included. It used to drop `tv-special` (Decision 045, when a
    /// special was mostly an un-folded episode duplicating an episode item);
    /// by 2026-09 specials were standalone programs with no other door into
    /// search — a viewer found a 1959 "Maigret" on Roku and could not find it
    /// on Apple TV "using menus or search" (r/classicfilms). Web, Roku and
    /// Android never excluded them. One archiveID is one row, so there is no
    /// duplicate to guard against.

    // MARK: - Queries the views use

    /// One Home shelf. Items with real designed artwork lead (#7 — never put a
    /// poster-less tile ahead of one that has a real poster), then stored
    /// position order.
    ///
    /// `homeAnd` IS applied: a curated shelf must not surface a modern,
    /// uncertain-rights film. The gate is the year/rights one (1888–1977 OR
    /// PD/CC), NOT the old rights-required cap that starved NASA — measured to
    /// drop zero items from every current shelf while blocking modern strays.
    /// `allowStandaloneTV` is set by a shelf whose declared category IS
    /// television (featured.json `"category": "tv-series"`), mirroring the rule
    /// browseSQL already follows: a caller that explicitly asks for TV should
    /// get TV, not an empty result. Without it, `notStandaloneTV` excluded
    /// `tv-special` from EVERY shelf — including the three Classic TV decade
    /// shelves, whose entire membership is tv-special. The pipeline filled them
    /// daily (463 / 279 / 253 items, all playable, all with designed artwork)
    /// and Home rendered zero, so the shelves fell under `minPerShelf` and were
    /// hidden. Nothing failed: the query was valid and returned nothing, which
    /// is the same shape as the Classic TV browse bug and Decision 050's empty
    /// Hidden Gems.
    ///
    /// `tv-episode` stays excluded either way — a loose episode on Home belongs
    /// to a series and should be reached through it (Decision 045).
    func shelf(_ shelfID: String, limit: Int = 80,
               allowStandaloneTV: Bool = false) -> [Catalog.Item] {
        let tvClause = allowStandaloneTV
            ? "AND i.contentType != 'tv-episode'"
            : notStandaloneTV
        return items("""
            SELECT j.json FROM item_shelves s
            JOIN item_json j USING(archiveID)
            JOIN items i USING(archiveID)
            WHERE s.shelfID = ?1 \(adultAnd) \(homeAnd) \(notCommercial) \(tvClause) \(typeAnd) \(verifiedAnd)
            ORDER BY i.hasRealArtwork DESC, s.position
            LIMIT \(limit)
        """, [shelfID])
    }

    /// A shelf's members as light rows (id + the columns `dedupKey` needs),
    /// professional art only (`Catalog.Item.hasProfessionalArtwork` in SQL). Home
    /// shuffles and de-duplicates these and decodes only what it shows.
    struct ShelfKey { let id: String; let dedupKey: String }
    func shelfKeys(_ shelfID: String, limit: Int = 80,
                   allowStandaloneTV: Bool = false) -> [ShelfKey] {
        let tvClause = allowStandaloneTV
            ? "AND i.contentType != 'tv-episode'"
            : notStandaloneTV
        var stmt: OpaquePointer?
        let sql = """
            SELECT i.archiveID, i.imdbID, i.title, i.year FROM item_shelves s
            JOIN items i USING(archiveID)
            WHERE s.shelfID = ?1 \(adultAnd) \(homeAnd) \(notCommercial) \(tvClause) \(typeAnd) \(verifiedAnd)
              AND COALESCE(i.hasRealArtwork, COALESCE(i.artworkSource, '') <> 'archive') = 1
              AND COALESCE(i.artworkSource, '') <> 'generated'
            ORDER BY s.position
            LIMIT \(limit)
            """
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, shelfID, -1, SQLITE_TRANSIENT)
        var out: [ShelfKey] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let imdb = sqlite3_column_text(stmt, 1).map { String(cString: $0) }
            let title = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let year: Int? = sqlite3_column_type(stmt, 3) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, 3))
            out.append(ShelfKey(id: id, dedupKey: Catalog.Item.dedupKey(
                archiveID: id, imdbID: imdb, title: title, year: year)))
        }
        return out
    }

    /// Curated/explicit list of archiveIDs (e.g. editor's picks from featured.json).
    func itemsByIDs(_ ids: [String]) -> [Catalog.Item] {
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let rows = items("SELECT json FROM item_json WHERE archiveID IN (\(placeholders))", ids)
        // Preserve the requested order.
        var byID = Dictionary(rows.map { ($0.archiveID, $0) }, uniquingKeysWith: { a, _ in a })
        // A saved id that no longer resolves is usually not gone — its copy was
        // merged into a better one (Decision 040), and the film is still here
        // under the survivor's id. Without this the favorite simply disappears.
        let missing = ids.filter { byID[$0] == nil }
        if !missing.isEmpty {
            for (old, item) in resolveAliases(missing) { byID[old] = item }
        }
        return ids.compactMap { byID[$0] }
    }

    /// Saved ids (favorites, playlists, history) resolved to their titles, each
    /// paired with the id AS STORED: a merged-away id resolves to its survivor,
    /// whose archiveID differs, and a remove or a lookup must use the stored
    /// one. A title saved under two ids appears once, at its first place.
    func storedItems(_ ids: [String]) -> [(storedID: String, item: Catalog.Item)] {
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let rows = items("SELECT json FROM item_json WHERE archiveID IN (\(placeholders))", ids)
        var byID = Dictionary(rows.map { ($0.archiveID, $0) }, uniquingKeysWith: { a, _ in a })
        let missing = ids.filter { byID[$0] == nil }
        if !missing.isEmpty {
            for (old, item) in resolveAliases(missing) { byID[old] = item }
        }
        var seen = Set<String>()
        var out: [(storedID: String, item: Catalog.Item)] = []
        for id in ids {
            guard let item = byID[id], seen.insert(item.archiveID).inserted else { continue }
            out.append((storedID: id, item: item))
        }
        return out
    }

    /// How many titles `storedItems` would return, without decoding any.
    func storedCount(_ ids: [String]) -> Int { Set(servedTargets(ids).values).count }

    /// How many stored ids no longer reach any card: removed, not merged.
    func unservedCount(_ ids: [String]) -> Int {
        let target = servedTargets(ids)
        return ids.filter { target[$0] == nil }.count
    }

    /// stored id -> the archiveID that serves it, following merges.
    private func servedTargets(_ ids: [String]) -> [String: String] {
        guard !ids.isEmpty else { return [:] }
        func present(_ list: [String]) -> Set<String> {
            let ph = list.map { _ in "?" }.joined(separator: ",")
            return Set(pairRows("SELECT archiveID, archiveID FROM item_json WHERE archiveID IN (\(ph))", list).map(\.0))
        }
        var target = Dictionary(present(ids).map { ($0, $0) }, uniquingKeysWith: { a, _ in a })
        let missing = ids.filter { target[$0] == nil }
        if !missing.isEmpty {
            let ph = missing.map { _ in "?" }.joined(separator: ",")
            let pairs = pairRows("SELECT oldID, newID FROM item_aliases WHERE oldID IN (\(ph))", missing)
            if !pairs.isEmpty {
                let alive = present(pairs.map(\.1))
                for (old, new) in pairs where alive.contains(new) { target[old] = new }
            }
        }
        return target
    }

    /// The uploads merged INTO a title (Decision 040), for its versions picker.
    func mergedIDs(into archiveID: String) -> [String] {
        pairRows("SELECT oldID, newID FROM item_aliases WHERE newID = ?", [archiveID]).map(\.0)
    }

    /// Follow merged-away ids to the card that replaced them.
    private func resolveAliases(_ ids: [String]) -> [(String, Catalog.Item)] {
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let pairs = pairRows(
            "SELECT oldID, newID FROM item_aliases WHERE oldID IN (\(placeholders))", ids)
        guard !pairs.isEmpty else { return [] }
        let survivors = itemsByIDsDirect(pairs.map { $0.1 })
        let byNew = Dictionary(survivors.map { ($0.archiveID, $0) },
                               uniquingKeysWith: { a, _ in a })
        return pairs.compactMap { old, new in byNew[new].map { (old, $0) } }
    }

    /// The un-aliased lookup, so alias resolution cannot recurse.
    private func itemsByIDsDirect(_ ids: [String]) -> [Catalog.Item] {
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        return items("SELECT json FROM item_json WHERE archiveID IN (\(placeholders))", ids)
    }

    /// The one WHERE for a browse filter, shared by `browseSQL`, `browseCount`
    /// and `facetOptions`, so a grid, its count and the counts in its filter
    /// lists are the same titles.
    ///
    /// `searching` widens "no type chosen" from films to everything findable,
    /// and the TV type from series cards to a show's specials and episodes too.
    private func browseFilter(_ f: CatalogFacets, year: Int? = nil,
                              searching: Bool = false) -> (where_: [String], binds: [String]) {
        let decade = f.decade, runtime = f.runtime
        // Series cards are excluded from general browse grids — but when the
        // caller EXPLICITLY asks for tv-series (the Classic TV category tile),
        // they ARE the result set. The old unconditional exclusion contradicted
        // the explicit filter and returned zero rows (owner report 2026-06-11:
        // "the Classic TV category contains no items").
        var where_: [String] = []
        var binds: [String] = []
        var contentType = f.contentType
        // The Documentary CATEGORY resolves by GENRE, not by contentType.
        //
        // contentType is a FORM axis (silent-film / short-film / feature-film);
        // "documentary" is a SUBJECT. Only 8 items were ever typed
        // `documentary`, while 1,109 carry the Documentary genre — so the
        // category tile was effectively empty and count-gated off Home while
        // the catalog held over a thousand documentaries (owner, 2026-07-19:
        // "There should be thousands of documentaries").
        //
        // Resolving by genre is ADDITIVE: a silent documentary stays in Silent
        // Era AND appears here. Re-typing them instead would have moved 396
        // silents, 297 shorts and 151 features out of their own categories —
        // filling one category by gutting three.
        //
        // `animation` is excluded: 29 genre-tagged items are cartoons (Betty
        // Boop), which are not documentaries whatever the tag says.
        if contentType == "documentary" {
            //
            // It is a condition of its own, never a default for `genre`: as one,
            // Documentary + Drama dropped Documentary and returned every drama.
            contentType = nil
            where_.append(Self.hasGenre)
            binds.append("Documentary")
            where_.append("i.contentType != 'animation'")
        }
        if searching, contentType == "tv-series" {
            where_.append("i.contentType IN ('tv-series','tv-special','tv-episode')")
        } else if searching, contentType == nil {
            // Films, shows and episodes alike.
        } else if contentType == "tv-series" {
            // The Classic TV category grid: series cards only, and only ones
            // with a real poster — a poster-less card in a curated category
            // tile reads as broken (owner direction 2026-06-11; the 28
            // poster-less series stay reachable via Browse→TV and Search).
            where_.append("i.contentType = 'tv-series'")
            where_.append("i.hasRealArtwork = 1")
        } else if contentType == "tv-special" {
            // The TV Specials grid (TV tab): standalone specials/episodes that
            // aren't (yet) folded into a series spine. Surfaced ONLY here.
            where_.append("i.contentType = 'tv-special'")
        } else if contentType == "tv-episode" {
            // Episode items are first-class (Decision 045); requestable explicitly
            // (the Clip Studio source browser) though never in general film browse.
            where_.append("i.contentType = 'tv-episode'")
        } else {
            // TV never appears in Movies/general browse — neither series cards
            // NOR tv-specials (owner directive 2026-06-18: "TV shows should
            // never appear in Movies"). Each has its own TV-tab surface.
            where_.append("i.contentType NOT IN ('tv-series','tv-special','tv-episode')")
            if let contentType { where_.append("i.contentType = ?"); binds.append(contentType) }
        }
        if hideAdult { where_.append("i.isAdult = 0") }
        // Commercials are never part of a general browse grid — only when the
        // caller explicitly asks for contentType == "commercial".
        if contentType != "commercial" { where_.append("i.contentType != 'commercial'") }
        if let decade { where_.append("i.decade = \(decade)") }
        if let runtime { where_.append(runtime.sql) }
        if let year { where_.append("i.year = \(year)") }   // #15 Public Domain Day (exact year)
        if let genre = f.genre { where_.append(Self.hasGenre); binds.append(genre) }
        if let keyword = f.keyword {
            where_.append("i.archiveID IN (SELECT archiveID FROM item_keywords WHERE keyword = ?)")
            binds.append(keyword)
        }
        if let studio = f.studio {
            where_.append("i.archiveID IN (SELECT archiveID FROM item_studios WHERE studio = ?)")
            binds.append(studio)
        }
        return (where_, binds)
    }

    private static let hasGenre = "i.archiveID IN (SELECT archiveID FROM item_genres WHERE genre = ?)"

    /// The choices for one facet that still give results under every OTHER
    /// facet already set, with the number of titles each would show. The
    /// facet's own choice is left out of the filter, so its list always offers
    /// the way to a different one.
    ///
    /// `matching` is a search in progress: the lists then count its results.
    func facetOptions(_ facet: CatalogFacet, given f: CatalogFacets, matching query: String? = nil,
                      limit: Int = 40) -> [FacetOption] {
        var rest = f
        func narrowed() -> (where_: [String], binds: [String]) {
            query.map { searchFilter($0, rest) } ?? browseFilter(rest)
        }
        func count(_ one: CatalogFacets) -> Int {
            query.map { searchCount($0, one) } ?? browseCount(one)
        }
        func grouped(_ table: String, _ column: String) -> [FacetOption] {
            let (where_, binds) = narrowed()
            return scalarRows("""
                SELECT x.\(column), COUNT(DISTINCT x.archiveID) c FROM \(table) x
                JOIN items i ON i.archiveID = x.archiveID
                WHERE \(where_.joined(separator: " AND ")) \(typeAnd)
                GROUP BY x.\(column) ORDER BY c DESC, x.\(column) LIMIT \(limit)
            """, binds).map { FacetOption(value: $0.0, count: $0.1) }
        }
        switch facet {
        case .type:
            rest.contentType = nil
            // Types overlap (a silent documentary is both), so each is counted
            // as the grid it opens, never as a GROUP BY.
            return (query == nil ? Self.filmTypes : Self.searchTypes).compactMap { type in
                var one = rest
                one.contentType = type
                let n = count(one)
                return n > 0 ? FacetOption(value: type, count: n) : nil
            }
        case .genre:
            rest.genre = nil
            return grouped("item_genres", "genre")
        case .theme:
            rest.keyword = nil
            return grouped("item_keywords", "keyword")
        case .studio:
            rest.studio = nil
            return grouped("item_studios", "studio")
        case .decade:
            rest.decade = nil
            let (where_, binds) = narrowed()
            return scalarRows("""
                SELECT i.decade, COUNT(*) FROM items i
                WHERE \(where_.joined(separator: " AND ")) \(typeAnd)
                  AND i.decade BETWEEN 1890 AND 2029
                GROUP BY i.decade ORDER BY i.decade
            """, binds).map { FacetOption(value: $0.0, count: $0.1) }
        case .length:
            return RuntimeBand.allCases.compactMap { band in
                var one = rest
                one.runtime = band
                let n = count(one)
                return n > 0 ? FacetOption(value: band.rawValue, count: n) : nil
            }
        }
    }

    /// The film grid's Type choices, in the order every platform lists them.
    static let filmTypes = ["feature-film", "silent-film", "short-film", "animation",
                            "documentary", "newsreel", "ephemeral"]
    /// Search finds television too.
    static let searchTypes = ["feature-film", "tv-series"] + filmTypes.dropFirst()

    /// Shared WHERE/ORDER builder so browse() and the off-main paging path
    /// (browsePageJSON) stay in lockstep.
    private func browseSQL(_ facets: CatalogFacets, year: Int? = nil,
                           sort: Sort, limit: Int, offset: Int, homeOnly: Bool) -> (String, [String]) {
        let (where_, binds) = browseFilter(facets, year: year)
        let order: String
        switch sort {
        case .popular:
            // Demoted series last; designed (professional) artwork leads, then
            // popularity. Series cards have NULL popularityScore, so
            // episodesCount breaks their ties — the deepest shows surface first.
            order = """
                \(demoteOrder)\
                (i.hasRealArtwork = 1 AND COALESCE(i.artworkSource,'') != 'generated') DESC, \
                COALESCE(i.popularityScore, 0) DESC, \
                COALESCE(i.episodesCount, 0) DESC, COALESCE(i.imdbVotes, 0) DESC, i.archiveID
                """
        case .rating:
            // The pipeline's rank (Decision 171): the largest crowd's rating
            // against that crowd's own average, discounted for a small crowd,
            // so an 8.6 from 90,000 votes leads a 9.2 from 13. An older DB
            // without it orders by the raw rating. Unrated titles stay
            // browsable at the tail. Every tie is broken: with none, ~400
            // unrated series came back in insertion (slug) order and read as
            // A–Z (2026-10-25).
            let r = hasRatingRankColumn ? "i.ratingRank"
                : hasTVmazeRatingColumn ? "COALESCE(i.imdbRating, i.tvmazeRating)" : "i.imdbRating"
            order = """
                \(demoteOrder)\
                \(r) IS NULL, \(r) DESC, \
                COALESCE(i.imdbVotes, 0) DESC, COALESCE(i.episodesCount, 0) DESC, \
                i.title COLLATE NOCASE ASC
                """
        // Ties end at the id: a page boundary inside a tied year may otherwise
        // repeat one film and skip another.
        case .alphabetical:        order = "\(Self.titleOrder) NOT GLOB '[A-Za-z]*', \(Self.titleOrder) COLLATE NOCASE ASC, i.title COLLATE NOCASE ASC, i.year ASC, i.archiveID"
        case .reverseAlphabetical: order = "\(Self.titleOrder) NOT GLOB '[A-Za-z]*', \(Self.titleOrder) COLLATE NOCASE DESC, i.title COLLATE NOCASE DESC, i.year ASC, i.archiveID"
        case .newest:       order = "i.year DESC, COALESCE(i.popularityScore, 0) DESC, i.archiveID"
        // SQLite orders NULL FIRST on ASC, so "Oldest" led with year-less
        // rows — page one was modern items with no year rather than the oldest
        // films. Found by the Android TV audit and identical here.
        case .oldest:       order = "i.year IS NULL, i.year ASC, COALESCE(i.popularityScore, 0) DESC, i.archiveID"
        }
        let sql = """
            SELECT j.json FROM items i
            JOIN item_json j USING(archiveID)
            WHERE \(where_.joined(separator: " AND ")) \(homeOnly ? homeAnd : "") \(typeAnd)
            ORDER BY \(order)
            LIMIT \(limit) OFFSET \(offset)
            """
        return (sql, binds)
    }

    /// Browse grid: filter by content type / decade / genre, sorted, paginated.
    func browse(contentType: String? = nil, decade: Int? = nil, genre: String? = nil,
                year: Int? = nil, sort: Sort = .popular, limit: Int = 60, offset: Int = 0,
                homeOnly: Bool = false, runtime: RuntimeBand? = nil) -> [Catalog.Item] {
        browse(CatalogFacets(contentType: contentType, genre: genre, decade: decade, runtime: runtime),
               year: year, sort: sort, limit: limit, offset: offset, homeOnly: homeOnly)
    }

    func browse(_ facets: CatalogFacets, year: Int? = nil, sort: Sort = .popular,
                limit: Int = 60, offset: Int = 0, homeOnly: Bool = false) -> [Catalog.Item] {
        let (sql, binds) = browseSQL(facets, year: year, sort: sort, limit: limit,
                                     offset: offset, homeOnly: homeOnly)
        return items(sql, binds)
    }

    /// The hero's candidate pool as (archiveID, playable) — the same top-N
    /// popular Home pool `browse(sort: .popular, homeOnly: true)` returns, with
    /// the hero's own gates (designed, non-generated art; a backdrop; the
    /// hero rights bar) applied in SQLite. Decoding 3,000 full items in Swift
    /// to keep seven cost 0.5-1 s on an Apple TV 4K 2nd gen at every launch.
    func heroCandidates(pool: Int = 3000) -> [(id: String, playable: Bool)] {
        let (browse, binds) = browseSQL(CatalogFacets(), sort: .popular, limit: pool, offset: 0,
                                        homeOnly: true)
        let inner = browse.replacingOccurrences(
            of: "SELECT j.json FROM items i",
            with: "SELECT i.archiveID, i.playable, i.hasRealArtwork, i.artworkSource, "
                + (hasRightsBucketColumn ? "i.rightsBucket" : "NULL AS rightsBucket")
                + ", i.year FROM items i")
            .replacingOccurrences(of: "JOIN item_json j USING(archiveID)", with: "")
        // The backdrop lives only in the JSON blob, so it is read LAST, for the
        // rows every column gate has already let through.
        let sql = """
            SELECT i.archiveID, COALESCE(i.playable, 0) FROM (\(inner)) i
            JOIN item_json j USING(archiveID)
            WHERE COALESCE(i.hasRealArtwork, COALESCE(i.artworkSource, '') <> 'archive') = 1
              AND COALESCE(i.artworkSource, '') <> 'generated'
              \(heroRights)
              AND COALESCE(json_extract(j.json, '$.backdropURL'), '') <> ''
            """
        return scalarRows(sql, binds).map { (id: $0.0, playable: $0.1 == 1) }
    }

    /// Raw item_json strings for a browse page — the SQLite read ONLY (fast,
    /// main-confined, the single connection stays thread-safe). Hand the result
    /// to `CatalogDB.decodeItems(_:)` off the main thread so paging a big grid
    /// doesn't hitch fast scrolling (the JSON decode is the expensive part).
    func browsePageJSON(_ facets: CatalogFacets, sort: Sort = .popular,
                        limit: Int = 300, offset: Int = 0) -> [String] {
        let (sql, binds) = browseSQL(facets, sort: sort, limit: limit, offset: offset, homeOnly: false)
        return rawColumn(sql, binds)
    }

    /// Run a query and return column-0 as raw strings (no decode).
    private func rawColumn(_ sql: String, _ binds: [String] = []) -> [String] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (i, b) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), b, -1, SQLITE_TRANSIENT)
        }
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let c = sqlite3_column_text(stmt, 0) { out.append(String(cString: c)) }
        }
        return out
    }

    /// Decode item_json strings into items — pure + Sendable-safe, so it can run
    /// off the main thread (Task.detached) to keep scrolling smooth.
    static func decodeItems(_ jsons: [String]) -> [Catalog.Item] {
        let dec = JSONDecoder()
        return jsons.compactMap { json in
            guard let data = json.data(using: .utf8) else { return nil }
            return try? dec.decode(Catalog.Item.self, from: data)
        }
    }

    /// True total matching a browse filter, ignoring the page limit — so the grid
    /// header can show the real catalog size ("36,944 titles") while only a page
    /// is loaded. Uses browse()'s own filter (`browseFilter`).
    func browseCount(contentType: String? = nil, decade: Int? = nil,
                     genre: String? = nil, year: Int? = nil,
                     runtime: RuntimeBand? = nil) -> Int {
        browseCount(CatalogFacets(contentType: contentType, genre: genre, decade: decade,
                                  runtime: runtime), year: year)
    }

    func browseCount(_ facets: CatalogFacets, year: Int? = nil) -> Int {
        let (where_, binds) = browseFilter(facets, year: year)
        return scalarRows("""
            SELECT '', COUNT(*) FROM items i
            WHERE \(where_.joined(separator: " AND ")) \(typeAnd)
        """, binds).first?.1 ?? 0
    }

    /// Title/cast/director search via FTS5.
    /// FTS relevance alone is not enough: `rank` scores the whole document, so
    /// a film whose SYNOPSIS repeats a word outranks the film actually titled
    /// it. Measured against the served DB on the 25 most popular films,
    /// searching each one's EXACT title: only 15 came back first, "Frankenstein"
    /// ranked 7th, "Abraham Lincoln" 4th, and "Suddenly" was not in the top ten
    /// at all. With an exact-title term ahead of rank and popularity behind it,
    /// all 25 come first and nothing falls out of the top ten.
    ///
    /// Popularity is the LAST term, not the first: it breaks ties between
    /// equally relevant matches without letting a famous film outrank an exact
    /// title match, which is the failure mode of ordering by popularity alone.
    func search(_ query: String, facets: CatalogFacets = .init(), limit: Int = 200) -> [Catalog.Item] {
        // A PASTED archive.org LINK opens what it points at (2026-09-26, the
        // Orphaned Films research; WEB-DESIGN §4.3b): the film we keep, or
        // the film a merged upload became (itemsByIDs follows item_aliases).
        // Anything else is simply not here — no results, never a guess.
        if let id = ArchiveLink.id(from: query) { return itemsByIDs([id]) }
        guard let built = searchSQL(query, facets, limit: limit) else { return [] }
        return items(built.sql, built.binds)
    }

    /// `search`'s rows as raw item_json, for a caller that decodes off the main
    /// thread (`CatalogDB.decodeItems`). A pasted archive.org link is not a
    /// text search: route it through `search`, which follows merged ids.
    func searchJSON(_ query: String, facets: CatalogFacets = .init(), limit: Int = 200) -> [String] {
        guard let built = searchSQL(query, facets, limit: limit) else { return [] }
        return rawColumn(built.sql, built.binds)
    }

    /// How many titles a search finds under these filters, past any page limit.
    func searchCount(_ query: String, _ facets: CatalogFacets = .init()) -> Int {
        if ArchiveLink.id(from: query) != nil { return search(query).count }
        let (where_, binds) = searchFilter(query, facets)
        return scalarRows("""
            SELECT '', COUNT(*) FROM items i
            WHERE \(where_.joined(separator: " AND ")) \(typeAnd)
        """, binds).first?.1 ?? 0
    }

    private func searchFilter(_ query: String, _ facets: CatalogFacets) -> (where_: [String], binds: [String]) {
        let (where_, binds) = browseFilter(facets, searching: true)
        let q = ftsQuery(query)
        guard !q.isEmpty else { return (["0"], []) }
        loadHits(q)
        return (["i.archiveID IN (SELECT archiveID FROM temp.search_hits)"] + where_, binds)
    }

    /// The titles the current search matches, kept for its count and its filter
    /// lists: asking the index again for each of them took 1.4 s on a Mac.
    private var hitsFor: String?
    private func loadHits(_ q: String) {
        guard hitsFor != q else { return }
        sqlite3_exec(handle, """
            PRAGMA temp_store = MEMORY;
            CREATE TEMP TABLE IF NOT EXISTS search_hits (archiveID TEXT PRIMARY KEY) WITHOUT ROWID;
            DELETE FROM temp.search_hits;
            """, nil, nil, nil)
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, """
            INSERT OR IGNORE INTO temp.search_hits SELECT archiveID FROM items_fts WHERE items_fts MATCH ?
            """, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, q, -1, SQLITE_TRANSIENT)
        if sqlite3_step(stmt) == SQLITE_DONE { hitsFor = q }
    }

    private func searchSQL(_ query: String, _ facets: CatalogFacets, limit: Int) -> (sql: String, binds: [String])? {
        let q = ftsQuery(query)
        guard !q.isEmpty else { return nil }
        let (where_, binds) = browseFilter(facets, searching: true)
        // The title (or director) the viewer typed leads, then designed art and
        // popularity; FTS rank only breaks ties. Rank alone favored short records
        // that merely contained the word: "metro" led with a 1896 park film, not
        // Metropolis, and "his girl" with a cartoon (tvOS-DESIGN §3.3b). A show
        // leads its own episodes, and a director's name their films.
        return ("""
            SELECT j.json FROM items_fts f
            JOIN item_json j ON j.archiveID = f.archiveID
            JOIN items i ON i.archiveID = f.archiveID
            WHERE items_fts MATCH ?1 AND ?2 IS NOT NULL
              AND \(where_.joined(separator: " AND ")) \(typeAnd)
            ORDER BY (i.seriesID IS NOT NULL AND i.contentType NOT IN ('tv-series', 'tv-episode')),
                     (LOWER(i.title) = LOWER(?2)) DESC,
                     COALESCE(LOWER(i.director) = LOWER(?2) OR LOWER(i.director) LIKE '% ' || LOWER(?2), 0) DESC,
                     (i.contentType = 'tv-series' AND COALESCE(i.year, 0) >= 1946 AND LENGTH(?2) >= 4 AND ' ' || LOWER(i.title) LIKE '% ' || LOWER(?2) || '%') DESC,
                     (LOWER(i.title) LIKE LOWER(?2) || '%' OR LOWER(i.title) LIKE 'the ' || LOWER(?2) || '%') DESC,
                     (instr(LOWER(i.title), LOWER(?2)) > 0 OR instr(LOWER(COALESCE(i.director, '')), LOWER(?2)) > 0) DESC,
                     (i.hasRealArtwork = 1 AND COALESCE(i.artworkSource, '') <> 'generated') DESC,
                     COALESCE(i.popularityScore, 0) DESC, rank
            LIMIT \(limit)
        """, [q, query] + binds)   // ?2 is named above so the filters' own ? start at 3
    }

    /// All TV series cards (small set — ~hundreds).
    func seriesCards() -> [Catalog.Item] {
        // Demoted last, DESIGNED ART FIRST, then episode depth — the ordering
        // the 2026-06-11 poster-gate work specified. The designed-first term
        // had gone missing, so poster-less series with deep episode counts led
        // Browse→TV over postered ones (caught by the audit harness: the first
        // 30 cards were not all postered against a catalog where they can be).
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.contentType = 'tv-series' \(adultAnd) \(typeAnd)
            ORDER BY \(demoteOrder) \
                (i.hasRealArtwork = 1 AND COALESCE(i.artworkSource,'') != 'generated') DESC, \
                i.episodesCount DESC
        """)
    }

    /// Standalone TV specials/episodes not (yet) folded into a series spine —
    /// the TV tab's "TV Specials" grid. Designed art first so the surface reads
    /// well; the long tail stays reachable by scroll. Kept OFF every film surface
    /// (see notStandaloneTV) so TV never appears in Movies.
    func tvSpecials(limit: Int = 2000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.contentType = 'tv-special' \(adultAnd) \(typeAnd)
            ORDER BY (i.hasRealArtwork = 1) DESC, i.popularityScore DESC
            LIMIT \(limit)
        """)
    }

    /// Count of standalone TV specials (TV tab card count / gating).
    func tvSpecialsCount() -> Int {
        scalarRows("""
            SELECT '', COUNT(*) FROM items i
            WHERE i.contentType = 'tv-special' \(adultAnd) \(typeAnd)
        """).first?.1 ?? 0
    }

    /// Full item by id (Detail screen).
    func item(_ archiveID: String) -> Catalog.Item? {
        if let hit = items("SELECT json FROM item_json WHERE archiveID = ?", [archiveID]).first {
            return hit
        }
        // Merged away — follow it to the card that replaced it rather than
        // reporting the film missing (Decision 040 drops the losing copy).
        return resolveAliases([archiveID]).first?.1
    }

    /// Items related to one item, for "More Like This". Ranks by SAME category (contentType,
    /// so cartoons→cartoons), then closeness in YEAR (±10y), then overall POPULARITY in SQL;
    /// then prefers the SAME black-and-white-vs-color as the subject in Swift (colorMode lives
    /// in the item_json blob, not the scalar `items` table, so it can't be an ORDER BY key).
    /// Over-fetches so the color preference has room to reorder without starving the row.
    /// Decision 139: More Like This as the PIPELINE ranked it — the films this
    /// one shares a series, director, cast, writer or rare keywords with, best
    /// first, one copy each. Same gates as every other surface. Empty on an
    /// older DB (no table) or for a film with no meaningful connection.
    func pipelineRelated(to item: Catalog.Item) -> [Catalog.Item] {
        guard hasRelatedTable,
              let row = pairRows("SELECT related, reasons FROM item_related WHERE archiveID = ?",
                                 [item.archiveID]).first
        else { return [] }
        let ids = row.0.split(separator: "\t").map(String.init)
        guard !ids.isEmpty else { return [] }
        let placeholders = ids.map { _ in "?" }.joined(separator: ",")
        let found = items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.archiveID IN (\(placeholders)) \(adultAnd) \(typeAnd)
        """, ids)
        let byID = Dictionary(found.map { ($0.archiveID, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { byID[$0] }
    }

    func related(to item: Catalog.Item, limit: Int = 20) -> [Catalog.Item] {
        let ranked = pipelineRelated(to: item)
        guard ranked.count < limit else { return Array(ranked.prefix(limit)) }
        var seen = Set(ranked.map(\.archiveID))
        let rest = typeEraRelated(to: item, limit: limit).filter { seen.insert($0.archiveID).inserted }
        return Array((ranked + rest).prefix(limit))
    }

    /// The pre-139 query, kept as the fallback for films the pipeline found
    /// no connection for (and for a DB that predates the table).
    private func typeEraRelated(to item: Catalog.Item, limit: Int) -> [Catalog.Item] {
        let yearKey = item.year.map {
            "(CASE WHEN i.year IS NOT NULL AND ABS(i.year - \($0)) <= 10 THEN 1 ELSE 0 END) DESC,"
        } ?? ""
        let pool = items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.contentType = ? AND i.archiveID != ? \(adultAnd) \(typeAnd) \(noRecAnd)
            ORDER BY \(yearKey) COALESCE(i.popularityScore,0) DESC, i.imdbVotes DESC
            LIMIT \(limit * 3)
        """, [item.contentType, item.archiveID])
        guard let subjectColor = item.isColor else { return Array(pool.prefix(limit)) }
        // Stable partition: same-color first, the rest after (preserves the year+popularity order).
        let same = pool.filter { $0.isColor == subjectColor }
        let other = pool.filter { $0.isColor != subjectColor }
        return Array((same + other).prefix(limit))
    }

    /// "Hidden Gems" — high craft, low traffic. Home surface → home-gated.
    ///
    /// The membership test is the `hiddenGem` column COMPUTED by
    /// `tools/build_sqlite.py::_mark_hidden_gems`, not a predicate written here.
    /// This shelf previously asked for `qualityScore >= 60 AND popularityScore
    /// <= 40`, written in June against a popularityScore that ran 0-89. When
    /// `_pop_score` was rescaled on 2026-06-29 so every scored item is >= 100,
    /// that predicate could no longer match anything, and the shelf was silently
    /// empty on every platform for five weeks — the query stayed valid, so
    /// nothing failed, it just returned zero rows. A threshold against a scale
    /// the PIPELINE owns does not belong in a client; the pipeline recomputes the
    /// cut per build (percentile) and hands us a boolean.
    ///
    /// Fallback for a DB predating the column (an app updated before its catalog
    /// refresh lands): the scale-free part of the same idea — well-rated, not
    /// famous. Deliberately omits the popularity condition rather than
    /// re-inventing a constant.
    func hiddenGems(limit: Int = 20) -> [Catalog.Item] {
        let gemAnd = hasHiddenGemColumn
            ? "i.hiddenGem = 1"
            : "i.imdbRating >= 7.0 AND i.imdbVotes BETWEEN 100 AND 5000 AND i.year IS NOT NULL"
        return items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE \(gemAnd) AND i.hasRealArtwork = 1
              \(adultAnd) \(homeAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(verifiedAnd)
            ORDER BY i.imdbRating DESC, i.imdbVotes DESC LIMIT \(limit)
        """)
    }

    /// "Top Rated" — the IMDb crowd's favorites. A votes floor keeps a
    /// 9.8-with-a-dozen-votes curio from outranking a beloved classic.
    /// Home surface → home-gated, designed art only.
    func topRated(limit: Int = 24, minVotes: Int = 1000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.imdbRating IS NOT NULL AND COALESCE(i.imdbVotes, 0) >= \(minVotes)
              AND i.hasRealArtwork = 1 \(adultAnd) \(homeAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(verifiedAnd)
            ORDER BY i.imdbRating DESC, i.imdbVotes DESC LIMIT \(limit)
        """)
    }

    // Community shelves (archive.org usage signals, tools/harvest_community_signals.py).
    // All vote-floored to RECOGNIZED films: raw community counts are dominated by
    // obscure foreign edge cases (un-IMDb'd softcore, "The Child Molester") that the
    // adult filter can't catch from metadata, but those have no IMDb votes — so the
    // same minVotes discipline as Top Rated keeps these curated shelves clean.

    /// "Most Discussed" — films the community wrote the most genuine reviews about.
    func mostDiscussed(limit: Int = 24, minVotes: Int = 1000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE COALESCE(i.numReviews, 0) > 0 AND COALESCE(i.imdbVotes, 0) >= \(minVotes)
              AND i.hasRealArtwork = 1 \(adultAnd) \(homeAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(verifiedAnd) \(heroRights)
            ORDER BY i.numReviews DESC LIMIT \(limit)
        """)
    }

    /// "Community Favorites" — most-favorited on archive.org.
    func communityFavorites(limit: Int = 24, minVotes: Int = 1000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE COALESCE(i.numFavorites, 0) > 0 AND COALESCE(i.imdbVotes, 0) >= \(minVotes)
              AND i.hasRealArtwork = 1 \(adultAnd) \(homeAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(verifiedAnd) \(heroRights)
            ORDER BY i.numFavorites DESC LIMIT \(limit)
        """)
    }

    /// "Watching Now" — most views in the last 30 days (current momentum).
    func watchingNow(limit: Int = 24, minVotes: Int = 1000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE COALESCE(i.views30d, 0) > 0 AND COALESCE(i.imdbVotes, 0) >= \(minVotes)
              AND i.hasRealArtwork = 1 \(adultAnd) \(homeAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(verifiedAnd) \(heroRights)
            ORDER BY i.views30d DESC LIMIT \(limit)
        """)
    }

    /// Most-prolific directors (≥ minFilms with designed art) → (name, count).
    /// Home surface → home-gated so we don't headline a director whose only
    /// shown films would be filtered off Home.
    /// The pipeline's popularity rank first (owner, 2026-09-25: director rows
    /// "by popularity"; build_sqlite.DIRECTOR_RANK_SQL), film count after it.
    private var directorOrder: String {
        hasDirectorRank
            ? "COALESCE((SELECT r.rank FROM director_rank r WHERE r.director = i.director), 1000000),"
            : ""
    }

    func topDirectors(minFilms: Int = 3, limit: Int = 4) -> [(name: String, count: Int)] {
        scalarRows("""
            SELECT i.director, COUNT(*) c FROM items i
            WHERE i.director IS NOT NULL AND i.director != '' AND i.hasRealArtwork = 1 \(adultAnd) \(homeAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(verifiedAnd)
            GROUP BY i.director HAVING c >= \(minFilms)
            ORDER BY \(directorOrder) c DESC, i.director LIMIT \(limit)
        """).map { (name: $0.0, count: $0.1) }
    }

    func byDirector(_ name: String, limit: Int = 20, homeOnly: Bool = false) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.director = ? AND i.hasRealArtwork = 1 \(adultAnd) \(homeOnly ? homeAnd : "") \(homeOnly ? verifiedAnd : "") \(notCommercial) \(notStandaloneTV) \(typeAnd)
            ORDER BY i.popularityScore DESC LIMIT \(limit)
        """, [name])
    }

    /// Items featuring a person (cast OR director), via the FTS `names` column
    /// (#4). Matches all name tokens so "John Wayne" doesn't pull every John.
    ///
    /// The name is matched whole: word by word, "Charles King" also found every
    /// film with a Charles and a King in it. 133 names belong to more than one
    /// person, so with `id` (TMDb's) a film where that name is credited only to
    /// somebody else is left out. A credit with no id is kept.
    func byPerson(_ name: String, id: Int? = nil, limit: Int = 300) -> [Catalog.Item] {
        let words = name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        let hits = items("""
            SELECT j.json FROM items_fts f
            JOIN item_json j ON j.archiveID = f.archiveID
            JOIN items i ON i.archiveID = f.archiveID
            WHERE items_fts MATCH ? \(adultAnd) \(typeAnd)
            ORDER BY i.popularityScore DESC
            LIMIT \(limit)
        """, ["names:\"\(words.joined(separator: " "))\""])
        guard let id else { return hits }
        return hits.filter { item in
            let credits = item.cast.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            return credits.isEmpty || credits.contains { $0.tmdbPersonID == nil || $0.tmdbPersonID == id }
        }
    }

    /// Items in a registered collection (CollectionsView / collection browse).
    func byCollection(_ collection: String, limit: Int = 2000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM item_collections c
            JOIN item_json j ON j.archiveID = c.archiveID
            JOIN items i ON i.archiveID = c.archiveID
            WHERE c.collection = ? \(adultAnd) \(typeAnd)
            ORDER BY i.popularityScore DESC LIMIT \(limit)
        """, [collection])
    }

    /// Items carrying a thematic keyword (Decision 046) — the keyword join
    /// table is value-indexed (idx_kw_keyword), mirroring item_genres. TV /
    /// commercials excluded so the grid matches the film-browse surfaces.
    func byKeyword(_ keyword: String, limit: Int = 2000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM item_keywords k
            JOIN item_json j ON j.archiveID = k.archiveID
            JOIN items i ON i.archiveID = k.archiveID
            WHERE k.keyword = ? \(adultAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd)
            ORDER BY i.popularityScore DESC LIMIT \(limit)
        """, [keyword])
    }

    /// Items from a studio / production company (Decision 046) — value-indexed
    /// (idx_studio_studio), mirroring byKeyword/item_genres.
    func byStudio(_ studio: String, limit: Int = 2000) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM item_studios s
            JOIN item_json j ON j.archiveID = s.archiveID
            JOIN items i ON i.archiveID = s.archiveID
            WHERE s.studio = ? \(adultAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd)
            ORDER BY i.popularityScore DESC LIMIT \(limit)
        """, [studio])
    }

    /// Count of items in a registered collection (CollectionsView card count).
    /// scalarRows returns (col0 text, col1 int) — put the count in col1.
    func collectionCount(_ collection: String) -> Int {
        scalarRows("""
            SELECT '', COUNT(*) FROM item_collections c JOIN items i USING(archiveID)
            WHERE c.collection = ? \(adultAnd) \(typeAnd)
        """, [collection]).first?.1 ?? 0
    }

    /// A collection card's cover: the first posters of its most popular titles,
    /// designed art first, read from the `items` columns without decoding a
    /// single item.
    func collectionPosters(_ collection: String, limit: Int = 3) -> [URL] {
        rawColumn("""
            SELECT i.posterURL FROM item_collections c JOIN items i USING(archiveID)
            WHERE c.collection = ? AND COALESCE(i.posterURL, '') <> '' \(adultAnd) \(typeAnd) \(noRecAnd)
            ORDER BY COALESCE(i.hasRealArtwork, COALESCE(i.artworkSource, '') <> 'archive') DESC,
              i.popularityScore DESC
            LIMIT \(limit)
        """, [collection]).compactMap(URL.init(string:))
    }

    /// A random playable (non-series) item, optionally of a content type.
    func randomPlayable(contentType: String? = nil) -> Catalog.Item? {
        var where_ = ["i.contentType NOT IN ('tv-series','tv-special','tv-episode')"]
        if hideAdult { where_.append("i.isAdult = 0") }
        // Random Film must never land on a commercial; Random Commercial passes
        // contentType: "commercial" explicitly to opt back in.
        if contentType != "commercial" { where_.append("i.contentType != 'commercial'") }
        var binds: [String] = []
        if let ct = contentType { where_.append("i.contentType = ?"); binds.append(ct) }
        return items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE \(where_.joined(separator: " AND ")) \(typeAnd) \(noRecAnd)
            ORDER BY RANDOM() LIMIT 1
        """, binds).first
    }

    /// A random FULL-LENGTH film (Surprise → Random Film). Restricted to feature + silent
    /// FEATURES with a runtime floor, so it never lands on a short / cartoon / newsreel / clip
    /// (the old `randomPlayable(nil)` admitted every non-TV type). Unknown-runtime features are
    /// kept (most carry a TMDb runtime; a null shouldn't exclude a real feature).
    func randomFeatureFilm() -> Catalog.Item? {
        var where_ = ["i.contentType IN ('feature-film','silent-film')",
                      "(i.runtimeSeconds IS NULL OR i.runtimeSeconds >= 2400)"]
        if hideAdult { where_.append("i.isAdult = 0") }
        return items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE \(where_.joined(separator: " AND ")) \(typeAnd) \(noRecAnd)
            ORDER BY RANDOM() LIMIT 1
        """).first
    }

    /// A shuffled batch of playable commercials, for inserting as breaks between
    /// programs on a channel (docs/design/channels-tv-guide.md). Bypasses the
    /// notCommercial exclusion by querying contentType = 'commercial' directly.
    func randomCommercials(limit: Int = 12) -> [Catalog.Item] {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.contentType = 'commercial' \(adultAnd)
            ORDER BY RANDOM() LIMIT \(limit)
        """)
    }

    /// A random TV series card (Surprise → Random TV Episode lands on the show).
    func randomSeries() -> Catalog.Item? {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.contentType = 'tv-series' \(adultAnd) \(typeAnd)
            ORDER BY RANDOM() LIMIT 1
        """).first
    }

    /// A random playable (non-series) item carrying any of the given genres
    /// (Surprise → Random Sci-Fi & Horror).
    func randomByGenre(_ genres: [String]) -> Catalog.Item? {
        guard !genres.isEmpty else { return nil }
        let placeholders = genres.map { _ in "?" }.joined(separator: ",")
        return items("""
            SELECT j.json FROM items i
            JOIN item_json j USING(archiveID)
            JOIN item_genres g ON g.archiveID = i.archiveID
            WHERE g.genre IN (\(placeholders)) AND i.contentType != 'tv-series'
              \(adultAnd) \(notCommercial) \(notStandaloneTV) \(typeAnd) \(noRecAnd)
            ORDER BY RANDOM() LIMIT 1
        """, genres).first
    }

    /// Resolve a TV series card by its raw slug (ContinueWatching episodes).
    func seriesCard(slug: String) -> Catalog.Item? {
        items("""
            SELECT j.json FROM items i JOIN item_json j USING(archiveID)
            WHERE i.seriesID = ? AND i.contentType = 'tv-series' LIMIT 1
        """, [slug]).first
    }

    // MARK: - Facets

    func decadeCounts() -> [Int: Int] {
        var out: [Int: Int] = [:]
        // Clamp to plausible film history (cinema began ~1888; nothing
        // post-2029). Guards against bad source years surfacing nonsense eras
        // like "1060s" or future decades in the Browse-by-Era row (#8). Counted
        // as the film grid it opens counts: no television, no hidden category.
        for (k, v) in scalarRows("""
            SELECT i.decade, COUNT(*) FROM items i
            WHERE i.decade BETWEEN 1890 AND 2029 \(adultAnd) \(notCommercial)
              \(notStandaloneTV) AND i.contentType != 'tv-series' \(typeAnd)
            GROUP BY i.decade
        """) {
            if let d = Int(k) { out[d] = v }
        }
        return out
    }

    func topGenres(limit: Int = 24) -> [String] {
        scalarRows("""
            SELECT g.genre, COUNT(*) c FROM item_genres g
            JOIN items i USING(archiveID)
            WHERE 1=1 \(adultAnd)
            GROUP BY g.genre ORDER BY c DESC, g.genre LIMIT \(limit)
        """).map(\.0)
    }

    /// Most-used thematic keywords for the filter menu (Decision 046), mirroring
    /// topGenres. Ordered by how many films carry each.
    func topKeywords(limit: Int = 40) -> [String] {
        scalarRows("""
            SELECT k.keyword, COUNT(*) c FROM item_keywords k
            JOIN items i USING(archiveID)
            WHERE 1=1 \(adultAnd)
            GROUP BY k.keyword ORDER BY c DESC, k.keyword LIMIT \(limit)
        """).map(\.0)
    }

    /// Most-represented studios for the filter menu (Decision 046).
    func topStudios(limit: Int = 40) -> [String] {
        scalarRows("""
            SELECT s.studio, COUNT(*) c FROM item_studios s
            JOIN items i USING(archiveID)
            WHERE 1=1 \(adultAnd)
            GROUP BY s.studio ORDER BY c DESC, s.studio LIMIT \(limit)
        """).map(\.0)
    }

    var itemCount: Int { metaInt("itemCount") ?? 0 }
    var generatedAt: String? { metaString("generatedAt") }

    /// Exact number of searchable rows in the CURRENTLY-LOADED DB — a live
    /// COUNT over the FTS index, not the build-time `itemCount` meta value, so
    /// the Search screen always reflects the real database (seed vs full, and
    /// every rebuild as the catalog grows).
    var searchableCount: Int {
        scalarRows("SELECT '', COUNT(*) FROM items_fts").first?.1 ?? 0
    }

    // MARK: - FTS query hygiene

    /// Turn free user text into a safe FTS5 prefix query: keep alphanumerics,
    /// quote each token, append `*` for prefix matching.
    private func ftsQuery(_ raw: String) -> String {
        let tokens = raw.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        guard !tokens.isEmpty else { return "" }
        return tokens.map { "\"\($0)\"*" }.joined(separator: " ")
    }
}
