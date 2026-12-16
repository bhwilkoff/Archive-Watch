package app.archivewatch.android.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SearchBar
import androidx.compose.material3.SearchBarDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.CatalogFacetsSaver
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.ui.BackdropImage
import app.archivewatch.android.ui.uniqueBy
import app.archivewatch.android.ui.EmptyState
import app.archivewatch.android.ui.FilterBar
import app.archivewatch.android.ui.FilterSheet
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.titleCount
import app.archivewatch.android.ui.PosterTile
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.accentColor
import kotlinx.coroutines.delay

/** Full-text search over the catalog's FTS5 index (contract §5 `search`). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SearchScreen(container: AppContainer, nav: Nav) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    var query by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf<List<CatalogItem>>(emptyList()) }
    var total by remember { mutableIntStateOf(0) }
    // What `results` answers, so the page never says "nothing" before it has looked.
    var answered by remember { mutableStateOf<String?>(null) }
    var facets by rememberSaveable(stateSaver = CatalogFacetsSaver) { mutableStateOf(CatalogFacets()) }
    var sheetOpen by rememberSaveable { mutableStateOf(false) }
    val focusManager = androidx.compose.ui.platform.LocalFocusManager.current

    // ~180 ms debounce while typing, re-run on a filter or a DB swap. One
    // letter is never searched.
    LaunchedEffect(query, facets, dbVersion) {
        if (query.trim().length < 2) {
            results = emptyList()
            total = 0
            answered = null
            facets = CatalogFacets()     // filters hold while a search is typed, and go with it
            return@LaunchedEffect
        }
        if (answered != query) delay(180)
        val db = container.catalog.awaitDb()
        total = db.searchCount(query, facets)
        results = db.search(query, facets)
        answered = query
    }

    // Films and shows first, episodes after (iOS-DESIGN §4.2b).
    val episodeItems = results.filter { it.isEpisode }
    val films = results.filter { !it.isEpisode }

    if (sheetOpen) FilterSheet(
        facets = facets, onFacets = { facets = it }, total = total,
        options = { container.catalog.awaitDb().facetOptions(it, facets, matching = query) },
        onDismiss = { sheetOpen = false },
    )

    Surface(color = MaterialTheme.colorScheme.background, modifier = Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            // M3 SearchBar (docked; results render live below rather than in the
            // expand overlay). The top-level SearchBar applies its own status-bar
            // inset, so no magic top padding.
            SearchBar(
                inputField = {
                    SearchBarDefaults.InputField(
                        query = query,
                        onQueryChange = { query = it },
                        onSearch = {},
                        expanded = false,
                        onExpandedChange = {},
                        leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
                        trailingIcon = {
                            if (query.isNotEmpty()) {
                                IconButton(onClick = { query = "" }) {
                                    Icon(Icons.Default.Close, contentDescription = "Clear search")
                                }
                            }
                        },
                        placeholder = { Text("Search films, people, genres…") },
                    )
                },
                expanded = false,
                onExpandedChange = {},
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
            ) {}
            val searching = query.trim().length >= 2
            if (searching && (results.isNotEmpty() || !facets.isEmpty)) {
                // Let go of the field, or the keyboard returns when the sheet closes.
                FilterBar(facets, { facets = it }, { focusManager.clearFocus(); sheetOpen = true })
                Text(
                    titleCount(total),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                )
            }
            when {
                // A quiet glyph (tvOS-DESIGN §3.3b): the placeholder already says
                // what can be searched, and a black page read as a failure.
                !searching -> androidx.compose.foundation.layout.Box(
                    Modifier.fillMaxSize(), contentAlignment = androidx.compose.ui.Alignment.Center) {
                    Icon(Icons.Default.Search, contentDescription = null, modifier = Modifier.size(56.dp),
                         tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f))
                }
                results.isEmpty() && answered != query -> {}
                results.isEmpty() && facets.isEmpty -> EmptyState("No matches for “$query”.")
                results.isEmpty() -> EmptyState("Nothing matches these filters.")
                else -> LazyVerticalGrid(
                    columns = GridCells.Adaptive(minSize = 110.dp),
                    // A new query starts at the top (the grid otherwise keeps
                    // the old first result's KEY on screen as the query grows).
                    state = remember(query, facets) {
                        androidx.compose.foundation.lazy.grid.LazyGridState()
                    },
                    contentPadding = PaddingValues(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    if (films.isNotEmpty() && episodeItems.isNotEmpty()) {
                        item(span = { GridItemSpan(maxLineSpan) }) {
                            Text("Films & Shows", style = MaterialTheme.typography.titleMedium)
                        }
                    }
                    items(films.uniqueBy { it.archiveID }, key = { it.archiveID }) { item ->
                        PosterTile(item, onClick = {
                            nav.openItem(item.archiveID, item.seriesID, item.contentType)
                        })
                    }
                    if (episodeItems.isNotEmpty()) {
                        item(span = { GridItemSpan(maxLineSpan) }) {
                            Text("Episodes", style = MaterialTheme.typography.titleMedium)
                        }
                        items(episodeItems.uniqueBy { it.archiveID }, span = { GridItemSpan(maxLineSpan) },
                              key = { "ep-" + it.archiveID }) { ep ->
                            // Tapping opens the episode's OWN Detail (play/favorite/share/clip).
                            EpisodeItemRow(ep) { nav.openItem(ep.archiveID, ep.seriesID, ep.contentType) }
                        }
                    }
                }
            }
        }
    }
}

/** One episode search result: 16:9 still + episode title + "Series · S1·E2".
 *  Tapping opens the episode's own Detail (play/favorite/share/clip), Decision 045. */
@Composable
private fun EpisodeItemRow(item: CatalogItem, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // Catalog art is 2:3 (both designed posters and our frame covers, which
        // frame_cover.py crops to a poster aspect), so a 16:9 thumb cropped the
        // poster to a sliver. Match the art's own shape instead.
        BackdropImage(
            url = item.posterURL ?: item.backdropURL,
            contentDescription = item.title,
            accent = item.accentColor,
            modifier = Modifier
                .size(width = 48.dp, height = 72.dp)
                .clip(RoundedCornerShape(6.dp)),
        )
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(
                item.title,
                style = MaterialTheme.typography.bodyLarge,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                listOfNotNull(item.seriesTitle, item.episodeNumberLabel).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}
