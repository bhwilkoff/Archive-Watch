package app.archivewatch.android.ui.screens

import androidx.compose.ui.platform.LocalContext
import android.view.accessibility.AccessibilityManager
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.produceState
import androidx.compose.runtime.State
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.archivewatch.android.BuildConfig
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.BrowseSort
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.PublicDomainDay
import app.archivewatch.android.data.SavedHome
import app.archivewatch.android.ui.BackdropImage
import app.archivewatch.android.ui.KindEyebrow
import app.archivewatch.android.ui.LoadingBox
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.accentColor
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.ShelfRow
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlin.random.Random

internal data class HomePayload(
    val hero: List<CatalogItem> = emptyList(),
    val tonightID: String? = null,
    val continueWatching: List<CatalogItem> = emptyList(),
    /** Progress per Continue Watching item, for the bar and the time left. */
    val continueProgress: Map<String, app.archivewatch.android.data.WatchProgress> = emptyMap(),
    val shelves: List<Pair<String, List<CatalogItem>>> = emptyList(),
    val topRated: List<CatalogItem> = emptyList(),
    val watchingNow: List<CatalogItem> = emptyList(),
    val communityFavorites: List<CatalogItem> = emptyList(),
    val mostDiscussed: List<CatalogItem> = emptyList(),
    val hiddenGems: List<CatalogItem> = emptyList(),
    val directorShelves: List<Pair<String, List<CatalogItem>>> = emptyList(),
    val publicDomainYear: Int = 0,
    val publicDomainDay: List<CatalogItem> = emptyList(),
    val categories: List<app.archivewatch.android.data.FeaturedCategory> = emptyList(),
    val decades: List<Pair<Int, Int>> = emptyList(),
    val loaded: Boolean = false,
)

// The canonical Home shelf order, matching Apple TV (Featured.homeShelfPriority on Apple) — owner
// 2026-06-29: replicated across all platforms.
private val HOME_SHELF_PRIORITY = listOf(
    "popular-features", "new-arrivals", "wikidata-pd", "hour-or-less", "film-noir", "scifi-horror",
    "silent-hall-of-fame", "melies", "video-cellar", "comedy",
    "animation-all", "vintage-cartoons", "nasa", "classic-tv-1960s",
    "classic-tv-1950s", "classic-tv-1970s", "ephemera", "newsreels",
    "educational", "picfixer", "silent-era", "popular-classic-tv",
    "all-time-features",
)

/**
 * The Home data assembly, shared by the phone Home and the TV Home
 * (docs/TV-DESIGN.md §1.1 — one product, two idioms).
 *
 * It lives here, once, because the cross-shelf dedup (`seen`) is subtle and
 * load-bearing: no title may repeat across ANY Home shelf on any platform, and
 * a second copy of this logic would drift. TV renders the same payload with TV
 * components; it does not re-derive it.
 */
/** Continue Watching's cards and each one's progress, for Home and Library.
 *  Keyed by the card that SHOWS: a record saved under a merged-away id found
 *  its card and lost its progress (Alice in Wonderland and Caligari showed a
 *  year on the Google TV). Newest record wins. */
internal suspend fun continueWithProgress(
    container: AppContainer,
): Pair<List<CatalogItem>, Map<String, app.archivewatch.android.data.WatchProgress>> {
    val db = container.catalog.awaitDb()
    val cw = container.userState.continueWatching()
    val keyed = db.itemsByIDsKeyed(cw.map { it.archiveID })
    val items = cw.mapNotNull { keyed[it.archiveID] }.distinctBy { it.archiveID }
    val progress = cw.mapNotNull { p -> keyed[p.archiveID]?.let { it.archiveID to p } }
        .distinctBy { it.first }.toMap()
    return items to progress
}

/** The Home on screen, kept for the life of the process: Home leaves composition while a
 *  title is pushed over it, and coming Back rebuilt everything (a spinner, a new hero,
 *  the scroll at the top). */
private object HomeCache {
    var payload: HomePayload? = null
    var chosenFor: String? = null
    var day: String? = null
    /** The next launch's Home has been written. */
    var nextSaved = false
    /** Read from disk, chosen from the catalog of this stamp and not yet checked against today's. */
    var unchecked: Long? = null
}

