package app.archivewatch.android.data

import androidx.sqlite.SQLiteConnection
import androidx.sqlite.SQLiteStatement
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/**
 * Read-only query layer over the published `catalog.sqlite` — the Kotlin
 * port of the tvOS/iOS `CatalogDB`, implementing the query verbs of
 * docs/CATALOG-CONTRACT.md §5 with the same SQL semantics. Never
 * materializes the whole catalog: every verb is LIMIT-bounded and decodes
 * only the rows a screen shows (Decision 017).
 */
class CatalogDatabase private constructor(
    private val connection: SQLiteConnection,
    private val json: Json,
) {
    /** Decision 012 — hide-adult default ON; set from Settings. */
    @Volatile var hideAdult: Boolean = true
    @Volatile var hiddenTypes: Set<String> = emptySet()

    // SQLiteConnection is not thread-safe — serialize all access.
    private val mutex = Mutex()

    companion object {
        /** Where a title stands in A to Z: at its first word, past a quotation mark or a bracket,
         *  and past The, A or An, as a library files it. 613 titles stood ahead of A for a quotation
         *  mark and 5,500 under T and A for an article. The same text in Swift and Kotlin
         *  (tools/test_title_order.py). Numbers and other alphabets follow, both ways:
         *  A to Z opens on A, not on 400 reel numbers. */
        internal const val TITLE_ORDER = """(CASE WHEN LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') LIKE 'the %' THEN LTRIM(SUBSTR(LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-'), 5), ' "''“”‘’(') WHEN LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') LIKE 'an %' THEN LTRIM(SUBSTR(LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-'), 4), ' "''“”‘’(') WHEN LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') LIKE 'a %' THEN LTRIM(SUBSTR(LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-'), 3), ' "''“”‘’(') ELSE LTRIM(i.title, ' "''“”‘’«»([¡¿.…,#!*-') END)"""

        /** The identifier in an archive.org / archivewatch.org details,
         *  download or embed link, or null (the web's ArchiveAddress). */
        fun archiveIdFromLink(text: String): String? =
            LINK.find(text.trim())?.groupValues?.get(1)?.let { java.net.URLDecoder.decode(it, "UTF-8") }

        private val LINK = Regex(
            "^(?:https?://)?(?:www\\.)?(?:archive\\.org|archivewatch\\.org)/(?:details|download|embed)/([^/?#\\s]+)",
            RegexOption.IGNORE_CASE,
        )

        /** The Apple ranking (CatalogDB.search, tvOS-DESIGN 3.3b): the title or
         *  director typed leads, then designed art and popularity; FTS rank only
         *  breaks ties. Rank alone put a 1896 park film above Metropolis for
         *  "metro". A show leads its own episodes, and a director's full or last
         *  name leads with their films ("ozzie", "buster keaton"). ?2 is the raw query. tools/test_search_rank_parity.py runs
         *  this string against a fixture. */
        const val SEARCH_ORDER =
            "(i.seriesID IS NOT NULL AND i.contentType NOT IN ('tv-series', 'tv-episode')), " +
            "(LOWER(i.title) = LOWER(?2)) DESC, " +
            "COALESCE(LOWER(i.director) = LOWER(?2) OR LOWER(i.director) LIKE '% ' || LOWER(?2), 0) DESC, " +
            "(i.contentType = 'tv-series' AND COALESCE(i.year, 0) >= 1946 AND LENGTH(?2) >= 4 AND ' ' || LOWER(i.title) LIKE '% ' || LOWER(?2) || '%') DESC, " +
            "(LOWER(i.title) LIKE LOWER(?2) || '%' OR LOWER(i.title) LIKE 'the ' || LOWER(?2) || '%') DESC, " +
            "(instr(LOWER(i.title), LOWER(?2)) > 0 OR instr(LOWER(COALESCE(i.director, '')), LOWER(?2)) > 0) DESC, " +
            "(i.hasRealArtwork = 1 AND COALESCE(i.artworkSource, '') <> 'generated') DESC, " +
            "COALESCE(i.popularityScore, 0) DESC, rank"
        private const val liteCols =
            "i.archiveID,i.title,i.year,i.decade,i.contentType,i.posterURL," +
            "i.hasRealArtwork,i.artworkSource,i.runtimeSeconds,i.popularityScore," +
            "i.isSilentFilm,i.seriesID,i.episodesCount,i.imdbRating," +
            "i.director,i.numFavorites,i.avgRating"
        /** A grid's ORDER BY over `items i` (Apple `CatalogDB.browseSQL`).
         *  `demote` is the editorial demotion prefix (empty or ending ", "). */
        fun orderSQL(sort: BrowseSort, hasTVmazeRating: Boolean, demote: String = "",
                     hasRatingRank: Boolean = false): String =
            when (sort) {
                // Designed (professional) artwork first, then popularity; series
                // cards have NULL popularityScore, so episodesCount breaks their ties.
                BrowseSort.POPULAR -> demote +
                    "(i.hasRealArtwork = 1 AND COALESCE(i.artworkSource,'') != 'generated') DESC, " +
                    "COALESCE(i.popularityScore, 0) DESC, " +
                    "COALESCE(i.episodesCount, 0) DESC, COALESCE(i.imdbVotes, 0) DESC, i.archiveID"
                // The pipeline's rank (Decision 171): the largest crowd's rating
                // against that crowd's own average, discounted for a small crowd,
                // so an 8.6 from 90,000 votes leads a 9.2 from 13. An older DB
                // orders by the raw rating. Every tie is broken: with none, ~400
                // unrated series came back in slug order and read as A–Z.
                BrowseSort.RATING -> {
                    val r = when {
                        hasRatingRank -> "i.ratingRank"
                        hasTVmazeRating -> "COALESCE(i.imdbRating, i.tvmazeRating)"
                        else -> "i.imdbRating"
                    }
                    demote + "$r IS NULL, $r DESC, COALESCE(i.imdbVotes, 0) DESC, " +
                        "COALESCE(i.episodesCount, 0) DESC, i.title COLLATE NOCASE ASC"
                }
                BrowseSort.ALPHABETICAL -> "$TITLE_ORDER NOT GLOB '[A-Za-z]*', $TITLE_ORDER COLLATE NOCASE ASC, i.title COLLATE NOCASE ASC, i.year ASC, i.archiveID"
                BrowseSort.REVERSE_ALPHABETICAL -> "$TITLE_ORDER NOT GLOB '[A-Za-z]*', $TITLE_ORDER COLLATE NOCASE DESC, i.title COLLATE NOCASE DESC, i.year ASC, i.archiveID"
                // Ties end at the id, or a page boundary can repeat one film and skip another.
                BrowseSort.NEWEST -> "i.year DESC, COALESCE(i.popularityScore, 0) DESC, i.archiveID"
                // `i.year IS NULL` first: SQLite sorts NULL FIRST on ASC, so plain
                // `i.year ASC` led "Oldest" with year-less items (Google TV, 2026-09-03).
                BrowseSort.OLDEST -> "i.year IS NULL, i.year ASC, COALESCE(i.popularityScore, 0) DESC, i.archiveID"
            }

        /** Open + probe. A missing `meta.itemCount` means "not our DB". */
        fun open(path: String, json: Json): CatalogDatabase? = try {
            val db = CatalogDatabase(BundledSQLiteDriver().open(path), json)
            if (db.probeItemCount() == null) {
                db.close()
                null
            } else db
        } catch (_: Throwable) {
            null
        }

        /** Editorial demotion (featured.json `deprioritizedSeries`): these ids
            sort LAST in TV lists — still searchable/playable, never the
            marquee (iOS/tvOS parity). Set when featured.json decodes; static
            so it survives the seed→full DB swap. */
        var demotedIDs: Set<String> = emptySet()

        /**
         * Called at most once per process when a read proves the open database
         * is corrupt. The repository sets this to discard the downloaded file
         * so the next launch re-downloads and the bundled seed serves in the
         * meantime. Left null in tests and in the seed-only case, where there
         * is nothing to discard.
         */
        var onCorruption: ((Throwable) -> Unit)? = null

        @Volatile private var corruptionReported = false

        /** SQLite says this in words, not in a code we can rely on across
            drivers: error 11 (SQLITE_CORRUPT) and 26 (SQLITE_NOTADB) both
            surface as a message. Match the message, and never the word
            "corrupt" alone — a film's title could contain it. */
        internal fun isCorruption(t: Throwable): Boolean {
            var e: Throwable? = t
            while (e != null) {
                val m = (e.message ?: "").lowercase()
                if ("database disk image is malformed" in m ||
                    "file is not a database" in m ||
                    "file is encrypted or is not a database" in m ||
                    "database corruption" in m
                ) return true
                e = e.cause
            }
            return false
        }

        private fun reportCorruption(t: Throwable) {
            if (corruptionReported) return
            corruptionReported = true
            runCatching { onCorruption?.invoke(t) }
        }

        /** Test seam: a process only reports once, and a test needs a fresh one. */
        internal fun resetCorruptionReportingForTest() { corruptionReported = false }

        /** Test seam for the once-per-process property. */
        internal fun reportCorruptionForTest(t: Throwable) = reportCorruption(t)
    }

    private val demoteOrder: String
        get() = if (demotedIDs.isEmpty()) "" else
            "(i.archiveID IN (${demotedIDs.joinToString(",") { "'${it.replace("'", "''")}'" }})) ASC, "

    /** Set under [mutex] by [closeWhenIdle]; a query that reaches a closed
     *  database answers empty instead of preparing on a dead connection. */
    @Volatile private var closed = false

    /** Close after any query already holding (or waiting for) the lock has
     *  finished. The catalog swap used to call [close] straight after
     *  swapping in a new file, and a Home count still running on the OLD
     *  database then prepared on a closed connection: Play cluster 1512a7d9,
     *  a message-less SQLException out of browseCount. */
    suspend fun closeWhenIdle() = mutex.withLock {
        closed = true
        try { connection.close() } catch (_: Throwable) {}
    }

    fun close() {
        closed = true
        try { connection.close() } catch (_: Throwable) {}
    }

    private fun probeItemCount(): Int? = try {
        queryRaw("SELECT value FROM meta WHERE key = 'itemCount'") { it.getText(0) }
            .firstOrNull()?.toIntOrNull()
    } catch (_: Throwable) {
        null
    }

    // --- the four standard filter clauses (contract §5) ---

    private val adultAnd: String get() = if (hideAdult) " AND i.isAdult = 0" else ""
    private val typeAnd: String get() = CatalogFacets.hiddenSQL(hiddenTypes)
    /**
     * HOME ASKS THE AUDIT, NOT THE UPLOADER — the same correction Apple took
     * on 2026-09-20, arriving here by parity rather than by waiting for the
     * owner to see it twice.
     *
     * This was `rightsStatus IN ('public_domain','creative_commons') OR year
     * <= 1977`, and `rightsStatus` is what the ARCHIVE ITEM says about
     * itself. Measured at the top of Home's own popularity ordering: Yojimbo,
     * The Pink Panther, The Grapes of Wrath, High and Low — every one
     * `public_domain`, every one still owned by a studio. Owner: *"I keep
     * seeing nazi movies, controversial films, and things with questionable
     * public domain status."*
     *
     * Two rules, both from `docs/WATCH-TOGETHER` and the Apple change:
     *  - only buckets the audit marks KEEP; `renewal_zone` and
     *    `renewal_zone_bw` are marked REPORT, i.e. 1964-77 and unresolved.
     *  - `presumed_pd` is a US RENEWAL-LAPSE assumption, and the URAA (1996)
     *    restored US copyright in foreign works that lost it to US
     *    formalities — so it may not carry a film the catalogue says is
     *    foreign. That is what removed the Criterion shelf (Tokyo Story, The
     *    Seventh Seal, Harakiri, The Wages of Fear).
     *
     * FALLS BACK when the column is missing. A shipped build may still be
     * reading a cached schema-1 catalog — the trap `playable` set and the
     * reason `hasRightsBucketColumn` exists. Without the verdict the old
     * predicate is the best available, and a Home that shows too much beats a
     * Home that shows nothing.
     */
    private val homeAnd: String get() = (if (!hasRightsBucketColumn)
        " AND (i.rightsStatus IN ('public_domain','creative_commons')" +
            " OR (i.year >= 1888 AND i.year <= 1977))"
    else
        " AND i.rightsBucket IN ('safe_pd_age','safe_gov','safe_archive_license'," +
            "'safe_cc','presumed_pd','unknown_year')" +
        " AND NOT (i.rightsBucket = 'presumed_pd'" +
            " AND i.language IS NOT NULL AND i.language <> ''" +
            " AND lower(i.language) NOT IN ('en','eng','english'))") + noRecAnd

    /** Decision 149: never CHOSEN for the viewer (propaganda). Every surface that
     *  picks films carries this; Search, Detail and Browse do not. Empty on an
     *  older DB, which has no column to test. */
    private val noRecAnd: String get() =
        if (hasNoRecommendColumn) " AND COALESCE(i.noRecommend, 0) = 0" else ""
    /** THE MARQUEE'S OWN GATE, which Android did not have.
     *
     *  The hero pool asked `browse(homeOnly = true)`, so it inherited HOME's
     *  rule — which admits `presumed_pd` and `safe_archive_license`, both
     *  excluded from the hero on every Apple surface. And it could not have
     *  been fixed in Kotlin: `browse` selects `liteCols`, which carries no
     *  `rightsBucket` at all, so a client-side bucket filter on a browse row
     *  would have emptied the hero rather than narrowed it. It belongs in SQL.
     *
     *  The year clause is the owner's 2026-09-21 sighting — "Dollar Store
     *  Killers" (2025), bucketed `safe_gov` off `collections: ["prelinger"]`
     *  with `rightsEvidence: "source_unverified"` in a field no client reads.
     *  On a DB with no rights column the year rule stands alone, which is
     *  equivalent: `safe_pd_age` measures 1065-1928 and holds nothing modern.
     */
    private val heroAnd: String get() = if (!hasRightsBucketColumn)
        " AND (i.year IS NULL OR i.year < 1978)"
    else
        " AND i.rightsBucket IN ('safe_pd_age','safe_gov','safe_cc')" +
        " AND NOT (i.year >= 1978 AND i.rightsBucket <> 'safe_pd_age')"
    private val notCommercial = " AND i.contentType != 'commercial'"

    /** Restricts the most PROMINENT surfaces to titles whose bytes were verified
        playable (tools/check_liveness.py), so the app never showcases something
        that turns out not to play. Browse/Search stay ungated — the full catalog
        remains reachable while probe coverage climbs (iOS/tvOS parity).

        Empty when the column is absent: `playable` postdates shipped builds, and
        a new APK reading a still-cached older catalog.sqlite would otherwise
        throw on every one of these queries. */
    private val verifiedAnd: String get() = if (hasPlayableColumn) " AND i.playable = 1" else ""

    private val hasPlayableColumn: Boolean = try {
        queryRaw("PRAGMA table_info(items)") { it.getText(1) }.contains("playable")
    } catch (_: Throwable) {
        false
    }

    private val hasNoRecommendColumn: Boolean = try {
        queryRaw("PRAGMA table_info(items)") { it.getText(1) }.contains("noRecommend")
    } catch (_: Throwable) {
        false
    }

    private val hasHiddenGemColumn: Boolean = try {
        queryRaw("PRAGMA table_info(items)") { it.getText(1) }.contains("hiddenGem")
    } catch (_: Throwable) {
        false
    }
    // Standalone TV (tv-special) never appears on film surfaces — Home shelves,
    // discovery rows, Random Film (owner directive 2026-06-18: "TV shows should
    // never appear in Movies"). Surfaced only via the TV scope's TV Specials grid.
    // tv-special AND tv-episode (first-class episode items, Decision 045) stay off
    // every film surface; episodes remain in `search` (which applies no TV exclusion).
    private val notStandaloneTV = " AND i.contentType NOT IN ('tv-special','tv-episode')"

    /** Decision 139's `item_related` table — absent from a cached older DB. */
    private val hasRelatedTable: Boolean = try {
        queryRaw("PRAGMA table_info(item_related)") { it.getText(1) }.contains("related")
    } catch (_: Throwable) {
        false
    }

    private val hasDirectorRank: Boolean = try {
        queryRaw("PRAGMA table_info(director_rank)") { it.getText(1) }.contains("rank")
    } catch (_: Throwable) {
        false
    }

    /** `tvmazeRating` and `ratingRank` are the newest columns; a cached older DB lacks them. */
    private val hasTVmazeRatingColumn: Boolean = try {
        queryRaw("PRAGMA table_info(items)") { it.getText(1) }.contains("tvmazeRating")
    } catch (_: Throwable) {
        false
    }
    private val hasRatingRankColumn: Boolean = try {
        queryRaw("PRAGMA table_info(items)") { it.getText(1) }.contains("ratingRank")
    } catch (_: Throwable) {
        false
    }

    /** `rightsBucket` arrived with schema 2 and a shipped build may still be
     *  reading a cached schema-1 catalog — the same trap `playable` set. */
    private val hasRightsBucketColumn: Boolean = try {
        queryRaw("PRAGMA table_info(items)") { it.getText(1) }.contains("rightsBucket")
    } catch (_: Throwable) {
        false
    }

    /** The lite columns, plus the rights verdict when this DB carries it. */
    private val liteColsWithRights: String get() =
        if (hasRightsBucketColumn) "$liteCols,i.rightsBucket" else liteCols

    private val itemSelect get() =
        "SELECT $liteColsWithRights FROM items i"

    // --- verbs ---

    /**
     * `allowStandaloneTV` comes from a shelf whose featured.json category IS
     * television (Decision 086). Without it `notStandaloneTV` excluded
     * `tv-special` from EVERY shelf — including the four Classic TV shelves,
     * whose entire membership is tv-special, so they returned nothing and were
     * dropped for being too short. tvOS/iOS/macOS shipped the fix first; this
     * is the same conditional on the same shared DB.
     *
     * `tv-episode` stays excluded either way: a loose episode belongs to its
     * series and should be reached through it (Decision 045).
     */
    suspend fun shelf(
        shelfID: String,
        limit: Int = 80,
        allowStandaloneTV: Boolean = false,
    ): List<CatalogItem> {
        val tvClause =
            if (allowStandaloneTV) " AND i.contentType != 'tv-episode'" else notStandaloneTV
        return itemsLite(
            """SELECT $liteColsWithRights FROM item_shelves s
               JOIN items i ON i.archiveID = s.archiveID
               WHERE s.shelfID = ?$adultAnd$homeAnd$notCommercial$tvClause$typeAnd$verifiedAnd
               ORDER BY i.hasRealArtwork DESC, s.position LIMIT ?""",
            listOf(shelfID, limit),
        )
    }

    /** Curated lists bypass filters; result reordered to the requested order. */
    suspend fun itemsByIDs(ids: List<String>): List<CatalogItem> {
        val found = itemsByIDsKeyed(ids)
        return ids.mapNotNull { found[it] }
    }

    /** Each requested id -> the item it now names, following merged-away ids
     *  to their survivor (Decision 085). Keyed by the REQUESTED id, so a
     *  record saved under an old id (watch progress) still finds its card. */
    suspend fun itemsByIDsKeyed(ids: List<String>, lite: Boolean = false): Map<String, CatalogItem> {
        if (ids.isEmpty()) return emptyMap()
        val found = itemsByIDsDirect(ids, lite).associateBy { it.archiveID }.toMutableMap()
        val missing = ids.filter { !found.containsKey(it) }
        if (missing.isNotEmpty()) {
            for ((old, item) in resolveAliases(missing, lite)) found[old] = item
        }
        return found
    }

    suspend fun item(archiveID: String): CatalogItem? =
        itemsByIDs(listOf(archiveID)).firstOrNull()

    /**
     * Follow merged-away ids to the card that replaced them (Decision 085).
     *
     * Favorites, playlists and watch progress are keyed by archiveID, and the
     * build drops thousands of duplicate copies every publish — 5,363 rows in
     * the current DB. Android downloaded that table but never queried it, so a
     * saved id that lost dedup simply disappeared from the library while the
     * film sat one row away under the survivor's id.
     *
     * Each call is its own dbCall and they run SEQUENTIALLY: the mutex in
     * dbCall is not reentrant, so nesting these would deadlock.
     */
    private suspend fun resolveAliases(ids: List<String>, lite: Boolean = false): List<Pair<String, CatalogItem>> {
        if (ids.isEmpty()) return emptyList()
        val marks = ids.joinToString(",") { "?" }
        // A cached DB published before the table existed simply has no aliases;
        // that is not an error, it is an older catalog.
        val pairs = dbCall {
            runCatching {
                queryRaw(
                    "SELECT oldID, newID FROM item_aliases WHERE oldID IN ($marks)",
                    ids,
                ) { it.getText(0) to it.getText(1) }
            }.getOrDefault(emptyList())
        }
        if (pairs.isEmpty()) return emptyList()
        val byNew = itemsByIDsDirect(pairs.map { it.second }, lite).associateBy { it.archiveID }
        return pairs.mapNotNull { (old, new) -> byNew[new]?.let { old to it } }
    }

    /** The uploads merged INTO a title (Decision 040), for its versions picker. */
    suspend fun mergedIDs(into: String): List<String> = dbCall {
        runCatching {
            queryRaw("SELECT oldID FROM item_aliases WHERE newID = ?", listOf(into)) { it.getText(0) }
        }.getOrDefault(emptyList())
    }

    /** The un-aliased lookup, so alias resolution cannot recurse. */
    /** `lite` reads the list-row columns only (a grid tile), not the blob. */
    private suspend fun itemsByIDsDirect(ids: List<String>, lite: Boolean = false): List<CatalogItem> {
        if (ids.isEmpty()) return emptyList()
        val marks = ids.joinToString(",") { "?" }
        return if (lite) itemsLite("$itemSelect WHERE i.archiveID IN ($marks)", ids)
        else items("SELECT json FROM item_json WHERE archiveID IN ($marks)", ids)
    }

    suspend fun browse(
        contentType: String? = null,
        decade: Int? = null,
        genre: String? = null,
        keyword: String? = null,
        studio: String? = null,
        year: Int? = null,
        sort: BrowseSort = BrowseSort.POPULAR,
        limit: Int = 60,
        offset: Int = 0,
        homeOnly: Boolean = false,
        heroOnly: Boolean = false,
        full: Boolean = false,
        runtime: RuntimeBand? = null,
        /** Decision 149: this browse CHOOSES for the viewer (a lineup, a Home
         *  row), so it skips films flagged noRecommend. Browse grids leave it off. */
        recommendOnly: Boolean = false,
    ): List<CatalogItem> {
        val (where0, binds) = browseWhere(
            CatalogFacets(contentType, genre, decade, runtime, keyword, studio), year, homeOnly, heroOnly)
        val where = where0 + (if (recommendOnly) noRecAnd else "")
        val order = orderSQL(sort, hasTVmazeRatingColumn, demoteOrder, hasRatingRankColumn)
        // `full` decodes the per-item blob: only for callers that need fields a
        // list row does not carry (downloadURL, colorMode, synopsis) — Party
        // Play and Cartoon Mode build PLAYABLE lineups and filter on colour, so
        // a lite row would silently give them an empty lineup. Everything on
        // the launch path stays lite; this is a screen the viewer chose to open.
        return if (full) items(
            "SELECT j.json FROM items i JOIN item_json j ON j.archiveID = i.archiveID" +
                " WHERE $where ORDER BY $order LIMIT ? OFFSET ?",
            binds + listOf(limit, offset),
        ) else itemsLite(
            "SELECT $liteCols FROM items i" +
                " WHERE $where ORDER BY $order LIMIT ? OFFSET ?",
            binds + listOf(limit, offset),
        )
    }

    suspend fun browseCount(
        contentType: String? = null,
        decade: Int? = null,
        genre: String? = null,
        keyword: String? = null,
        studio: String? = null,
        year: Int? = null,
        homeOnly: Boolean = false,
        runtime: RuntimeBand? = null,
        recommendOnly: Boolean = false,
    ): Int {
        val (where, binds) = browseWhere(
            CatalogFacets(contentType, genre, decade, runtime, keyword, studio), year, homeOnly)
        return countWhere(where + (if (recommendOnly) noRecAnd else ""), binds)
    }

    private suspend fun countWhere(where: String, binds: List<Any?>): Int = dbCall {
        queryRaw("SELECT COUNT(*) FROM items i WHERE $where", binds) { it.getLong(0).toInt() }
            .firstOrNull() ?: 0
    }

    /** A page of the filter grid. Unlike a category tile, it lists every
     *  series, with a poster or without. */
    suspend fun browse(facets: CatalogFacets, sort: BrowseSort, limit: Int, offset: Int = 0): List<CatalogItem> {
        val (where, binds) = facets.where()
        return itemsLite(
            "SELECT $liteCols FROM items i WHERE $where$adultAnd$typeAnd ORDER BY " +
                orderSQL(sort, hasTVmazeRatingColumn, demoteOrder, hasRatingRankColumn) + " LIMIT ? OFFSET ?",
            binds + listOf(limit, offset),
        )
    }

    suspend fun browseCount(facets: CatalogFacets): Int {
        val (where, binds) = facets.where()
        return countWhere(where + adultAnd + typeAnd, binds)
    }

    /**
     * The choices for one facet that still give results under every OTHER facet
     * already set, each with the number of titles it would show (Apple
     * `CatalogDB.facetOptions`). The facet's own value is left out, so its list
     * always offers the way to a different one.
     */
    suspend fun facetOptions(facet: CatalogFacet, given: CatalogFacets,
                             /** A search in progress: the lists then count its results. */
                             matching: String? = null): List<FacetOption> {
        val rest = given.with(facet, null)
        val (where, binds) = if (matching != null) searchWhere(matching, rest) else rest.where()
        val gate = adultAnd + typeAnd
        suspend fun count(f: CatalogFacets) = if (matching != null) searchCount(matching, f) else browseCount(f)
        return when (facet) {
            // Types overlap (a silent documentary is both): each is counted as
            // the grid it opens, never as a GROUP BY.
            CatalogFacet.TYPE -> CatalogFacets.TYPES
                .map { FacetOption(it, count(rest.with(facet, it))) }
            CatalogFacet.LENGTH -> RuntimeBand.entries
                .map { FacetOption(it.name, count(rest.copy(runtime = it))) }
            CatalogFacet.DECADE -> dbCall {
                queryRaw("SELECT i.decade, COUNT(*) FROM items i WHERE $where$gate " +
                    "AND i.decade BETWEEN 1890 AND 2029 GROUP BY i.decade ORDER BY i.decade", binds) {
                    FacetOption(it.getLong(0).toString(), it.getLong(1).toInt())
                }
            }
            else -> dbCall {
                queryRaw(CatalogFacets.groupedSQL(facet, where, gate), binds) {
                    FacetOption(it.getText(0), it.getLong(1).toInt())
                }
            }
        }.filter { it.count > 0 }
    }

    private fun browseWhere(
        facets: CatalogFacets, year: Int?, homeOnly: Boolean, heroOnly: Boolean = false,
    ): Pair<String, List<Any?>> {
        val (where, facetBinds) = facets.where()
        val sb = StringBuilder(where)
        val binds = facetBinds.toMutableList()
        // The Classic TV tile is curated: a poster-less card there reads as broken.
        if (facets.contentType == "tv-series") sb.append(" AND i.hasRealArtwork = 1")
        if (year != null) { sb.append(" AND i.year = ?"); binds.add(year) }
        sb.append(adultAnd).append(typeAnd)
        if (homeOnly) sb.append(homeAnd)
        if (heroOnly) sb.append(heroAnd)
        return sb.toString() to binds
    }

    suspend fun search(query: String, facets: CatalogFacets = CatalogFacets(), limit: Int = 200): List<CatalogItem> {
        // A PASTED archive.org LINK opens what it points at (2026-09-26; the
        // web's ArchiveAddress): the film we keep, or the film a merged upload
        // became (itemsByIDs follows item_aliases). Otherwise: not here.
        archiveIdFromLink(query)?.let { return itemsByIDs(listOf(it)) }
        val match = ftsQuery(query) ?: return emptyList()
        // ?1 to ?3 are named first, so the filters' own ? start at 4.
        val (where, binds) = facets.where(searching = true)
        return itemsLite(
            """SELECT $liteCols FROM items_fts f
               JOIN items i ON i.archiveID = f.archiveID
               WHERE items_fts MATCH ?1 AND ?2 IS NOT NULL AND ?3 > 0 AND $where$adultAnd$typeAnd
               ORDER BY $SEARCH_ORDER LIMIT ?3""",
            listOf(match, query.trim(), limit) + binds,
        )
    }

    /** The TRUE number of matches for a query, independent of the render cap.
     *  `search()` returns at most `limit` rows; showing that as the count
     *  under-sold a common stem ("200 results" for a stem with thousands),
     *  where Browse honestly shows its full total (the Roku lesson,
     *  2026-09-04). */
    suspend fun searchCount(query: String, facets: CatalogFacets = CatalogFacets()): Int {
        if (archiveIdFromLink(query) != null) return search(query).size
        val (where, binds) = searchWhere(query, facets)
        return countWhere(where + adultAnd + typeAnd, binds)
    }

    private suspend fun searchWhere(query: String, facets: CatalogFacets): Pair<String, List<Any?>> {
        val match = ftsQuery(query) ?: return "0" to emptyList()
        loadHits(match)
        val (where, binds) = facets.where(searching = true)
        return "i.archiveID IN (SELECT archiveID FROM temp.search_hits) AND $where" to binds
    }

    /** The titles the current search matches, kept for its count and its filter
     *  lists: asking the index again for each of them is slow on a TV box. */
    private var hitsFor: String? = null
    private suspend fun loadHits(match: String) {
        if (hitsFor == match) return
        dbCall {
            queryRaw("CREATE TEMP TABLE IF NOT EXISTS search_hits (archiveID TEXT PRIMARY KEY) WITHOUT ROWID") { }
            queryRaw("DELETE FROM temp.search_hits") { }
            queryRaw("INSERT OR IGNORE INTO temp.search_hits SELECT archiveID FROM items_fts WHERE items_fts MATCH ?",
                listOf(match)) { }
        }
        hitsFor = match
    }

    /**
     * A person's titles (Apple `CatalogDB.byPerson`): the name matched whole,
     * and a film where that name is credited only to somebody else left out.
     * 133 names belong to more than one person; a credit with no id is kept.
     * Full rows: the cast is not in a list row, so the id had matched nothing.
     */
    suspend fun byPerson(name: String, id: Int?, limit: Int = 300): List<CatalogItem> {
        val words = name.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return emptyList()
        val hits = items(
            """SELECT j.json FROM items_fts f
               JOIN item_json j ON j.archiveID = f.archiveID
               JOIN items i ON i.archiveID = f.archiveID
               WHERE items_fts MATCH ?$adultAnd$typeAnd
               ORDER BY i.popularityScore DESC LIMIT ?""",
            listOf("names:\"${words.joinToString(" ")}\"", limit),
        )
        if (id == null) return hits
        return hits.filter { item ->
            val credits = item.cast.filter { it.name.equals(name, ignoreCase = true) }
            credits.isEmpty() || credits.any { it.tmdbPersonID == null || it.tmdbPersonID == id }
        }
    }

    /** Query hygiene per contract §5: quote each token + `*` suffix. */
    private fun ftsQuery(raw: String): String? {
        val tokens = raw.lowercase()
            // Letters of any alphabet: "Méliès" was searched as "li".
            .split(Regex("[^\\p{L}\\p{N}]+"))
            .filter { it.length >= 2 }
        if (tokens.isEmpty()) return null
        return tokens.joinToString(" ") { "\"$it\"*" }
    }

    suspend fun byCollection(collection: String, limit: Int = 240, offset: Int = 0): List<CatalogItem> = itemsLite(
        """SELECT $liteCols FROM item_collections c
           JOIN items i ON i.archiveID = c.archiveID
           WHERE c.collection = ?$adultAnd$typeAnd
           ORDER BY i.popularityScore DESC, i.archiveID LIMIT ? OFFSET ?""",
        listOf(collection, limit, offset),
    )

    /** How many titles a collection holds, under the same filter as `byCollection`. */
    suspend fun collectionCount(collection: String): Int = dbCall {
        queryRaw(
            """SELECT COUNT(*) FROM item_collections c
               JOIN items i ON i.archiveID = c.archiveID
               WHERE c.collection = ?$adultAnd$typeAnd""",
            listOf(collection),
        ) { it.getLong(0).toInt() }.firstOrNull() ?: 0
    }

    /** The films that stand for a collection on its card: designed art first, then the
        most watched (the Apple apps' `collectionPosters`). */
    suspend fun collectionPosters(collection: String, limit: Int = 3): List<String> = dbCall {
        queryRaw(
            """SELECT i.posterURL FROM item_collections c
               JOIN items i ON i.archiveID = c.archiveID
               WHERE c.collection = ? AND COALESCE(i.posterURL, '') <> ''$adultAnd$typeAnd$noRecAnd
               ORDER BY COALESCE(i.hasRealArtwork, COALESCE(i.artworkSource, '') <> 'archive') DESC,
                 i.popularityScore DESC
               LIMIT $limit""",
            listOf(collection),
        ) { it.getText(0) }
    }

    /** Metadata-expansion facet filters (Decision 046) — parallel to the genre
        filter, querying the value-indexed `item_keywords` / `item_studios` join
        tables exactly like `byCollection` queries `item_collections`. */
    suspend fun byKeyword(keyword: String, limit: Int = 240): List<CatalogItem> = itemsLite(
        """SELECT $liteCols FROM item_keywords k
           JOIN items i ON i.archiveID = k.archiveID
           WHERE k.keyword = ?$adultAnd$notCommercial$typeAnd
           ORDER BY COALESCE(i.popularityScore, 0) DESC LIMIT ?""",
        listOf(keyword, limit),
    )

    suspend fun byStudio(studio: String, limit: Int = 240): List<CatalogItem> = itemsLite(
        """SELECT $liteCols FROM item_studios s
           JOIN items i ON i.archiveID = s.archiveID
           WHERE s.studio = ?$adultAnd$notCommercial$typeAnd
           ORDER BY COALESCE(i.popularityScore, 0) DESC LIMIT ?""",
        listOf(studio, limit),
    )

    /** Top keyword / studio facets for the filter UI — the value→count listing
        the Browse facet menus offer, gated by a film-count floor so the menu shows
        meaningful buckets (mirrors `topDirectors` / `decadeCounts`). */
    suspend fun topKeywords(minFilms: Int = 12, limit: Int = 80): List<String> = dbCall {
        queryRaw(
            """SELECT k.keyword, COUNT(*) AS c FROM item_keywords k
               JOIN items i ON i.archiveID = k.archiveID
               WHERE 1 = 1$adultAnd$notCommercial$typeAnd
               GROUP BY k.keyword HAVING c >= ? ORDER BY c DESC, k.keyword LIMIT ?""",
            listOf(minFilms, limit),
        ) { it.getText(0) }
    }

    suspend fun topStudios(minFilms: Int = 6, limit: Int = 80): List<String> = dbCall {
        queryRaw(
            """SELECT s.studio, COUNT(*) AS c FROM item_studios s
               JOIN items i ON i.archiveID = s.archiveID
               WHERE 1 = 1$adultAnd$notCommercial$typeAnd
               GROUP BY s.studio HAVING c >= ? ORDER BY c DESC, s.studio LIMIT ?""",
            listOf(minFilms, limit),
        ) { it.getText(0) }
    }

    /** Every series card, so an A–Z or Z–A grid holds the whole alphabet
     *  (a 500 cap ended A–Z partway: 489 TVmaze spines + 141 one-item series, Decision 166). */
    suspend fun seriesCards(sort: BrowseSort? = null, limit: Int = 2000): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE i.contentType = 'tv-series'$adultAnd$typeAnd" +
            " ORDER BY " + (sort?.let { orderSQL(it, hasTVmazeRatingColumn, demoteOrder, hasRatingRankColumn) }
                ?: ("$demoteOrder(i.hasRealArtwork = 1 AND COALESCE(i.artworkSource,'') != 'generated') DESC," +
                    " i.episodesCount DESC")) + " LIMIT ?",
        listOf(limit),
    )

    /** Standalone TV specials/episodes not folded into a series spine — the TV
        scope's "TV Specials" grid. Kept OFF every film surface (notStandaloneTV). */
    suspend fun tvSpecials(limit: Int = 500): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE i.contentType = 'tv-special'$adultAnd$typeAnd" +
            " ORDER BY (i.hasRealArtwork = 1) DESC, i.popularityScore DESC LIMIT ?",
        listOf(limit),
    )

    suspend fun tvSpecialsCount(): Int = dbCall {
        queryRaw(
            "SELECT COUNT(*) FROM items i WHERE i.contentType = 'tv-special'$adultAnd$typeAnd",
        ) { it.getLong(0).toInt() }.firstOrNull() ?: 0
    }

    /** "More Like This": same category, then year proximity (±10y), then popularity; finally
     *  prefer the SAME B&W-vs-color as the subject (colorMode is JSON-only, so ranked in Kotlin). */
    /** Decision 139: More Like This as the PIPELINE ranked it — shared series,
        director, cast, writer or rare keywords, best first, one copy each.
        Empty on an older DB or for a film with no meaningful connection. */
    suspend fun pipelineRelated(to: CatalogItem): List<CatalogItem> {
        if (!hasRelatedTable) return emptyList()
        val ids = dbCall {
            queryRaw("SELECT related FROM item_related WHERE archiveID = ?", listOf(to.archiveID)) {
                it.getText(0)
            }
        }.firstOrNull()?.split('\t')?.filter { it.isNotEmpty() } ?: return emptyList()
        if (ids.isEmpty()) return emptyList()
        val marks = ids.joinToString(",") { "?" }
        val found = itemsLite("$itemSelect WHERE i.archiveID IN ($marks)$adultAnd$typeAnd", ids)
            .associateBy { it.archiveID }
        return ids.mapNotNull { found[it] }
    }

    suspend fun related(to: CatalogItem, limit: Int = 20): List<CatalogItem> {
        // An episode's neighbours are its own series first, then ONE card per
        // other show: the type-and-era fallback filled Lucy's row with 13
        // Demon Street twice and 26 Men three times.
        if (to.contentType == "tv-episode") {
            val sid = to.seriesID
            val own = if (sid == null) emptyList() else itemsLite(
                "$itemSelect WHERE i.seriesID = ? AND i.archiveID != ? AND i.contentType IN ('tv-episode','tv-special')" +
                    "$adultAnd$typeAnd ORDER BY i.archiveID LIMIT ?",
                listOf(sid, to.archiveID, limit),
            )
            val others = typeEraRelated(to, limit * 3)
                .filter { it.seriesID == null || it.seriesID != sid }
                .distinctBy { it.seriesID ?: it.archiveID }
            return (own + others).distinctBy { it.archiveID }.take(limit)
        }
        val ranked = pipelineRelated(to)
        if (ranked.size >= limit) return ranked.take(limit)
        val seen = ranked.mapTo(HashSet()) { it.archiveID }
        return (ranked + typeEraRelated(to, limit).filter { seen.add(it.archiveID) }).take(limit)
    }

    /** The pre-139 query: the fallback when the pipeline found no connection. */
    private suspend fun typeEraRelated(to: CatalogItem, limit: Int): List<CatalogItem> {
        val yearKey = to.year?.let {
            "(CASE WHEN i.year IS NOT NULL AND ABS(i.year - $it) <= 10 THEN 1 ELSE 0 END) DESC, "
        } ?: ""
        val pool = itemsLite(
            "$itemSelect WHERE i.contentType = ? AND i.archiveID != ?$adultAnd$typeAnd$noRecAnd" +
                " ORDER BY ${yearKey}COALESCE(i.popularityScore,0) DESC, i.imdbVotes DESC LIMIT ?",
            listOf(to.contentType, to.archiveID, limit * 3),
        )
        val subjColor = to.colorMode ?: return pool.take(limit)
        return (pool.filter { it.colorMode == subjColor } + pool.filter { it.colorMode != subjColor }).take(limit)
    }

    /** "Top Rated" — IMDb favorites; the votes floor keeps tiny-sample
        curios from outranking the classics (iOS/tvOS parity). */
    suspend fun topRated(limit: Int = 24, minVotes: Int = 1000): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE i.imdbRating IS NOT NULL AND COALESCE(i.imdbVotes, 0) >= ?" +
            " AND i.hasRealArtwork = 1$adultAnd$homeAnd$notCommercial$notStandaloneTV$typeAnd$verifiedAnd" +
            " ORDER BY i.imdbRating DESC, i.imdbVotes DESC LIMIT ?",
        listOf(minVotes, limit),
    )

    /** Community shelves (archive.org usage signals). Vote-floored to recognized
        films — raw counts are dominated by un-IMDb'd foreign edge cases the metadata
        adult filter can't catch, but those have no votes (iOS/tvOS parity). */
    suspend fun watchingNow(limit: Int = 24, minVotes: Int = 1000): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE COALESCE(i.views30d, 0) > 0 AND COALESCE(i.imdbVotes, 0) >= ?" +
            " AND i.hasRealArtwork = 1$adultAnd$homeAnd$notCommercial$notStandaloneTV$typeAnd$verifiedAnd$heroAnd" +
            " ORDER BY i.views30d DESC LIMIT ?",
        listOf(minVotes, limit),
    )

    suspend fun communityFavorites(limit: Int = 24, minVotes: Int = 1000): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE COALESCE(i.numFavorites, 0) > 0 AND COALESCE(i.imdbVotes, 0) >= ?" +
            " AND i.hasRealArtwork = 1$adultAnd$homeAnd$notCommercial$notStandaloneTV$typeAnd$verifiedAnd$heroAnd" +
            " ORDER BY i.numFavorites DESC LIMIT ?",
        listOf(minVotes, limit),
    )

    suspend fun mostDiscussed(limit: Int = 24, minVotes: Int = 1000): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE COALESCE(i.numReviews, 0) > 0 AND COALESCE(i.imdbVotes, 0) >= ?" +
            " AND i.hasRealArtwork = 1$adultAnd$homeAnd$notCommercial$notStandaloneTV$typeAnd$verifiedAnd$heroAnd" +
            " ORDER BY i.numReviews DESC LIMIT ?",
        listOf(minVotes, limit),
    )

    /** "Hidden Gems" — high craft, low traffic.
     *
     *  Membership is the `hiddenGem` column COMPUTED by
     *  tools/build_sqlite.py::_mark_hidden_gems, not a predicate written here.
     *  This shelf used to ask for `qualityScore >= 60 AND popularityScore <= 40`,
     *  written in June against a popularityScore that ran 0-89; when _pop_score
     *  was rescaled on 2026-06-29 so every scored item is >= 100, that could no
     *  longer match anything and the shelf was silently empty on every platform
     *  for five weeks. A threshold against a scale the PIPELINE owns does not
     *  belong in a client.
     *
     *  Fallback for a DB predating the column: the scale-free part of the same
     *  idea — well-rated, not famous. */
    suspend fun hiddenGems(limit: Int = 20): List<CatalogItem> {
        val gemAnd = if (hasHiddenGemColumn) "i.hiddenGem = 1"
            else "i.imdbRating >= 7.0 AND i.imdbVotes BETWEEN 100 AND 5000 AND i.year IS NOT NULL"
        return itemsLite(
            "$itemSelect WHERE $gemAnd AND i.hasRealArtwork = 1" +
                "$adultAnd$homeAnd$notCommercial$notStandaloneTV$typeAnd$verifiedAnd" +
                " ORDER BY i.imdbRating DESC, i.imdbVotes DESC LIMIT ?",
            listOf(limit),
        )
    }

    /** The pipeline's popularity rank first (owner, 2026-09-25; build_sqlite
     *  DIRECTOR_RANK_SQL), film count after it. Empty on an older DB. */
    private val directorOrder: String get() = if (hasDirectorRank)
        "COALESCE((SELECT r.rank FROM director_rank r WHERE r.director = i.director), 1000000)," else ""

    suspend fun topDirectors(minFilms: Int = 3, limit: Int = 4): List<String> = dbCall {
        queryRaw(
            """SELECT i.director, COUNT(*) AS c FROM items i
               WHERE i.director IS NOT NULL AND i.director != '' AND i.hasRealArtwork = 1
               $adultAnd$homeAnd$notCommercial$notStandaloneTV$typeAnd
               GROUP BY i.director HAVING c >= ? ORDER BY $directorOrder c DESC, i.director LIMIT ?""",
            listOf(minFilms, limit),
        ) { it.getText(0) }
    }

    suspend fun byDirector(name: String, limit: Int = 20, homeOnly: Boolean = false): List<CatalogItem> = itemsLite(
        "$itemSelect WHERE i.director = ? AND i.hasRealArtwork = 1" +
            "$adultAnd$notCommercial$notStandaloneTV$typeAnd${if (homeOnly) homeAnd else ""}" +
            " ORDER BY i.popularityScore DESC LIMIT ?",
        listOf(name, limit),
    )

    /** Sanity clamp 1890–2029 per contract §5. */
    suspend fun decadeCounts(): List<Pair<Int, Int>> = dbCall {
        queryRaw(
            "SELECT i.decade, COUNT(*) FROM items i WHERE i.decade BETWEEN 1890 AND 2029" +
                // Counted as the film grid it opens counts: no television, no hidden category.
                "$adultAnd$notCommercial$notStandaloneTV AND i.contentType != 'tv-series'$typeAnd" +
                " GROUP BY i.decade ORDER BY i.decade",
        ) { it.getLong(0).toInt() to it.getLong(1).toInt() }
    }

    suspend fun randomPlayable(contentType: String? = null): CatalogItem? {
        val binds = mutableListOf<Any?>()
        var where = "i.contentType NOT IN ('tv-series','tv-special','tv-episode')"
        if (contentType != null) { where += " AND i.contentType = ?"; binds.add(contentType) }
        where += adultAnd + typeAnd + noRecAnd
        if (contentType != "commercial") where += notCommercial
        // FULL rows, not lite: this filters on downloadURL, which the list row
        // does not carry — so every pick was null and the Surprise grid came up
        // EMPTY on every Android device (measured on the Google TV 2026-09-03).
        return items(randomJsonSQL(where), binds).firstOrNull { it.downloadURL != null }
    }

    /** A random FULL-LENGTH film (Random Film). Feature/silent FEATURES with a runtime floor, so it
     *  never lands on a short / cartoon / newsreel (the old randomPlayable(null) admitted those). */
    suspend fun randomFeatureFilm(): CatalogItem? = randomFeatureFilms(1).firstOrNull()

    private suspend fun randomFeatureFilms(count: Int): List<CatalogItem> {
        var where = "i.contentType IN ('feature-film','silent-film') AND " +
            "(i.runtimeSeconds IS NULL OR i.runtimeSeconds >= 2400)"
        where += adultAnd + typeAnd + noRecAnd
        // FULL rows — see randomPlayable: the downloadURL filter needs the blob.
        return items(randomJsonSQL(where, count), emptyList())
            .filter { it.downloadURL != null }.shuffled().take(count)
    }

    /** Surprise's twelve doors, phone and TV: a feature, one of each other
     *  kind, then feature films as filler (never random anything — shorts and
     *  newsreels are not what a filler slot promises). */
    suspend fun surpriseDoors(): List<CatalogItem> {
        val features = randomFeatureFilms(7)
        val kinds = listOf("silent-film", "animation", "short-film", "newsreel", "ephemeral")
            .mapNotNull { randomPlayable(contentType = it) }
        return (features.take(1) + kinds + features.drop(1)).distinctBy { it.archiveID }
    }

    /** Random rows' JSON, ids drawn from `items` FIRST: joined before the
     *  sort, every matching row's blob was read, and twenty were decoded to
     *  keep one — ~350 ms a pick on the Google TV, twelve picks a Surprise
     *  roll. A verified-playable row always has a downloadURL, so `count` is
     *  enough; an older DB without the column draws nineteen spare. */
    private fun randomJsonSQL(where: String, count: Int = 1) =
        "SELECT j.json FROM item_json j WHERE j.archiveID IN " +
            "(SELECT i.archiveID FROM items i WHERE $where$verifiedAnd ORDER BY RANDOM() " +
            "LIMIT ${if (hasPlayableColumn) count else count + 19})"

    /** Playable commercials for channel breaks, which have their own switch:
     *  hiding the category had silently ended the breaks. */
    suspend fun breakCommercials(limit: Int = 60): List<CatalogItem> = items(
        "SELECT j.json FROM items i JOIN item_json j ON j.archiveID = i.archiveID " +
            "WHERE i.contentType = 'commercial'$adultAnd ORDER BY RANDOM() LIMIT ?", listOf(limit),
    ).filter { it.downloadURL != null }

    suspend fun randomSeries(): CatalogItem? = itemsLite(
        "$itemSelect WHERE i.contentType = 'tv-series'$adultAnd$typeAnd ORDER BY RANDOM() LIMIT 1",
        emptyList(),
    ).firstOrNull()

    suspend fun metaString(key: String): String? = dbCall {
        queryRaw("SELECT value FROM meta WHERE key = ?", listOf(key)) { it.getText(0) }.firstOrNull()
    }

    suspend fun metaInt(key: String): Int? = metaString(key)?.toIntOrNull()

    // --- plumbing ---

    /** List rows plus the four fields a pool filter needs, read by SQLite's
     *  json_extract rather than decoding each ~4 KB blob in Kotlin (800 full
     *  decodes held Cartoon Mode on the Google TV for 9.9 s). */
    suspend fun withPoolFields(rows: List<CatalogItem>): List<CatalogItem> {
        if (rows.isEmpty()) return rows
        val extra = HashMap<String, List<String?>>()
        for (chunk in rows.chunked(400)) {
            val marks = chunk.joinToString(",") { "?" }
            dbCall {
                queryRaw(
                    "SELECT archiveID, json_extract(json,'$.subjects'), json_extract(json,'$.genres'), " +
                        "json_extract(json,'$.downloadURL'), json_extract(json,'$.colorMode') " +
                        "FROM item_json WHERE archiveID IN ($marks)",
                    chunk.map { it.archiveID },
                ) { st -> List<String?>(5) { n -> if (st.isNull(n)) null else st.getText(n) } }
            }.forEach { r -> extra[r[0]!!] = r }
        }
        fun list(text: String?): List<String> =
            text?.let { runCatching { json.decodeFromString<List<String>>(it) }.getOrNull() } ?: emptyList()
        return rows.map { row ->
            val e = extra[row.archiveID] ?: return@map row
            row.copy(subjects = list(e[1]), genres = list(e[2]), downloadURL = e[3], colorMode = e[4])
        }
    }

    private suspend fun items(sql: String, binds: List<Any?>): List<CatalogItem> = dbCall {
        queryRaw(sql, binds) { it.getText(0) }
            .mapNotNull { row ->
                runCatching { json.decodeFromString<CatalogItem>(row) }.getOrNull()
            }
    }

    private val UNUSED_liteCols = "i.archiveID,i.title,i.year,i.decade,i.contentType,i.posterURL,i.hasRealArtwork,i.artworkSource,i.runtimeSeconds,i.popularityScore,i.isSilentFilm,i.seriesID,i.episodesCount,i.imdbRating,i.imdbVotes,i.director,i.numFavorites,i.avgRating"

    /**
     * A list row built from the `items` COLUMNS — no JSON decode.
     *
     * Every shelf and grid query used to `JOIN item_json` and decode the full
     * per-item blob, and Home alone builds 21 shelves of 32 plus a 120-item
     * row: over a thousand blobs, each ~4 KB with 76 fields, parsed on a
     * television's CPU before anything could be drawn. Measured on the Google
     * TV: the Home producer took 17.6s, 14s of it before the payload was even
     * assembled — far more than the 14s download it was blamed on.
     *
     * Nothing a list shows needs the blob: title, year, artwork, runtime and
     * rating are all columns, and every derived predicate the shelves rely on
     * (dedupKey, hasProfessionalArtwork, isSilent) is computed from those.
     * Detail still decodes the full item — that is one row, when asked for.
     */
    private fun liteFromRow(st: SQLiteStatement, withRights: Boolean): CatalogItem = CatalogItem(
        archiveID = st.getText(0),
        title = if (st.isNull(1)) "" else st.getText(1),
        year = if (st.isNull(2)) null else st.getInt(2),
        decade = if (st.isNull(3)) null else st.getInt(3),
        contentType = if (st.isNull(4)) "" else st.getText(4),
        posterURL = if (st.isNull(5)) null else st.getText(5),
        hasRealArtwork = if (st.isNull(6)) null else st.getInt(6) != 0,
        artworkSource = if (st.isNull(7)) null else st.getText(7),
        runtimeSeconds = if (st.isNull(8)) null else st.getInt(8),
        popularityScore = if (st.isNull(9)) null else st.getInt(9),
        isSilentFilm = if (st.isNull(10)) null else st.getInt(10) != 0,
        seriesID = if (st.isNull(11)) null else st.getText(11),
        episodesCount = if (st.isNull(12)) null else st.getInt(12),
        imdbRating = if (st.isNull(13)) null else st.getDouble(13),
        director = if (st.isNull(14)) null else st.getText(14),
        numFavorites = if (st.isNull(15)) null else st.getInt(15),
        avgRating = if (st.isNull(16)) null else st.getDouble(16),
        // Column 17 exists only when the QUERY asked for it — `withRights`,
        // not the live flag. Reading `hasRightsBucketColumn` here crashed the
        // app: the SQL is built once and the rows are read later, and the
        // bundled schema-1 seed is SWAPPED for the downloaded schema-2 catalog
        // in between, so a 17-column query had its rows read expecting 18 and
        // threw `SQLException: column index out of range` on the main thread
        // (§9.ggg). A schema-1 catalog leaves this null, and null refuses
        // (WATCH-TOGETHER §3.4).
        rightsBucket = if (!withRights || st.isNull(17)) null else st.getText(17),
    )

    private suspend fun itemsLite(sql: String, binds: List<Any?>): List<CatalogItem> = dbCall {
        // The row reader asks the STATEMENT how many columns it returned — the
        // one answer that cannot drift from the SQL (§9.ggg). This used
        // `sql.contains("rightsBucket")`, which went true the moment a WHERE
        // clause filtered on rightsBucket (the community rows' hero bar,
        // 2026-09-25) while the SELECT stayed 17 columns, and every launch
        // crashed with "column index out of range" reading column 17.
        queryRaw(sql, binds) { liteFromRow(it, it.getColumnCount() > 17) }
    }

    private suspend fun <T> dbCall(block: () -> T): T =
        withContext(Dispatchers.IO) { mutex.withLock { block() } }

    /**
     * Every read goes through here, which is why the corruption guard lives
     * here and nowhere else.
     *
     * `open()` probes `meta.itemCount`, and that reads pages near the START of
     * the file — so a download corrupt anywhere in the item pages OPENS
     * cleanly and then throws on the first real query. That is the app's
     * second-largest crash cluster on Play: `SQLException: Error code: 11,
     * message: database disk image is malformed`, 7 users, thrown straight out
     * of a coroutine with nothing above it to catch it.
     *
     * A stronger probe cannot fix this — corruption can be on any page, and
     * reading every page on launch is the thing the streamed inflate exists to
     * avoid. So recover instead: report it once so the downloaded file is
     * discarded and the bundled seed takes over, and return an empty result.
     * Every caller already handles empty, because "no films matched" is a
     * state this app has always had to render.
     */
    private fun <T> queryRaw(
        sql: String,
        binds: List<Any?> = emptyList(),
        map: (SQLiteStatement) -> T,
    ): List<T> = if (closed) emptyList() else try {
        queryRawOrThrow(sql, binds, map)
    } catch (t: Throwable) {
        if (!isCorruption(t)) throw t
        reportCorruption(t)
        emptyList()
    }

    private fun <T> queryRawOrThrow(
        sql: String,
        binds: List<Any?> = emptyList(),
        map: (SQLiteStatement) -> T,
    ): List<T> {
        val out = mutableListOf<T>()
        val stmt = connection.prepare(sql)
        try {
            binds.forEachIndexed { i, value ->
                val idx = i + 1
                when (value) {
                    null -> stmt.bindNull(idx)
                    is String -> stmt.bindText(idx, value)
                    is Int -> stmt.bindLong(idx, value.toLong())
                    is Long -> stmt.bindLong(idx, value)
                    is Double -> stmt.bindDouble(idx, value)
                    is Boolean -> stmt.bindLong(idx, if (value) 1 else 0)
                    else -> stmt.bindText(idx, value.toString())
                }
            }
            while (stmt.step()) out.add(map(stmt))
        } finally {
            stmt.close()
        }
        return out
    }
}

/** A grid's order. [key] is the persisted choice (SortMemory) and matches the
 *  Apple `CatalogDB.Sort` raw values, so it never changes once shipped. The
 *  SQL lives in [CatalogDatabase.orderSQL], which knows the DB's columns. */
enum class BrowseSort(val label: String, val key: String) {
    POPULAR("Popular", "popular"),
    RATING("Top Rated", "rating"),
    ALPHABETICAL("A–Z", "alphabetical"),
    // A 400-row grid is a long swipe from the bottom (a viewer, 2026-10-25).
    REVERSE_ALPHABETICAL("Z–A", "reverseAlphabetical"),
    NEWEST("Newest", "newest"),
    OLDEST("Oldest", "oldest");

    companion object {
        fun fromKey(key: String?): BrowseSort? = entries.firstOrNull { it.key == key }
    }
}
