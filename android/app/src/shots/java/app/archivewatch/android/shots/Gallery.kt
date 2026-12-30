package app.archivewatch.android.shots

import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.fragment.app.FragmentActivity
import androidx.media3.exoplayer.ExoPlayer
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.app.ArchiveWatchApplication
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
import app.archivewatch.android.ui.tv.LocalIsTelevision
import app.archivewatch.android.ui.tv.TvFilterPanel
import app.archivewatch.android.ui.tv.TvJoinRoomScreen
import app.archivewatch.android.ui.tv.TvSharedListScreen

// The screens no launch door reaches, each drawn alone:
//   adb shell am start -n com.archivewatch.app.shots/app.archivewatch.android.shots.GalleryActivity --es APP_SHOW PersonScreen
// Sample data is public-domain films from the bundled catalog.

private const val FILM = "Impact_1949"
private val SAMPLE = listOf("Impact_1949", "his_girl_friday", "white.zombie.1932")
private const val LIST = "Saturday matinee"

class GalleryActivity : FragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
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
        "VersionSheet" -> VersionSheet(FILM, film.downloadURL) {}
        "GetSubtitlesSheet" -> GetSubtitlesSheet(container, film) {}
        "StudioPanel" -> StudioPanel(StudioHealth(isRunning = true, encodedFramesPerSecond = 30, filmFramesPerSecond = 24), {}, {})
        "PhonePlayerOptionsSheet" -> PhonePlayerOptionsSheet(remember { ExoPlayer.Builder(context).build() },
            remember { AudioSyncOffset() }, spec, emptyList(), container) {}
        "TvPlayerOptionsPanel" -> TvPlayerOptionsPanel(remember { ExoPlayer.Builder(context).build() },
            remember { AudioSyncOffset() }, spec, emptyList(), container, {})
        else -> Text("NO SUCH SCREEN: $show")
    }
}