/** Everything but Continue Watching, which is always read live. */
private fun HomePayload.saved(chosenFor: String, stamp: Long, tonight: Map<String, CatalogItem>) = SavedHome(
    chosenFor, publicDomainYear, stamp, hero.filter { it.archiveID != tonightID }, tonight,
    buildList {
        shelves.forEach { add(SavedHome.Row("shelf", it.first, it.second)) }
        directorShelves.forEach { add(SavedHome.Row("director", it.first, it.second)) }
        listOf("topRated" to topRated, "watchingNow" to watchingNow, "communityFavorites" to communityFavorites,
               "mostDiscussed" to mostDiscussed, "hiddenGems" to hiddenGems, "publicDomainDay" to publicDomainDay)
            .forEach { add(SavedHome.Row(it.first, "", it.second)) }
    },
    categories, decades.map { SavedHome.Decade(it.first, it.second) },
)

private fun SavedHome.payload(day: String): HomePayload {
    fun one(id: String) = rows.firstOrNull { it.id == id }?.items.orEmpty()
    fun many(id: String) = rows.filter { it.id == id }.map { it.title to it.items }
    val lead = tonight[day]
    return HomePayload(
        hero = (listOfNotNull(lead) + hero.filter { it.archiveID != lead?.archiveID }).take(6),
        tonightID = lead?.archiveID, shelves = many("shelf"), directorShelves = many("director"),
        topRated = one("topRated"), watchingNow = one("watchingNow"), communityFavorites = one("communityFavorites"),
        mostDiscussed = one("mostDiscussed"), hiddenGems = one("hiddenGems"),
        publicDomainYear = publicDomainYear, publicDomainDay = one("publicDomainDay"),
        categories = categories, decades = decades.map { it.decade to it.count }, loaded = true,
    )
}

/** The same page without some of its titles: one now in Continue Watching, one finished
 *  while "Hide watched" is on, one the catalog no longer has. Nothing else moves. */
private fun HomePayload.without(gone: (CatalogItem) -> Boolean): HomePayload {
    fun List<CatalogItem>.kept() = filterNot(gone)
    fun List<Pair<String, List<CatalogItem>>>.rows() = map { it.first to it.second.kept() }.filter { it.second.isNotEmpty() }
    return copy(hero = hero.kept(), shelves = shelves.rows(), directorShelves = directorShelves.rows(),
        topRated = topRated.kept(), watchingNow = watchingNow.kept(), communityFavorites = communityFavorites.kept(),
        mostDiscussed = mostDiscussed.kept(), hiddenGems = hiddenGems.kept(), publicDomainDay = publicDomainDay.kept())
}

private val HomePayload.allItems: List<CatalogItem>
    get() = hero + shelves.flatMap { it.second } + directorShelves.flatMap { it.second } + topRated + watchingNow +
        communityFavorites + mostDiscussed + hiddenGems + publicDomainDay

