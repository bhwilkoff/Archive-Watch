package app.archivewatch.android.ui

import app.archivewatch.android.data.PlaySpec
import app.archivewatch.android.studio.StudioController
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.navigationsuite.NavigationSuiteScaffold
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.saveable.rememberSaveable
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.ui.screens.BrowseScreen
import app.archivewatch.android.ui.screens.ChannelsScreen
import app.archivewatch.android.ui.screens.CartoonScreen
import app.archivewatch.android.ui.screens.CollectionGridScreen
import app.archivewatch.android.ui.screens.SharedListScreen
import app.archivewatch.android.ui.screens.CollectionsScreen
import app.archivewatch.android.ui.screens.PersonScreen
import app.archivewatch.android.ui.screens.ClipStudioScreen
import app.archivewatch.android.ui.screens.DetailScreen
import app.archivewatch.android.ui.screens.HomeScreen
import app.archivewatch.android.ui.screens.LibraryScreen
import app.archivewatch.android.ui.screens.PlayerScreen
import app.archivewatch.android.ui.screens.SearchScreen
import app.archivewatch.android.ui.screens.SeriesDetailScreen
import app.archivewatch.android.ui.screens.SettingsScreen
import app.archivewatch.android.ui.screens.FilteredGridScreen
import app.archivewatch.android.ui.screens.PlaylistScreen
import app.archivewatch.android.ui.screens.SurpriseScreen

/**
 * Root scaffold: NavigationSuiteScaffold (bottom bar → rail → drawer by
 * window size) over four content tabs, with a plain state-based back
 * stack rendered above the tab content. Settings is NOT a tab — it rides
 * the Home top-bar gear (same verb placement as iOS).
 */
