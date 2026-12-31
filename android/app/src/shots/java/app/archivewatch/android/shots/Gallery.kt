package app.archivewatch.android.shots

import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.currentComposer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.reflect.asComposableMethod
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.fragment.app.FragmentActivity
import androidx.media3.exoplayer.ExoPlayer
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.app.ArchiveWatchApplication
import app.archivewatch.android.data.Caption
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.PlaySpec
import app.archivewatch.android.player.AudioSyncOffset
import app.archivewatch.android.studio.StudioHealth
import app.archivewatch.android.ui.FilterSheet
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.StudioPanel
import app.archivewatch.android.ui.screens.*
import app.archivewatch.android.ui.theme.ArchiveWatchTheme
import kotlinx.coroutines.delay
import app.archivewatch.android.ui.tv.LocalIsTelevision
import app.archivewatch.android.ui.tv.TvFilterPanel
import app.archivewatch.android.ui.tv.TvJoinRoomScreen
import app.archivewatch.android.ui.tv.TvSharedListScreen

private val none: () -> Unit = {}

/** Draw one of a file's private composables, with every argument in its order. A renamed one stops this screen. */
@Composable
private fun byName(file: String, name: String, vararg args: Any?) {
    val method = remember(name) {
        val path = if ('.' in file) "app.archivewatch.android.ui.$file" else "app.archivewatch.android.ui.screens.$file"
        Class.forName(path).declaredMethods.first { it.name == name }
            .apply { isAccessible = true }.asComposableMethod() ?: error("$name is not a composable")
    }
    method.invoke(currentComposer, null, *args)
}

// The screens no launch door reaches, each drawn alone:
//   adb shell am start -n com.archivewatch.app.shots/app.archivewatch.android.shots.GalleryActivity --es APP_SHOW PersonScreen
// Sample data is public-domain films from the bundled catalog.

private const val FILM = "Impact_1949"
private val SAMPLE = listOf("Impact_1949", "his_girl_friday", "white.zombie.1932")
private const val LIST = "Saturday matinee"

class GalleryActivity : FragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(android.graphics.Color.TRANSPARENT), SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        val container = (application as ArchiveWatchApplication).container
        val show = intent?.getStringExtra("APP_SHOW").orEmpty()
        val isTv = packageManager.hasSystemFeature(android.content.pm.PackageManager.FEATURE_LEANBACK)
        setContent {
            ArchiveWatchTheme {
                CompositionLocalProvider(LocalIsTelevision provides isTv) {
                    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                        Screen(container, show)
                    }
                }
            }
        }
    }
}

@Composable
private fun Screen(container: AppContainer, show: String) {
    val nav = remember { Nav() }
    val context = LocalContext.current
    val item by produceState<CatalogItem?>(null) { value = container.catalog.awaitDb().item(FILM) }
    val film = item ?: return
    val url = film.downloadURL.orEmpty()
    val spec = PlaySpec(id = FILM, title = film.title, url = url)
    when (show) {
        "CollectionGridScreen" -> CollectionGridScreen(container, nav, Route.Collection("Film_Noir", "Film Noir"))
        "PersonScreen" -> PersonScreen(container, nav, "Brian Donlevy")
        "ClipStudioScreen" -> ClipStudioScreen(container, nav, FILM)
        "PlayerScreen" -> PlayerScreen(container, nav, spec)
        "SharedListScreen" -> SharedListScreen(container, nav, LIST, SAMPLE)
        "TvSharedListScreen" -> TvSharedListScreen(container, nav, LIST, SAMPLE)
        "TvJoinRoomScreen" -> TvJoinRoomScreen(container, nav)
        "PlaylistScreen" -> {
            val id by produceState<String?>(null) {
                if (container.userState.playlists().none { it.name == LIST }) container.userState.createPlaylist(LIST, SAMPLE)
                value = container.userState.playlists().first { it.name == LIST }.id
            }
            id?.let { PlaylistScreen(container, nav, it) }
        }
        "FilterSheet" -> FilterSheet(CatalogFacets(), {}, 100, { container.catalog.awaitDb().facetOptions(it, CatalogFacets()) }, {})
        "TvFilterPanel" -> TvFilterPanel(CatalogFacets(), {}, { container.catalog.awaitDb().facetOptions(it, CatalogFacets()) }, {})
        "StudioPanel" -> StudioPanel(StudioHealth(isRunning = true, encodedFramesPerSecond = 30, filmFramesPerSecond = 24), {}, {})
        "VersionSheet" -> byName("DetailScreenKt", "VersionSheet", FILM, film.downloadURL, none)
        "GetSubtitlesSheet" -> byName("DetailScreenKt", "GetSubtitlesSheet", container, film, none)
        "PhonePlayerOptionsSheet", "TvPlayerOptionsPanel" -> {
            // A player with nothing loaded makes no sound; the panel only reads its settings.
            val player = remember { ExoPlayer.Builder(context).build() }
            val sync = remember { AudioSyncOffset() }
            val captions = emptyList<Caption>()
            if (show == "TvPlayerOptionsPanel") {
                val open: (String) -> Unit = {}
                byName("PlayerScreenKt", show, player, sync, spec, captions, container, none, open)
            } else byName("PlayerScreenKt", show, player, sync, spec, captions, container, none)
        }
        // The rail open: it shows its names only while something in it has focus.
        "TvRailButton" -> {
            val rail = remember { FocusRequester() }
            // Boxed, so the rail keeps its own width instead of the window's.
            Box { byName("tv.TvAppRootKt", "TvNavRail", nav, rail) }
            LaunchedEffect(Unit) {
                delay(1_000)
                rail.requestFocus()
            }
        }
        else -> Text("NO SUCH SCREEN: $show")
    }
}