@Composable
internal fun rememberHomePayload(container: AppContainer): State<HomePayload> {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    val userChanges by container.userState.changes.collectAsState()
    val hideWatched by container.settings.hideWatchedOnHome.collectAsState(initial = false)
    val context = androidx.compose.ui.platform.LocalContext.current.applicationContext

    return produceState(HomeCache.payload ?: HomePayload(), dbVersion, userChanges, hideWatched) {
        val day = SavedHome.day()
        val year = app.archivewatch.android.studio.StudioRights.lastPublicDomainYear()   // Decision 137
        // `hideWatched` is read from its store here: the collected value starts as a guess.
        val hide = container.settings.hideWatchedOnHome.first()
        val chosenFor = listOf(hide, container.settings.hideAdultContent.first(),
            container.settings.hiddenCategories.first().sorted(), container.catalog.isWhole).joinToString("|")

        fun show(p: HomePayload) {
            HomeCache.payload = p; HomeCache.chosenFor = chosenFor; HomeCache.day = day
            value = p
        }
        fun standing() = HomeCache.payload?.takeIf {
            HomeCache.chosenFor == chosenFor && HomeCache.day == day && it.publicDomainYear == year
        }

        if (HomeCache.payload == null) {
            SavedHome.read(context, container.json)?.takeIf { it.chosenFor == chosenFor && it.publicDomainYear == year }?.let {
                HomeCache.unchecked = it.catalogStamp
                val cards = SavedHome.readCards(context, container.json)
                val started = container.userState.continueWatching().mapNotNull { p -> cards[p.archiveID]?.let { c -> c to p } }
                    .distinctBy { (c, _) -> c.archiveID }
                val going = started.map { (c, _) -> c.dedupKey }.toSet()
                show(it.payload(day).without { c -> c.dedupKey in going }.copy(
                    continueWatching = started.map { (c, _) -> c },
                    continueProgress = started.associate { (c, p) -> c.archiveID to p }))
            }
        }

        val db = container.catalog.awaitDb()
        val watched = if (hide) container.userState.completedIDs() else emptySet()
        val (continueWatching, continueProgress) = continueWithProgress(container)
        SavedHome.writeCards(context, container.json, container.userState.continueWatching()
            .mapNotNull { p -> continueProgress.entries.firstOrNull { it.value.archiveID == p.archiveID }?.key
                ?.let { shown -> continueWatching.firstOrNull { it.archiveID == shown } }?.let { p.archiveID to it } }.toMap())
        val page = standing()
        if (page != null) {
            // A title taken down since it was written must not be offered.
            val there = if (HomeCache.unchecked != null && HomeCache.unchecked != container.catalog.stamp)
                db.itemsByIDsKeyed(page.allItems.map { it.archiveID }.distinct(), lite = true).keys else null
            HomeCache.unchecked = null
            val going = continueWatching.map { it.dedupKey }.toSet()
            show(page.without { it.dedupKey in going || it.archiveID in watched || (there != null && it.archiveID !in there) }
                .copy(continueWatching = continueWatching, continueProgress = continueProgress))
            if (HomeCache.nextSaved) return@produceState
        }
        val next = buildHome(container, db, watched)
        if (page == null) show(next)
        // A week and a half of Tonights, for whenever the next launch is.
        val ahead = (0..10).map { SavedHome.day(System.currentTimeMillis() + it * 86_400_000L) }
            .mapNotNull { d -> container.editorial.tonightID(d)?.let { d to it } }
        val films = db.itemsByIDs(ahead.map { it.second }.distinct())
            .filter { it.backdropURL != null && it.isHeroRightsSafe }.associateBy { it.archiveID }
        SavedHome.write(context, container.json, next.saved(chosenFor, container.catalog.stamp,
            ahead.mapNotNull { (d, id) -> films[id]?.let { d to it } }.toMap()))
        HomeCache.nextSaved = true
    }
}