@Composable
fun AppRoot(container: AppContainer) {
    val nav = rememberSaveable(saver = Nav.Saver) { Nav() }

    // archivewatch://item/{id} deep link → Detail; a "series:" id (the
    // archivewatch.org/series/{slug} App Link) → the series page, else a
    // shared series link lands on a dead "Not playable" Detail.
    LaunchedEffect(Unit) {
        DeepLinks.pendingItem.collect { id ->
            if (id != null) {
                DeepLinks.pendingItem.value = null
                if (id.startsWith("series:")) {
                    nav.push(Route.Series(id.removePrefix("series:")))
                } else {
                    nav.push(Route.Detail(id))
                }
            }
        }
    }
    // Verification hooks (aw_start_tab / aw_start_route), as on TV.
    LaunchedEffect(Unit) { nav.collectStartDoors() }
    // A playlist somebody sent as a link. No catalogue wait and no retry,
    // unlike a deep-linked ITEM: the playlist travelled inside the url, so
    // there is nothing to resolve before showing it.
    LaunchedEffect(Unit) {
        DeepLinks.pendingSharedList.collect { shared ->
            if (shared != null) {
                DeepLinks.pendingSharedList.value = null
                nav.push(Route.SharedList(shared.name, shared.archiveIDs))
            }
        }
    }
    // App Shortcut actions (archivewatch://surprise | /channels).
    LaunchedEffect(Unit) {
        DeepLinks.pendingAction.collect { action ->
            if (action != null) {
                DeepLinks.pendingAction.value = null
                when (action) {
                    "surprise" -> nav.push(Route.Surprise)
                    "channels" -> { nav.stack.clear(); nav.tab = Tab.Channels }
                    "search" -> { nav.stack.clear(); nav.tab = Tab.Search }
                    "library" -> { nav.stack.clear(); nav.tab = Tab.Library }
                    "collections" -> nav.push(Route.Collections)
                    "cartoons" -> nav.push(Route.Cartoon)
                    "settings" -> nav.push(Route.Settings)
                    "party" -> nav.push(Route.Party)
                    "publicdomain" -> nav.push(publicDomainDayRoute())
                }
            }
        }
    }

    // Verification hook: arm Watch Together Studio on a film and open the
    // player — the SAME door TvAppRoot has carried since §9.4, and the reason
    // it is here now is that it was television-only. SCRATCHPAD item 8 said
    // the missing phone measurement was waiting on the Pixel's adb pairing; it
    // was waiting on TWO things, and this was the silent one — the pairing
    // would have arrived and the door still would not have opened. It goes
    // through the RIGHTS GATE like any other route in: a hook that skipped it
    // would test something the product cannot do.
    LaunchedEffect(Unit) {
        DeepLinks.pendingStudioItem.collect { id ->
            if (id == null) return@collect
            DeepLinks.pendingStudioItem.value = null
            val item = container.catalog.awaitDb().item(id) ?: return@collect
            if (StudioController.arm(item)) {
                item.downloadURL?.let { url ->
                    nav.push(Route.Player(PlaySpec(
                        id = item.archiveID, title = item.title,
                        description = item.synopsis, url = url,
                        captions = item.captions ?: emptyList(),
                        runtimeSeconds = item.runtimeSeconds)))
                }
            } else {
                android.util.Log.w("AWSTUDIO", "refused: " + StudioController.refusal)
            }
        }
    }

    LaunchedEffect(Unit) {
        DeepLinks.pendingRoomJoin.collect { pair ->
            val (code, filmID) = pair ?: return@collect
            DeepLinks.pendingRoomJoin.value = null
            val item = container.catalog.awaitDb().item(filmID) ?: return@collect
            val url = item.downloadURL ?: return@collect
            android.util.Log.i("AWFOLLOW", "door will join room $code")
            // A LINK names the film but not the host's copy: read the room so
            // the player built next plays the host's file.
            app.archivewatch.android.studio.StudioRoomCopy.prime(code)
            app.archivewatch.android.studio.StudioSyncFollower.pending = code
            app.archivewatch.android.studio.StudioSyncFollower.pendingFilm = item.archiveID
            nav.push(Route.Player(PlaySpec(
                id = item.archiveID, title = item.title,
                description = item.synopsis, url = url,
                captions = item.captions ?: emptyList(),
                runtimeSeconds = item.runtimeSeconds)))
        }
    }

    BackHandler(enabled = nav.stack.isNotEmpty()) { nav.pop() }

    // The player is the one route that lives OUTSIDE the navigation scaffold.
    // Inside it, the bottom tab bar stayed on screen over the film — and rode
    // along into the Picture-in-Picture window, where five tab labels covered
    // most of the video (user report, 2026-09-03, with screenshots). A film
    // gets the whole window; the tabs come back when it is popped.
    val playerRoute = nav.stack.lastOrNull() as? Route.Player
    // Above the player's early return, so the full-screen player does not
    // discard the tabs' and the routes' saved state.
    val tabStates = androidx.compose.runtime.saveable.rememberSaveableStateHolder()
    val routeStates = app.archivewatch.android.ui.rememberRouteStates(nav)
    if (playerRoute != null) {
        Surface(color = androidx.compose.ui.graphics.Color.Black, modifier = Modifier.fillMaxSize()) {
            androidx.compose.runtime.key(playerRoute.spec) { PlayerScreen(container, nav, playerRoute.spec) }
        }
        return
    }

    Surface(color = MaterialTheme.colorScheme.background) {
        NavigationSuiteScaffold(
            navigationSuiteItems = {
                item(
                    selected = nav.tab == Tab.Home && nav.stack.isEmpty(),
                    onClick = { nav.stack.clear(); nav.tab = Tab.Home },
                    icon = { Icon(Icons.Default.Home, contentDescription = null) },
                    label = { Text(Tab.Home.label) },
                )
                item(
                    selected = nav.tab == Tab.Browse && nav.stack.isEmpty(),
                    onClick = { nav.stack.clear(); nav.tab = Tab.Browse },
                    icon = { Icon(Icons.Outlined.GridView, contentDescription = null) },
                    label = { Text(Tab.Browse.label) },
                )
                item(
                    selected = nav.tab == Tab.Channels && nav.stack.isEmpty(),
                    onClick = { nav.stack.clear(); nav.tab = Tab.Channels },
                    icon = { Icon(Icons.Default.LiveTv, contentDescription = null) },
                    label = { Text(Tab.Channels.label) },
                )
                item(
                    selected = nav.tab == Tab.Search && nav.stack.isEmpty(),
                    onClick = { nav.stack.clear(); nav.tab = Tab.Search },
                    icon = { Icon(Icons.Default.Search, contentDescription = null) },
                    label = { Text(Tab.Search.label) },
                )
                item(
                    selected = nav.tab == Tab.Library && nav.stack.isEmpty(),
                    onClick = { nav.stack.clear(); nav.tab = Tab.Library },
                    icon = { Icon(Icons.Default.VideoLibrary, contentDescription = null) },
                    label = { Text(Tab.Library.label) },
                )
            },
        ) {
            Box(Modifier.fillMaxSize()) {
                // Only compose the tab when nothing is pushed. Otherwise the
                // hidden tab keeps running (Home's hero auto-advance timer, its
                // queries) behind the full-screen route on top of it.
                // Each tab's saveable state (scroll positions, a chosen Library
                // tab) is kept by name while a route covers it, so Back returns
                // to the place the viewer left, not the top.
                if (nav.stack.isEmpty()) {
                    tabStates.SaveableStateProvider(nav.tab.name) {
                        when (nav.tab) {
                            Tab.Home -> HomeScreen(container, nav)
                            Tab.Browse -> BrowseScreen(container, nav)
                            Tab.Channels -> ChannelsScreen(container, nav)
                            Tab.Search -> SearchScreen(container, nav)
                            Tab.Library -> LibraryScreen(container, nav)
                        }
                    }
                }
                // The pushed stack renders above the tab content; only the
                // top route is composed.
                nav.stack.lastOrNull()?.let { route ->
                    Surface(
                        color = MaterialTheme.colorScheme.background,
                        modifier = Modifier.fillMaxSize(),
                    ) {
                        RouteEntry(nav, routeStates, route) {
                        when (route) {
                            is Route.Detail -> DetailScreen(container, nav, route.archiveID)
                            is Route.Series -> SeriesDetailScreen(container, nav, route.slug)
                            is Route.Player -> Unit // rendered above, outside the scaffold
                            is Route.Filtered -> FilteredGridScreen(container, nav, route)
                            is Route.Playlist -> PlaylistScreen(container, nav, route.playlistID)
                            is Route.SharedList ->
                                SharedListScreen(container, nav, route.name, route.archiveIDs)
                            is Route.Collection -> CollectionGridScreen(container, nav, route)
                            is Route.Person -> PersonScreen(container, nav, route.name, route.tmdbPersonID)
                            is Route.ClipStudio -> ClipStudioScreen(container, nav, route.archiveID)
                            Route.Collections -> CollectionsScreen(container, nav)
                            Route.Cartoon -> CartoonScreen(container, nav)
                            Route.Party -> CartoonScreen(container, nav) // TV-only mode; unreachable on phone
                            Route.Surprise -> SurpriseScreen(container, nav)
                            Route.Settings -> SettingsScreen(container, nav)
                        }
                        }
                    }
                }
            }
        }
    }
}
