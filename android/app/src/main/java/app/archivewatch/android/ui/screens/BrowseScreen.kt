package app.archivewatch.android.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.BrowseSort
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.CatalogFacetsSaver
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.SortMemory
import app.archivewatch.android.ui.EmptyState
import app.archivewatch.android.ui.FilterBar
import app.archivewatch.android.ui.FilterSheet
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.PosterTile
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.titleCount
import app.archivewatch.android.ui.uniqueBy

private const val PAGE_SIZE = 60

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BrowseScreen(container: AppContainer, nav: Nav) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    // A category hidden in Settings leaves the Type list: its count is zero.
    val hiddenCategories by container.settings.hiddenCategories.collectAsState(initial = emptySet())

    var facets by rememberSaveable(stateSaver = CatalogFacetsSaver) { mutableStateOf(CatalogFacets()) }
    var sheetOpen by rememberSaveable { mutableStateOf(false) }
    // Remembered per kind of grid (SortMemory): television keeps its own.
    val context = LocalContext.current
    var filmSort by remember { mutableStateOf(SortMemory.sort(context, SortMemory.BROWSE)) }
    var tvSort by remember { mutableStateOf(SortMemory.sort(context, SortMemory.TV)) }
    val isTV = facets.contentType == "tv-series"
    val sort = if (isTV) tvSort else filmSort
    val onSort: (BrowseSort) -> Unit = {
        if (isTV) tvSort = it else filmSort = it
        SortMemory.remember(context, it, if (isTV) SortMemory.TV else SortMemory.BROWSE)
    }

    var total by remember { mutableIntStateOf(0) }
    var endReached by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(true) }
    val items = remember { mutableStateListOf<CatalogItem>() }
    var specialsCount by remember { mutableIntStateOf(0) }
    // Every tile in the last stretch of the grid asks for the next page, so
    // one request is allowed at a time, and a page asked for under the old
    // filters is dropped when they change underneath it.
    var paging by remember { mutableStateOf(false) }
    var generation by remember { mutableIntStateOf(0) }
    val gridState = rememberLazyGridState()
    // What the rows on screen answer: coming back from a film keeps the place.
    var loadedFor by remember { mutableStateOf<Any?>(null) }

    LaunchedEffect(dbVersion, facets, sort, hiddenCategories) {
        generation += 1
        loading = true
        val db = container.catalog.awaitDb()
        total = db.browseCount(facets)
        specialsCount = if (isTV) db.tvSpecialsCount() else 0
        val page = db.browse(facets, sort, PAGE_SIZE)
        items.clear()
        items.addAll(page)
        endReached = page.size < PAGE_SIZE
        val asked = facets to sort
        if (loadedFor != null && loadedFor != asked) gridState.scrollToItem(0)
        loadedFor = asked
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

    if (sheetOpen) FilterSheet(
        facets = facets, onFacets = { facets = it }, total = total,
        options = { container.catalog.awaitDb().facetOptions(it, facets) },
        onDismiss = { sheetOpen = false },
    )

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Browse", fontWeight = androidx.compose.ui.text.font.FontWeight.Bold) },
                actions = {
                    TextButton(
                        onClick = { nav.push(Route.Collections) },
                        colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.onSurface),
                    ) { Text("Collections") }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
            )
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            FilterBar(facets, { facets = it }, { sheetOpen = true }, sort, onSort)
            Text(
                if (loading && items.isEmpty()) "" else titleCount(total),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
            )

            // Standalone TV specials/episodes not folded into a series: out of
            // the film grids (owner directive 2026-06-18), reachable here.
            if (specialsCount > 0) {
                TextButton(
                    onClick = { nav.push(Route.Filtered(title = "TV Specials", contentType = "tv-special")) },
                    modifier = Modifier.padding(horizontal = 4.dp),
                ) { Text("TV Specials ($specialsCount)") }
            }

            when {
                loading && items.isEmpty() -> app.archivewatch.android.ui.LoadingBox()
                items.isEmpty() -> EmptyState("Nothing matches these filters.")
                else -> LazyVerticalGrid(
                    columns = GridCells.Adaptive(minSize = 110.dp),
                    state = gridState,
                    contentPadding = PaddingValues(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    val unique = items.uniqueBy { it.archiveID }
                    itemsIndexed(unique, key = { _, item -> item.archiveID }) { index, item ->
                        if (index >= unique.size - 12) {
                            LaunchedEffect(items.size) { loadMore() }
                        }
                        PosterTile(item, onClick = {
                            nav.openItem(item.archiveID, item.seriesID, item.contentType)
                        })
                    }
                }
            }
        }
    }
}