/** Home, worked out from the catalog. Slow on a television (see SavedHome). */
private suspend fun buildHome(container: AppContainer, db: app.archivewatch.android.data.CatalogDatabase, watched: Set<String>): HomePayload {
    val featured = container.editorial.featured()
    // Featured shelves resolve by id through item_shelves (Decision 017);
    // curated shelves by explicit ids. Shelves under 6 tiles are stubs.
    // ONE shared seen-set across EVERY Home shelf so no title repeats anywhere
    // (keyed on dedupKey, not archiveID — also collapses re-uploads of the same
    // film). Claimed in render order: Continue Watching first (it renders above
    // the shelves), then the featured shelves, then the dynamic/community shelves,
    // then directors and Public Domain Day. A shelf that overlaps an earlier one
    // shrinks below its floor and HIDES instead of repeating (apps' parity).
    val seen = mutableSetOf<String>()

    // Claim up to `limit` fresh items from a pool (skipping watched + already-seen,
    // deduping within the pool too); keep the shelf only if it clears `min`.
    fun claim(pool: List<CatalogItem>, limit: Int = 24, min: Int = 6): List<CatalogItem> {
        val taken = ArrayList<CatalogItem>()
        val local = HashSet<String>()
        for (it in pool) {
            if (it.archiveID in watched) continue
            val k = it.dedupKey
            if (k in seen || k in local) continue
            local.add(k); taken.add(it)
            if (taken.size >= limit) break
        }
        if (taken.size < min) return emptyList()
        seen.addAll(local)
        return taken
    }

    // Continue Watching claims first so its titles never resurface below.
    val (continueWatching, continueProgress) = continueWithProgress(container)
    continueWatching.forEach { seen.add(it.dedupKey) }

    val pdYear = app.archivewatch.android.studio.StudioRights.lastPublicDomainYear()   // Decision 137: 1930 on 2026-01-01
    suspend fun publicDomain() =
        claim(db.browse(year = pdYear, limit = 120, recommendOnly = true).filter { it.hasProfessionalArtwork })
    // In its two weeks the row claims its films before any other.
    val early = if (PublicDomainDay.isSeason()) publicDomain() else null

    // Featured shelves in the CANONICAL Apple-TV order (not featured.json file order) — owner
    // 2026-06-29 shelf parity. Ids absent from the catalog are skipped.
    val byId = featured?.shelves.orEmpty().associateBy { it.id }
    val shelves = mutableListOf<Pair<String, List<CatalogItem>>>()
    for (id in HOME_SHELF_PRIORITY) {
        val shelf = byId[id] ?: continue
        val resolved = if (shelf.type == "curated" && shelf.items.isNotEmpty()) {
            db.itemsByIDs(shelf.items.map { it.archiveID })
        } else {
            db.shelf(shelf.id, 32, allowStandaloneTV = shelf.category == "tv-series")
        }
        // Home shows PROFESSIONAL posters only — the iOS/web rule, applied
        // here so a frame-grab cover never leads a shelf (owner 2026-08-31:
        // "only professional posters should show up on the Home Screen").
        // A shelf that cannot field 6 of them hides rather than pad itself.
        val taken = claim(resolved.filter { it.hasProfessionalArtwork }, min = 6)
        if (taken.isNotEmpty()) shelves.add(shelf.title.ifEmpty { shelf.id } to taken)
    }

    // Hero: well-composed WIDE backdrops only — REQUIRE a real backdrop, never a cropped 2:3
    // poster or frame-grab cover. The hero hides if none qualify (owner 2026-06-29).
    // The hero needs backdropURL and synopsis, which a LIST row does not
    // carry — shelves are built from the `items` columns so Home can draw
    // without decoding a thousand blobs. So resolve the FULL item for a
    // small pool of candidates: ~40 decodes instead of a thousand, and the
    // hero gets its backdrop and description back. (Without this it filtered
    // on a null backdrop and came up empty — a banner that silently
    // disappeared while every shelf still rendered.)
    //
    // The candidates were the FIRST 40 items in shelf order, with no
    // shuffle anywhere, so the hero was the same six films on every
    // launch — for good. (Found 2026-09-06 while fixing the identical
    // defect on Roku, where the owner reported it: "the same films every
    // single time I open the app".) tvOS has drawn from a deep
    // popularity window and shuffled the whole pool since 2026-06-29;
    // this brings Android to the same rule.
    //
    // The order matters for COST, not just variety. `backdropURL` lives
    // only in the item_json blob — it is not an `items` column — so it
    // cannot be filtered on cheaply. Shuffle the cheap LIST rows first,
    // then decode a bounded slice of them: 60 decodes, a different 60
    // each launch, instead of a thousand (the load-perf lesson that took
    // Google TV cold start from 32s to 6.3s).
    val heroSeed = System.currentTimeMillis()
    val heroPool = db.browse(
        sort = BrowseSort.POPULAR, limit = 1500, homeOnly = true, heroOnly = true,
    ).filter { it.hasProfessionalArtwork }
        .distinctBy { it.archiveID }
    val heroCandidates = heroPool.shuffled(Random(heroSeed)).take(60)
    val hero = db.itemsByIDs(heroCandidates.map { it.archiveID })
        // Checked AGAIN here because these are the only rows that can be:
        // `itemsByIDs` decodes item_json, so unlike the lite browse rows
        // they actually carry `rightsBucket`.
        .filter { it.backdropURL != null && it.isHeroRightsSafe }
        // itemsByIDs does not promise the order it was asked in, so shuffle
        // again rather than let an id ordering decide which six lead.
        .shuffled(Random(heroSeed))
        .take(6)
    // Tonight (ANDROID-DESIGN §4.1c) leads: the same film every platform
    // shows on this local date.
    val tonight = container.editorial.tonightID(SavedHome.day())?.let { id ->
        db.itemsByIDs(listOf(id)).firstOrNull { it.backdropURL != null && it.isHeroRightsSafe }
    }
    val heroFinal = if (tonight != null) {
        listOf(tonight) + hero.filter { it.archiveID != tonight.archiveID }.take(5)
    } else hero

    // Category tiles count-gate >=30 (the apps' rule — a near-empty grid
    // never ships behind a tile).
    val categories = featured?.categories.orEmpty()
        .filter { db.browseCount(contentType = it.id) >= 30 }
    return HomePayload(
        hero = heroFinal,
        tonightID = tonight?.archiveID,
        continueWatching = continueWatching,
        continueProgress = continueProgress,
        shelves = shelves,
        topRated = claim(db.topRated().filter { it.hasProfessionalArtwork }),
        watchingNow = claim(db.watchingNow().filter { it.hasProfessionalArtwork }),
        communityFavorites = claim(db.communityFavorites().filter { it.hasProfessionalArtwork }),
        mostDiscussed = claim(db.mostDiscussed().filter { it.hasProfessionalArtwork }),
        hiddenGems = claim(db.hiddenGems(40).filter { it.hasProfessionalArtwork }),
        directorShelves = db.topDirectors().mapNotNull { d ->
            val films = claim(db.byDirector(d).filter { it.hasProfessionalArtwork }, min = 6)
            if (films.isNotEmpty()) d to films else null
        },
        publicDomainYear = pdYear,
        publicDomainDay = early ?: publicDomain(),
        categories = categories,
        decades = db.decadeCounts(),
        loaded = true,
    )
}

