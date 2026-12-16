package app.archivewatch.android.ui.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.archivewatch.android.data.BrowseSort
import app.archivewatch.android.data.CatalogFacet
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.FacetOption
import java.text.NumberFormat

val TvFilterPanelWidth = 232.dp
private val RowShape = RoundedCornerShape(10.dp)
private val Quiet = Color(0xFFB9B9B9)

/** What the panel is showing: its own list, or one list of values. */
sealed interface TvFilterPage {
    data object Filters : TvFilterPage
    data object Sort : TvFilterPage
    data class Values(val facet: CatalogFacet) : TvFilterPage
}

/**
 * Filters beside the films (TV-DESIGN §4.6g; tvOS `FilterPanel`). Each facet
 * shows its value and opens its own list in place; every list offers only the
 * values that give results under the other filters, with the count.
 */
@Composable
fun TvFilterPanel(
    facets: CatalogFacets,
    onFacets: (CatalogFacets) -> Unit,
    sort: BrowseSort,
    onSort: (BrowseSort) -> Unit,
    options: suspend (CatalogFacet) -> List<FacetOption>,
    start: TvFilterPage,
    onClose: () -> Unit,
) {
    var page by remember { mutableStateOf(start) }
    var values by remember { mutableStateOf<List<FacetOption>>(emptyList()) }
    // The facet whose list was just left takes focus back; the first one does on opening.
    var returnTo by remember { mutableStateOf(CatalogFacet.TYPE) }
    val focus = remember { FocusRequester() }
    val listState = rememberLazyListState()
    val rail = LocalTvRailFocus.current

    fun back() {
        (page as? TvFilterPage.Values)?.let { returnTo = it.facet; page = TvFilterPage.Filters } ?: onClose()
    }
    BackHandler(true) { back() }

    LaunchedEffect(page, values) {
        val index = when (val p = page) {
            is TvFilterPage.Values -> values.indexOfFirst { it.value == facets[p.facet] } + 1
            TvFilterPage.Sort -> sort.ordinal
            TvFilterPage.Filters -> facetsFor(facets).indexOf(returnTo).coerceAtLeast(0)
        }
        listState.scrollToItem((index - 3).coerceAtLeast(0))
        focus.claim()
    }

    Column(Modifier.width(TvFilterPanelWidth)) {
        Text(
            when (val p = page) {
                TvFilterPage.Filters -> "Filters"
                TvFilterPage.Sort -> "Sort"
                is TvFilterPage.Values -> p.facet.label
            },
            fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Color.White,
            modifier = Modifier.padding(start = 14.dp, bottom = 10.dp),
        )
        LazyColumn(
            state = listState,
            contentPadding = PaddingValues(start = 4.dp, end = 4.dp, top = 4.dp, bottom = TvDims.OverscanV),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            when (val p = page) {
                TvFilterPage.Filters -> facetRows(
                    facets, if (returnTo in facetsFor(facets)) returnTo else CatalogFacet.TYPE, focus, rail,
                    open = { f ->
                        values = emptyList()
                        page = TvFilterPage.Values(f)
                    },
                    clear = { returnTo = CatalogFacet.TYPE; onFacets(CatalogFacets()) },
                )
                TvFilterPage.Sort -> BrowseSort.entries.forEach { s ->
                    item(key = s.name) {
                        ValueRow(s.label, null, s == sort, if (s == sort) focus else null, rail) {
                            onSort(s); onClose()
                        }
                    }
                }
                is TvFilterPage.Values -> {
                    val chosen = facets[p.facet]
                    val pick = { v: String? ->
                        returnTo = p.facet
                        onFacets(facets.with(p.facet, v))
                        page = TvFilterPage.Filters
                    }
                    item(key = "any") {
                        ValueRow("Any", null, chosen == null, if (chosen == null) focus else null, rail) { pick(null) }
                    }
                    values.forEach { o ->
                        item(key = o.value) {
                            ValueRow(p.facet.title(o.value), o.count, o.value == chosen,
                                if (o.value == chosen) focus else null, rail) { pick(o.value) }
                        }
                    }
                }
            }
        }
    }
    LaunchedEffect(page) { (page as? TvFilterPage.Values)?.let { values = options(it.facet) } }
}

/** A series card has no length, theme or studio, so those are not offered for one. */
private fun facetsFor(facets: CatalogFacets): List<CatalogFacet> =
    if (facets.contentType == "tv-series") listOf(CatalogFacet.TYPE, CatalogFacet.GENRE, CatalogFacet.DECADE)
    else CatalogFacet.entries

private fun LazyListScope.facetRows(
    facets: CatalogFacets, focused: CatalogFacet, focus: FocusRequester, rail: FocusRequester?,
    open: (CatalogFacet) -> Unit, clear: () -> Unit,
) {
    facetsFor(facets).forEach { f ->
        item(key = f.name) {
            val value = facets[f]?.let(f::title)
            PanelRow({ open(f) }, if (f == focused) focus else null, rail) {
                Column(Modifier.weight(1f)) {
                    Text(f.label, fontSize = 12.sp, color = Quiet)
                    Text(value ?: "Any", fontSize = 15.sp, color = Color.White,
                        fontWeight = if (value == null) FontWeight.Normal else FontWeight.Bold,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
    if (!facets.isEmpty) item(key = "clear") {
        PanelRow(clear, null, rail) { Text("Clear all", fontSize = 15.sp, color = Color.White) }
    }
}

@Composable
private fun ValueRow(label: String, count: Int?, on: Boolean, focus: FocusRequester?,
                     rail: FocusRequester?, onClick: () -> Unit) =
    PanelRow(onClick, focus, rail, Modifier.semantics { selected = on }) {
        Box(Modifier.width(24.dp)) {
            if (on) Icon(Icons.Filled.Check, null, Modifier.width(16.dp), tint = Color.White)
        }
        Text(label, fontSize = 15.sp, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis,
            fontWeight = if (on) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
        if (count != null) {
            Text(NumberFormat.getIntegerInstance().format(count), fontSize = 12.sp, color = Quiet,
                modifier = Modifier.padding(start = 8.dp))
        }
    }

@Composable
private fun PanelRow(onClick: () -> Unit, focus: FocusRequester?, rail: FocusRequester?,
                     modifier: Modifier = Modifier,
                     content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) =
    Row(
        modifier
            .fillMaxWidth()
            .tvFocusable(onClick = onClick, focusRequester = focus, shape = RowShape,
                scaleWhenFocused = 1.02f, exitLeftTo = rail)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )

/** A page-header control: the one secondary button (TV-DESIGN §4.5a). */
@Composable
fun TvHeaderButton(label: String, onClick: () -> Unit, focusRequester: FocusRequester? = null) {
    val shape = RoundedCornerShape(24.dp)
    Text(
        label, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = Color.White, maxLines = 1,
        modifier = Modifier
            .tvFocusable(onClick = onClick, focusRequester = focusRequester, shape = shape, scaleWhenFocused = 1.04f)
            .background(Color(0xFF2A2A2A), shape)
            .padding(horizontal = 20.dp, vertical = 9.dp),
    )
}
