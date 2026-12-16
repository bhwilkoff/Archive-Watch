package app.archivewatch.android.ui.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.CatalogFacet
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.SortMemory
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.uniqueBy
import kotlinx.coroutines.launch
import java.text.NumberFormat

private const val PAGE_SIZE = 60

val CatalogFacetsSaver = listSaver<CatalogFacets, String>(
    save = { f -> CatalogFacet.entries.map { f[it].orEmpty() } },
    restore = { saved ->
        CatalogFacet.entries.foldIndexed(CatalogFacets()) { i, f, facet ->
            f.with(facet, saved[i].ifEmpty { null })
        }
    },
)

/**
 * TV Browse (docs/TV-DESIGN.md §4.6, §4.6g): a poster grid, narrowed from a
 * panel beside it. Paging is driven by FOCUS, not scroll position: on a TV the
 * viewer moves focus, and a scroll listener would fire late or not at all (§3.3).
 */
@Composable
fun TvBrowseScreen(container: AppContainer, nav: Nav) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    val scope = rememberCoroutineScope()

    var facets by rememberSaveable(stateSaver = CatalogFacetsSaver) { mutableStateOf(CatalogFacets()) }
    var panel by remember { mutableStateOf<TvFilterPage?>(null) }
    // Remembered per kind of grid (SortMemory): television keeps its own.
    val context = LocalContext.current
    var filmSort by remember { mutableStateOf(SortMemory.sort(context, SortMemory.BROWSE)) }
    var tvSort by remember { mutableStateOf(SortMemory.sort(context, SortMemory.TV)) }
    val isTV = facets.contentType == "tv-series"
    val sort = if (isTV) tvSort else filmSort

    var total by remember { mutableIntStateOf(0) }
    var endReached by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(true) }
    val items = remember { mutableStateListOf<CatalogItem>() }
    // One page request at a time (every focused tile near the end asks), and
    // a page asked for under the old filters is dropped when they change.
    var paging by remember { mutableStateOf(false) }
    var generation by remember { mutableIntStateOf(0) }

    val firstTile = remember { FocusRequester() }
    val filterButton = remember { FocusRequester() }
    val sortButton = remember { FocusRequester() }
    val gridState = rememberLazyGridState()

    LaunchedEffect(dbVersion, facets, sort) {
        generation += 1
        loading = true
        val db = container.catalog.awaitDb()
        total = db.browseCount(facets)
        val page = db.browse(facets, sort, PAGE_SIZE)
        // Swapped in one step: clearing first emptied the screen beside the panel.
        items.clear()
        items.addAll(page)
        endReached = page.size < PAGE_SIZE
        gridState.scrollToItem(0)
        loading = false
    }

    suspend fun loadMore() {
        if (endReached || loading || paging) return
        val db = container.catalog.db ?: return
        val asked = generation
        paging = true
        try {
            val page = db.browse(facets, sort, PAGE_SIZE, items.size)
            if (asked != generation) return
            items.addAll(page)
            if (page.size < PAGE_SIZE) endReached = true
        } finally {
            paging = false
        }
    }

    // §3.1: one claim, the films, once. Later filter changes leave focus in the panel.
    ClaimInitialFocus(filterButton)
    var claimedTile by remember { mutableStateOf(false) }
    LaunchedEffect(loading) {
        if (claimedTile || loading || items.isEmpty()) return@LaunchedEffect
        claimedTile = firstTile.claim()
    }

    fun close() {
        val back = if (panel == TvFilterPage.Sort) sortButton else filterButton
        panel = null
        scope.launch {
            gridState.scrollToItem(0)
            back.claim()
        }
    }

    Row(Modifier.fillMaxSize().padding(start = TvDims.OverscanH, top = TvDims.OverscanV)) {
        panel?.let { page ->
            TvFilterPanel(
                facets = facets, onFacets = { facets = it },
                sort = sort,
                onSort = {
                    if (isTV) tvSort = it else filmSort = it
                    SortMemory.remember(context, it, if (isTV) SortMemory.TV else SortMemory.BROWSE)
                },
                options = { container.catalog.awaitDb().facetOptions(it, facets) },
                start = page, onClose = ::close,
            )
        }
        Column(Modifier.fillMaxSize().padding(start = if (panel != null) 24.dp else 0.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(end = TvDims.OverscanH, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(Modifier.weight(1f)) {
                    Text("Browse", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = Color.White)
                    val count = NumberFormat.getIntegerInstance().format(total)
                    Text((listOf(if (total == 1) "1 title" else "$count titles") + facets.summary).joinToString(" · "),
                        fontSize = 13.sp, color = Color(0xFFB9B9B9), maxLines = 1)
                }
                val set = facets.summary.size
                TvHeaderButton(if (panel != null) "Hide Filters" else if (set == 0) "Filters" else "Filters ($set)",
                    { if (panel != null) close() else panel = TvFilterPage.Filters }, filterButton)
                TvHeaderButton("Sort: ${sort.label}", { panel = TvFilterPage.Sort }, sortButton)
            }
            if (items.isEmpty()) {
                TvMessage(if (loading) "Loading…" else "Nothing matches these filters.")
                return@Column
            }
            // FIXED, not Adaptive: six across fits 1080p at PosterWidth, four beside the panel.
            val columns = if (panel != null) 4 else TV_PAGE_COLUMNS
            LazyVerticalGrid(
                columns = GridCells.Fixed(columns),
                state = gridState,
                contentPadding = PaddingValues(
                    start = 6.dp, end = TvDims.OverscanH, top = 12.dp, bottom = TvDims.OverscanV * 2),
                horizontalArrangement = Arrangement.spacedBy(TvDims.PosterSpacing),
                verticalArrangement = Arrangement.spacedBy(24.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                val unique = items.uniqueBy { it.archiveID }
                itemsIndexed(unique, key = { _, it -> it.archiveID }) { index, item ->
                    TvPosterTile(
                        item = item,
                        onClick = { nav.openItem(item.archiveID, item.seriesID, item.contentType) },
                        focusRequester = if (index == 0) firstTile else null,
                        exitUpTo = if (index < columns) filterButton else null,
                        // No exitLeftTo: Compose's own search crosses a vertical grid's
                        // first column to the nearest panel row or rail item (§3.4).
                        onFocused = { if (index >= unique.size - 12) scope.launch { loadMore() } },
                    )
                }
            }
        }
    }
}
