package app.archivewatch.android.ui

import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.setValue
import app.archivewatch.android.data.PlaySpec
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

/** Top-level content tabs (Settings rides the Home top bar gear). */
enum class Tab(val label: String) {
    Home("Home"), Browse("Browse"), Channels("Channels"), Search("Search"), Library("Library")
}

/** Every pushable destination — plain state-based navigation for v1. */
sealed interface Route {
    data class Detail(val archiveID: String) : Route
    data class Series(val slug: String) : Route
    data class Player(val spec: PlaySpec) : Route
    data class Filtered(val title: String, val contentType: String? = null,
                        val decade: Int? = null, val year: Int? = null,
                        val keyword: String? = null,
                        // Public Domain Day explorer (iOS parity): year CHIPS
                        // for recent PD-entry years ride the filtered grid.
                        val pdExplorer: Boolean = false) : Route
    data class Playlist(val playlistID: String) : Route
    /** A playlist somebody sent as a link. It carries the whole list because
        there is nothing to look it up BY — the list travelled inside the url. */
    data class SharedList(val name: String, val archiveIDs: List<String>) : Route
    data class Collection(val id: String, val title: String, val blurb: String? = null) : Route
    data class Person(val name: String, val tmdbPersonID: Int? = null) : Route
    data class ClipStudio(val archiveID: String) : Route
    data object Collections : Route
    data object Cartoon : Route
    data object Party : Route
    data object Surprise : Route
    data object Settings : Route
}

/** Selected tab + one shared back stack; BackHandler pops. */
class Nav {
    var tab by mutableStateOf(Tab.Home)
    val stack = mutableStateListOf<Route>()

    fun push(route: Route) {
        stack.add(route)
    }

    fun pop() {
        stack.removeLastOrNull()
    }

    fun openItem(archiveID: String, seriesID: String? = null, contentType: String? = null) {
        if (contentType == "tv-series") push(Route.Series(seriesID ?: archiveID))
        else push(Route.Detail(archiveID))
    }

    companion object {
        // Survive process death: persist the tab + the pushable stack (a low-memory
        // kill otherwise dumps the user back to Home). The Player route is NOT
        // restored — reviving a mid-playback session is worse than landing on the
        // title. A control char is the field separator (titles never contain it).
        private const val SEP = "\u0001"

        val Saver = listSaver<Nav, String>(
            save = { nav ->
                buildList {
                    add("tab$SEP${nav.tab.name}")
                    nav.stack.forEach { encode(it)?.let(::add) }
                }
            },
            restore = { entries ->
                Nav().apply {
                    entries.forEach { entry ->
                        val p = entry.split(SEP)
                        if (p[0] == "tab") runCatching { tab = Tab.valueOf(p[1]) }
                        else decode(p)?.let { stack.add(it) }
                    }
                }
            },
        )

        private fun encode(r: Route): String? = when (r) {
            is Route.Detail -> "detail$SEP${r.archiveID}"
            is Route.Series -> "series$SEP${r.slug}"
            is Route.Filtered -> "filtered$SEP${r.title}$SEP${r.contentType ?: ""}$SEP${r.decade ?: ""}$SEP${r.year ?: ""}$SEP${if (r.pdExplorer) "1" else ""}$SEP${r.keyword ?: ""}"
            is Route.Playlist -> "playlist$SEP${r.playlistID}"
            // Saved through the SAME encoder the share links use. A blob is a
            // single base64url token (A-Za-z0-9-_), so it can never collide
            // with the separator, and the route survives process death without
            // a second serialisation format to keep in step.
            is Route.SharedList ->
                "sharedlist$SEP${app.archivewatch.android.data.PlaylistShare.blob(r.name, r.archiveIDs)}"
            is Route.Collection -> "collection$SEP${r.id}$SEP${r.title}$SEP${r.blurb ?: ""}"
            is Route.Person -> "person$SEP${r.name}$SEP${r.tmdbPersonID ?: ""}"
            is Route.ClipStudio -> "clip$SEP${r.archiveID}"
            Route.Collections -> "collections"
            Route.Cartoon -> "cartoon"
            Route.Party -> "party"
            Route.Surprise -> "surprise"
            Route.Settings -> "settings"
            is Route.Player -> null
        }

        private fun decode(p: List<String>): Route? = when (p[0]) {
            "detail" -> Route.Detail(p[1])
            "series" -> Route.Series(p[1])
            "filtered" -> Route.Filtered(p[1], p[2].ifEmpty { null }, p[3].toIntOrNull(),
                p.getOrNull(4)?.toIntOrNull(), pdExplorer = p.getOrNull(5) == "1",
                keyword = p.getOrNull(6)?.ifEmpty { null })
            "playlist" -> Route.Playlist(p[1])
            "sharedlist" -> app.archivewatch.android.data.PlaylistShare.decode(p[1])
                ?.let { Route.SharedList(it.name, it.archiveIDs) }
            "collection" -> Route.Collection(p[1], p[2], p[3].ifEmpty { null })
            "person" -> Route.Person(p[1], p.getOrNull(2)?.toIntOrNull())
            "clip" -> Route.ClipStudio(p[1])
            "collections" -> Route.Collections
            "cartoon" -> Route.Cartoon
            "party" -> Route.Party
            "surprise" -> Route.Surprise
            "settings" -> Route.Settings
            else -> null
        }
    }
}

/** archivewatch://item/{id} (+ /surprise, /channels) hand-off from
    MainActivity to AppRoot. */