private fun androidx.compose.foundation.lazy.LazyListScope.publicDomainRow(payload: HomePayload, nav: Nav) {
    if (payload.publicDomainDay.isEmpty()) return
    item(key = "pdday") {
        ShelfRow(
            "Public Domain Day", payload.publicDomainDay,
            subtitle = PublicDomainDay.rowSubtitle(payload.publicDomainYear),
            onHeader = { nav.push(app.archivewatch.android.ui.publicDomainDayRoute()) },
            onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(container: AppContainer, nav: Nav) {
    val payload by rememberHomePayload(container)
    // Saved by AppRoot's per-tab state holder, so Back lands where you were.
    val listState = androidx.compose.foundation.lazy.rememberLazyListState()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Archive Watch", fontWeight = FontWeight.Bold) },
                actions = {
                    IconButton(onClick = { nav.push(Route.Surprise) }) {
                        Icon(Icons.Default.Shuffle, contentDescription = "Surprise Me")
                    }
                    IconButton(onClick = { nav.push(Route.Settings) }) {
                        Icon(Icons.Default.Settings, contentDescription = "Settings")
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        if (!payload.loaded) {
            LoadingBox(Modifier.padding(padding))
            return@Scaffold
        }
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize().padding(padding),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            if (payload.hero.isNotEmpty()) {
                item(key = "hero") { HeroCarousel(payload.hero, payload.tonightID) { nav.openItem(it.archiveID, it.seriesID, it.contentType) } }
            }
            if (PublicDomainDay.isSeason()) publicDomainRow(payload, nav)
            if (payload.categories.isNotEmpty()) {
                item(key = "cats") {
                    CategoryTilesRow(payload.categories) { cat ->
                        nav.push(Route.Filtered(title = cat.displayName, contentType = cat.id))
                    }
                }
            }
            if (payload.continueWatching.isNotEmpty()) {
                item(key = "continue") {
                    ShelfRow("Continue Watching", payload.continueWatching,
                        progressByID = payload.continueProgress, onItem = {
                        nav.openItem(it.archiveID, it.seriesID, it.contentType)
                    })
                }
            }
            payload.shelves.forEach { (title, items) ->
                item(key = "shelf-$title") {
                    ShelfRow(title, items, onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) })
                }
            }
            if (payload.topRated.isNotEmpty()) {
                item(key = "toprated") {
                    ShelfRow(
                        "Top Rated",
                        payload.topRated,
                        subtitle = "Highest rated on IMDb",
                        onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) },
                    )
                }
            }
            if (payload.watchingNow.isNotEmpty()) {
                item(key = "watchingnow") {
                    ShelfRow("Watching Now", payload.watchingNow,
                        subtitle = "Most-viewed on archive.org this month",
                        onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) })
                }
            }
            if (payload.communityFavorites.isNotEmpty()) {
                item(key = "commfav") {
                    ShelfRow("Community Favorites", payload.communityFavorites,
                        subtitle = "Most-favorited by archive.org viewers",
                        onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) })
                }
            }
            if (payload.mostDiscussed.isNotEmpty()) {
                item(key = "mostdisc") {
                    ShelfRow("Most Discussed", payload.mostDiscussed,
                        subtitle = "Most reviewed on archive.org",
                        onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) })
                }
            }
            if (payload.hiddenGems.isNotEmpty()) {
                item(key = "gems") {
                    ShelfRow(
                        "Hidden Gems",
                        payload.hiddenGems,
                        subtitle = "Rarely watched on archive.org",
                        onItem = { nav.openItem(it.archiveID, it.seriesID, it.contentType) },
                    )
                }
            }
            payload.directorShelves.forEach { (director, films) ->
                item(key = "dir-$director") {
                    ShelfRow("Directed by $director", films, onItem = {
                        nav.openItem(it.archiveID, it.seriesID, it.contentType)
                    })
                }
            }
            if (!PublicDomainDay.isSeason()) publicDomainRow(payload, nav)
            if (payload.decades.isNotEmpty()) {
                item(key = "eras") {
                    EraTilesRow(payload.decades) { decade ->
                        nav.push(Route.Filtered(title = "${decade}s", decade = decade))
                    }
                }
            }
            item(key = "footer") { Spacer(Modifier.height(24.dp)) }
        }
    }
}

