package app.archivewatch.android.ui.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.CatalogFacet
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.CatalogFacetsSaver
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.uniqueBy
import app.archivewatch.android.ui.kindLabel
import app.archivewatch.android.ui.Route
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * TV Search (docs/TV-DESIGN.md §3.6 — "text entry is the last resort").
 *
 * An on-screen keyboard driven by a D-pad is genuinely slow, so this surface is
 * built so the keyboard is OPTIONAL:
 *
 *  - a focusable letter grid on the left for when the viewer does know the name
 *  - and, when the query is empty, **browse doors** on the right — decades and
 *    themes — so a viewer can find something without ever typing a character.
 *
 * That second half is the §3.6 requirement and the §1.5 guardrail: dropping it
 * would make Search a dead end for anyone unwilling to spell a title with a
 * remote.
 */
// Seven rows must fit 540 dp with the field above them: at 58 the last row,
// SPACE and DEL, was squashed to a sliver.
private val KeySize = 50.dp
private val KeyGap = 6.dp
private val KeyboardWidth = KeySize * 6 + KeyGap * 5

private val KEY_ROWS = listOf(
    "ABCDEF",
    "GHIJKL",
    "MNOPQR",
    "STUVWX",
    "YZ0123",
    "456789",
)

@Composable
fun TvSearchScreen(container: AppContainer, nav: Nav) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    var query by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf<List<CatalogItem>>(emptyList()) }
    var total by remember { mutableIntStateOf(0) }
    // What `results` answers: "No titles match" is never said before looking.
    var answered by remember { mutableStateOf<String?>(null) }
    // The same filters as Browse (§4.6g), applied by the search itself.
    var facets by rememberSaveable(stateSaver = CatalogFacetsSaver) { mutableStateOf(CatalogFacets()) }
    var panel by remember { mutableStateOf(false) }
    val filterButton = remember { FocusRequester() }
    val scope = rememberCoroutineScope()
    var decades by remember { mutableStateOf<List<Pair<Int, Int>>>(emptyList()) }
    var keywords by remember { mutableStateOf<List<String>>(emptyList()) }

    val firstKey = remember { FocusRequester() }

    LaunchedEffect(dbVersion) {
        val db = container.catalog.awaitDb()
        decades = db.decadeCounts()
        keywords = db.topKeywords(limit = 18)
    }

    // Same 180ms debounce as the phone screen, re-run on a filter or a DB swap.
    LaunchedEffect(query, facets, dbVersion) {
        if (query.trim().length < 2) {
            results = emptyList()
            total = 0
            answered = null
            facets = CatalogFacets()
            return@LaunchedEffect
        }
        if (answered != query) delay(180)
        val db = container.catalog.awaitDb()
        total = db.searchCount(query, facets)
        results = db.search(query, facets)
        answered = query
    }

    ClaimInitialFocus(firstKey)

    Row(Modifier.fillMaxSize()) {
        // ---- left: the optional keyboard, or the filters in its place ---
        if (panel) Column(Modifier.padding(start = TvDims.OverscanH, top = TvDims.OverscanV, end = 24.dp)) {
            TvFilterPanel(
                facets = facets, onFacets = { facets = it },
                options = { container.catalog.awaitDb().facetOptions(it, facets, matching = query) },
                onClose = { panel = false; scope.launch { filterButton.claim() } },
            )
        } else Column(
            Modifier
                .fillMaxHeight()
                .padding(start = TvDims.OverscanH, top = TvDims.OverscanV, end = 20.dp)
                // Sized FROM the keys: a fixed 430 dp left 362 dp inside the
                // overscan margin for six 58 dp keys that need 388, so F, L,
                // R, X, 3 and 9 sat half under the results panel (Android loop,
                // 2026-09-29).
                .width(KeyboardWidth),
        ) {
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(64.dp)
                    .background(Color(0xFF161616), RoundedCornerShape(10.dp))
                    .padding(horizontal = 18.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Text(
                    query.ifEmpty { "Search titles" },
                    fontSize = TvType.Body,
                    color = if (query.isEmpty()) Color(0xFF777777) else Color.White,
                )
            }

            Column(Modifier.padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(KeyGap)) {
                KEY_ROWS.forEachIndexed { rowIndex, row ->
                    Row(horizontalArrangement = Arrangement.spacedBy(KeyGap)) {
                        row.forEachIndexed { colIndex, ch ->
                            TvKeyCap(
                                label = ch.toString(),
                                focusRequester = if (rowIndex == 0 && colIndex == 0) firstKey else null,
                                // §3.4 — the leftmost key column is the door back
                                // to the nav rail.
                                exitLeft = colIndex == 0,
                            ) { query += ch }
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(KeyGap)) {
                    TvKeyCap(label = "SPACE", wide = true, exitLeft = true) { query += " " }
                    TvKeyCap(label = "DEL", wide = true) { query = query.dropLast(1) }
                }
            }
        }

        // ---- right: results, or the no-typing doors ---------------------
        Box(Modifier.fillMaxSize()) {
            if (query.trim().length < 2) {
                TvSearchDoors(decades, keywords, nav)
            } else if (results.isEmpty() && facets.isEmpty) {
                // Not a dead end: say so, then offer the doors (the Roku empty
                // state — a viewer who typed a miss is one press from a shelf).
                if (answered == query) Column(Modifier.fillMaxSize()) {
                    // A plain line, not TvMessage: that one fills the whole box
                    // to centre itself and left the doors with zero height.
                    Text(
                        "No titles match “$query”.",
                        fontSize = TvType.Body,
                        color = Color(0xFFB0B0B0),
                        modifier = Modifier.padding(top = TvDims.OverscanV, bottom = 12.dp),
                    )
                    TvSearchDoors(decades, keywords, nav)
                }
            } else {
                Column(Modifier.fillMaxSize()) {
                    Row(
                        Modifier.fillMaxWidth().padding(top = TvDims.OverscanV, end = TvDims.OverscanH, bottom = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            (listOf(app.archivewatch.android.ui.titleCount(total)) + facets.summary).joinToString(" · "),
                            fontSize = TvType.Body, color = Color(0xFFB0B0B0), maxLines = 1,
                            modifier = Modifier.weight(1f),
                        )
                        val set = facets.summary.size
                        TvActionPill(if (panel) "Hide Filters" else if (set == 0) "Filters" else "Filters ($set)",
                            { panel = !panel }, filterButton)
                    }
                    if (results.isEmpty() && answered == query) TvMessage("Nothing matches these filters.")
                    // A new query starts at the top. The grid anchors on the
                    // first visible KEY, so typing "noi" -> "noir" kept the old
                    // first result at the top and hid four new ones above it.
                    val resultsState = remember(query, facets) {
                        androidx.compose.foundation.lazy.grid.LazyGridState()
                    }
                    LazyVerticalGrid(
                        // Adaptive, not four fixed: four columns beside the
                        // keyboard squeezed each tile to ~80 dp and broke titles
                        // inside words ("Dishonor / ed Lady").
                        columns = GridCells.Adaptive(100.dp),
                        state = resultsState,
                        contentPadding = PaddingValues(
                            // Room for the first row to lift and show its ring.
                            start = 6.dp, top = 12.dp,
                            end = TvDims.OverscanH,
                            bottom = TvDims.OverscanV * 2,
                        ),
                        horizontalArrangement = Arrangement.spacedBy(TvDims.PosterSpacing),
                        verticalArrangement = Arrangement.spacedBy(22.dp),
                    ) {
                        items(results.uniqueBy { it.archiveID }, key = { it.archiveID }) { item ->
                            TvPosterTile(
                                item = item,
                                onClick = {
                                    nav.openItem(item.archiveID, item.seriesID, item.contentType)
                                },
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * §3.6 / §1.5 — the reason Search is not a keyboard-only dead end. Decades and
 * themes are reachable in two presses and land in the same filtered grid Browse
 * uses, so "find me something" never requires spelling anything.
 */
@Composable
private fun TvSearchDoors(
    decades: List<Pair<Int, Int>>,
    keywords: List<String>,
    nav: Nav,
) {
    LazyColumn(
        contentPadding = PaddingValues(
            top = TvDims.OverscanV,
            end = TvDims.OverscanH,
            bottom = TvDims.OverscanV * 2,
        ),
    ) {
        item(key = "hint") {
            Text(
                "Or browse without typing",
                fontSize = TvType.Heading,
                fontWeight = FontWeight.SemiBold,
                color = Color.White,
                modifier = Modifier.padding(bottom = 6.dp),
            )
        }
        item(key = "decades-label") {
            Text(
                "By decade",
                fontSize = TvType.Label,
                color = Color(0xFF9A9A9A),
                modifier = Modifier.padding(top = 14.dp, bottom = 10.dp),
            )
        }
        item(key = "decades") {
            TvChipFlow(
                labels = decades.filter { it.second >= 30 }.map { "${it.first}s" },
                onSelect = { label ->
                    label.dropLast(1).toIntOrNull()?.let {
                        nav.push(Route.Filtered(title = label, decade = it))
                    }
                },
            )
        }
        if (keywords.isNotEmpty()) {
            item(key = "themes-label") {
                Text(
                    "By theme",
                    fontSize = TvType.Label,
                    color = Color(0xFF9A9A9A),
                    modifier = Modifier.padding(top = 24.dp, bottom = 10.dp),
                )
            }
            item(key = "themes") {
                TvChipFlow(
                    labels = keywords.map(CatalogFacet.THEME::title),
                    onSelect = { label ->
                        keywords.firstOrNull { CatalogFacet.THEME.title(it) == label }
                            ?.let { nav.push(Route.Filtered(title = label, keyword = it)) }
                    },
                )
            }
        }
    }
}

/**
 * A wrapping run of focusable chips.
 *
 * FlowRow, NOT a manual `chunked(n)`: a fixed chunk size does not know the
 * panel width, and on the emulator it pushed the third decade chip off the
 * right edge — clipped content that the D-pad could still focus, which is
 * exactly the §3.3 "focused element off-screen" bug.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TvChipFlow(labels: List<String>, onSelect: (String) -> Unit) {
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        labels.forEach { label ->
            Box(
                Modifier
                    .tvFocusable(
                        onClick = { onSelect(label) },
                        shape = RoundedCornerShape(22.dp),
                        scaleWhenFocused = 1.04f,
                    )
                    .background(Color(0xFF1C1C1C), RoundedCornerShape(22.dp))
                    .padding(horizontal = 22.dp, vertical = 12.dp),
            ) {
                Text(label, fontSize = TvType.Label, color = Color.White, maxLines = 1)
            }
        }
    }
}

@Composable
private fun TvKeyCap(
    label: String,
    wide: Boolean = false,
    exitLeft: Boolean = false,
    focusRequester: FocusRequester? = null,
    onPress: () -> Unit,
) {
    val railFocus = LocalTvRailFocus.current
    Box(
        Modifier
            .tvFocusable(
                onClick = onPress,
                focusRequester = focusRequester,
                shape = RoundedCornerShape(8.dp),
                scaleWhenFocused = 1.10f,
                exitLeftTo = if (exitLeft) railFocus else null,
            )
            .then(if (wide) Modifier.size((KeyboardWidth - KeyGap) / 2, KeySize) else Modifier.size(KeySize))
            .background(Color(0xFF232323), RoundedCornerShape(8.dp)),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            fontSize = if (wide) TvType.Body else TvType.Heading,
            fontWeight = FontWeight.Medium,
            color = Color.White,
        )
    }
}