object DeepLinks {
    val pendingItem = MutableStateFlow<String?>(null)
    val pendingAction = MutableStateFlow<String?>(null)   // "surprise" | "channels"
    /** A shared playlist decoded from an incoming link (PlaylistShare). */
    val pendingSharedList = MutableStateFlow<app.archivewatch.android.data.PlaylistShare.Shared?>(null)
    /** Verification hook only (`--es aw_start_tab <name>`); never set in normal use. */
    val pendingTab = MutableStateFlow<String?>(null)
    /** Verification hook only (`--es aw_start_route <name>`); never set in normal use. */
    val pendingRoute = MutableStateFlow<String?>(null)
    /** DEBUG `--ez aw_mute true`: every player plays at volume 0. */
    @Volatile var forceMute = false
    /** DEBUG `--ez aw_fail_copy true`: a title's first copy is not there. */
    @Volatile var failCopies = 0
    /** DEBUG `--es aw_studio_item <archiveID>` — arm Watch Together Studio on it. */
    val pendingStudioItem = MutableStateFlow<String?>(null)

    /**
     * `--es aw_studio_dest rtmp://host:port/app` + `--es aw_studio_key <path>`
     * — a BENCH destination for the Studio, so §6.4/§6.5/§6.6 can be driven
     * through the real app instead of only from a JVM harness.
     *
     * **DEBUG BUILDS ONLY**, enforced in `MainActivity`. A release build that
     * honoured this would let any app on the device launch ours with a
     * destination of its choosing and redirect a host's broadcast, which is a
     * real attack and not a theoretical one.
     */
    val pendingStudioDest = MutableStateFlow<String?>(null)
    val pendingStudioKey = MutableStateFlow<String?>(null)

    /**
     * `--es aw_studio_chat <channel>` — the Twitch channel the program
     * carries (§6.4). An INTENT EXTRA, not an environment variable: an
     * Android app launched by `am start` inherits the zygote's environment,
     * so `System.getenv` here reads nothing and the feature looks broken on a
     * device while working perfectly in a unit test.
     *
     * DEBUG BUILDS ONLY, enforced in `MainActivity`, like the item and the
     * destination: an exported activity must not let another app arm the
     * host's Studio.
     */
    val pendingStudioChat = MutableStateFlow<String?>(null)

    /**
     * `--es aw_room_join <code> --es aw_room_film <archiveID>` — join a
     * Watch Together room the way the Join dialog hands it over, straight into
     * the film's player. DEBUG ONLY: a verification door, like Apple's
     * AW_ROOM_JOIN.
     */
    val pendingRoomJoin = MutableStateFlow<Pair<String, String>?>(null)

    /**
     * `--es aw_play_url <url>` — play THIS url instead of resolving the
     * archive id. DEBUG ONLY, and gated for the same reason the bench
     * destination is: honouring it in a release build would let any app make
     * the player fetch anything.
     *
     * It exists to answer one question the product cannot otherwise ask: are
     * the broadcast's audio and video in SYNC? Packet timestamps show only
     * that the tracks do not drift apart (§9.eee); proving that the same
     * instant carries the same PTS needs a clip with a known flash and a known
     * beep, which no film in the catalog provides.
     */
    val pendingPlayURL = MutableStateFlow<String?>(null)
}

/** The player publishes here so MainActivity can auto-enter Picture-in-Picture when the user
    leaves the app mid-playback, sized to the real video aspect. */
object PlaybackPresence {
    val active = MutableStateFlow(false)
    /** True while the Activity is in Picture-in-Picture. The player hides its
     *  chrome (title overlay + transport controller) in that window: a PiP
     *  tile is ~150dp wide, and chrome drawn over it covered the film. */
    val inPip = MutableStateFlow(false)
    /** The playing film's frame, width to height, for the PiP window. */
    val aspect = MutableStateFlow(16 to 9)
    /** The player view's bounds in the window; the film is fitted inside it. */
    val viewBounds = MutableStateFlow<android.graphics.Rect?>(null)
    val aspectWidth: Int get() = aspect.value.first
    val aspectHeight: Int get() = aspect.value.second
}

/**
 * The launch doors (`--es aw_start_tab <tab>`, `--es aw_start_route <route>`),
 * followed by BOTH roots so every phone and TV surface can be reached for a
 * check without steering by taps or D-pad presses. They were TV-only until
 * the 2026-09-29 audit, which left the phone reachable only by taps.
 */
suspend fun Nav.collectStartDoors() = coroutineScope {
    launch {
        DeepLinks.pendingTab.collect { name ->
            if (name == null) return@collect
            DeepLinks.pendingTab.value = null
            Tab.entries.firstOrNull { it.name.equals(name, ignoreCase = true) }?.let {
                stack.clear(); tab = it
            }
        }
    }
    launch {
        DeepLinks.pendingRoute.collect { name ->
            if (name == null) return@collect
            DeepLinks.pendingRoute.value = null
            val route: Route? = when {
                name == "collections" -> Route.Collections
                name == "surprise" -> Route.Surprise
                name == "cartoon" -> Route.Cartoon
                name == "party" -> Route.Party
                name == "settings" -> Route.Settings
                name.startsWith("series:") -> Route.Series(name.removePrefix("series:"))
                name.startsWith("item:") -> Route.Detail(name.removePrefix("item:"))
                name.startsWith("decade:") ->
                    name.removePrefix("decade:").toIntOrNull()?.let {
                        Route.Filtered(title = "" + it + "s", decade = it)
                    }
                else -> null
            }
            route?.let { push(it) }
        }
    }
}

/** The newest year past the age line, with the years before it a chip away. */
fun publicDomainDayRoute() = Route.Filtered(
    title = "Public Domain Day",
    year = app.archivewatch.android.studio.StudioRights.lastPublicDomainYear(),
    pdExplorer = true,
)