/** Rotating hero — designed-art items, auto-advance every 7s. */
@Composable
private fun HeroCarousel(items: List<CatalogItem>, tonightID: String?, onItem: (CatalogItem) -> Unit) {
    val pagerState = rememberPagerState { items.size }
    val context = LocalContext.current
    LaunchedEffect(items.size) {
        while (true) {
            delay(7_000)
            // No page turns by itself with animations off or TalkBack on (WCAG
            // 2.2.2). Asked at every turn: neither change redraws this screen.
            val still = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f ||
                context.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled == true
            if (still) continue
            val next = (pagerState.currentPage + 1) % items.size
            pagerState.animateScrollToPage(next)
        }
    }
    HorizontalPager(state = pagerState) { page ->
        val item = items[page]
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .aspectRatio(16f / 9f)
                .clip(RoundedCornerShape(16.dp))
                .clickable { onItem(item) },
        ) {
            BackdropImage(
                url = item.backdropURL,
                contentDescription = item.title,
                accent = item.accentColor,
                modifier = Modifier.fillMaxSize(),
            )
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0.5f to Color.Transparent,
                            1f to Color.Black.copy(alpha = 0.85f),
                        ),
                    ),
            )
            Column(
                modifier = Modifier
                    .align(androidx.compose.ui.Alignment.BottomStart)
                    .padding(16.dp),
            ) {
                if (item.archiveID == tonightID) {
                    KindEyebrow(item.contentType, item.accentColor, label = "Tonight")
                }
                Text(
                    item.title,
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    color = Color.White,
                    maxLines = 2,
                )
                val meta = listOfNotNull(item.year?.toString(), item.director).joinToString(" · ")
                if (meta.isNotEmpty()) {
                    Text(
                        meta,
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = 0.8f),
                    )
                }
            }
        }
    }
}
