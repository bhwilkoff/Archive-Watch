package app.archivewatch.android.ui.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.unit.dp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.ui.CollectionCard
import app.archivewatch.android.ui.CollectionShown
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.shownCollections

private const val COLLECTION_COLUMNS = 2

/**
 * Collections, on a television.
 *
 * The phone screen is a LazyColumn of full-width Cards, and it was MEASURED
 * wrong here rather than merely judged: a uiautomator dump on a Google TV put
 * the "Collections" title at y=36 (above the 54 safe top), every count badge
 * at x=1814..1860 (past the 1824 safe right edge, so "240" is clipped on a
 * panel that overscans) and a blurb at y=1048 — 8 of 19 text nodes outside the
 * band. It was reachable, because the Card already takes tvFocusable under
 * LocalIsTelevision; being reachable is not the same as being readable.
 *
 * A GRID rather than a list, which is the shape the Roku channel settled on
 * for the same surface: full-width rows waste a 16:9 panel and force the count
 * out to the far edge, where overscan eats it.
 */
@Composable
fun TvCollectionsScreen(container: AppContainer, nav: Nav) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    val collections by produceState<List<CollectionShown>?>(null, dbVersion) { value = shownCollections(container) }

    val firstCard = remember { FocusRequester() }
    val rows = collections.orEmpty()
    ClaimInitialFocus(firstCard, key = rows.isEmpty())
    val railFocus = LocalTvRailFocus.current

    Column(Modifier.fillMaxSize()) {
        TvPageHeader(
            title = "Collections",
            meta = when {
                collections == null -> "Loading…"
                rows.isEmpty() -> "No collections are available right now."
                else -> null
            },
        )

        LazyVerticalGrid(
            columns = GridCells.Fixed(COLLECTION_COLUMNS),
            contentPadding = PaddingValues(
                start = TvDims.OverscanH,
                end = TvDims.OverscanH,
                // Room for the focused card, which grows past its place.
                top = 12.dp,
                bottom = TvDims.OverscanV,
            ),
            horizontalArrangement = Arrangement.spacedBy(20.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            itemsIndexed(rows, key = { _, it -> it.meta.id }) { index, c ->
                CollectionCard(
                    c, TvType.Heading, TvType.Label,
                    Modifier.tvFocusable(
                        onClick = { nav.push(Route.Collection(c.meta.id, c.meta.title, c.meta.blurb)) },
                        focusRequester = if (index == 0) firstCard else null,
                        shape = RoundedCornerShape(12.dp),
                        scaleWhenFocused = 1.04f,
                        exitLeftTo = if (index % COLLECTION_COLUMNS == 0) railFocus else null,
                    ),
                )
            }
        }
    }
}
