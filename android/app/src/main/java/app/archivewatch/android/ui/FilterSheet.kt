package app.archivewatch.android.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.InputChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.archivewatch.android.data.BrowseSort
import app.archivewatch.android.data.CatalogFacet
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.FacetOption
import app.archivewatch.android.ui.tv.LocalIsTelevision
import app.archivewatch.android.ui.tv.tvRing
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.NumberFormat

fun titleCount(n: Int): String =
    if (n == 1) "1 title" else "${NumberFormat.getIntegerInstance().format(n)} titles"

/**
 * The row above a filterable grid (ANDROID-DESIGN §4.2): Filters opens the
 * sheet, Sort its menu, and everything that is set stands beside them as a chip
 * that removes itself.
 */
@Composable
fun FilterBar(
    facets: CatalogFacets, onFacets: (CatalogFacets) -> Unit, onOpen: () -> Unit,
    /** Null where the order is the page's own (Search ranks by the match). */
    sort: BrowseSort? = null, onSort: (BrowseSort) -> Unit = {},
) {
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        FilterChip(
            selected = !facets.isEmpty, onClick = onOpen, label = { Text("Filters") },
            leadingIcon = { Icon(Icons.Filled.Tune, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurface) },
        )
        if (sort != null) SortMenu(sort, onSort)
        CatalogFacet.entries.forEach { facet ->
            facets[facet]?.let { value ->
                val name = facet.title(value)
                InputChip(
                    selected = false, onClick = { onFacets(facets.with(facet, null)) }, label = { Text(name) },
                    trailingIcon = { Icon(Icons.Filled.Close, "Remove $name", Modifier.size(18.dp)) },
                )
            }
        }
    }
}

/** A button's icon and word, with Material's own gap between them. */
@Composable
fun IconLabel(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Icon(icon, null, Modifier.size(androidx.compose.material3.ButtonDefaults.IconSize))
    androidx.compose.foundation.layout.Spacer(Modifier.size(androidx.compose.material3.ButtonDefaults.IconSpacing))
    Text(text, maxLines = 1)
}

/** The one sort control: it names the order, and opens the others. */
@Composable
fun SortMenu(selected: BrowseSort, onSelect: (BrowseSort) -> Unit) =
    ChoiceChip("Sort: ${selected.label}", BrowseSort.entries, selected, { it.label }, onSelect)

/** A chip that opens a menu of choices, anchored to itself. */
@Composable
fun <T> ChoiceChip(label: String, choices: List<T>, selected: T, name: (T) -> String, onSelect: (T) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        FilterChip(
            selected = false, onClick = { open = true }, label = { Text(label) },
            trailingIcon = { Icon(Icons.Filled.ArrowDropDown, null, Modifier.size(18.dp)) },
        )
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            choices.forEach { c ->
                DropdownMenuItem(
                    text = { Text(name(c)) }, onClick = { onSelect(c); open = false },
                    trailingIcon = { if (c == selected) Icon(Icons.Filled.Check, "Selected") },
                )
            }
        }
    }
}

/**
 * The filters, in a sheet of their own (ANDROID-DESIGN §4.2). A facet opens its
 * list in place; every list offers only the values that give results under the
 * other filters, with the count. The grid changes behind the sheet at once.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FilterSheet(
    facets: CatalogFacets, onFacets: (CatalogFacets) -> Unit, total: Int,
    options: suspend (CatalogFacet) -> List<FacetOption>, onDismiss: () -> Unit,
) {
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    var open by remember { mutableStateOf<CatalogFacet?>(null) }
    var values by remember { mutableStateOf<List<FacetOption>?>(null) }
    LaunchedEffect(open) { values = open?.let { options(it) } }

    // On a TV the first row takes focus; left alone it falls on the last button.
    val first = remember { FocusRequester() }
    val television = LocalIsTelevision.current
    LaunchedEffect(open, values != null) {
        if (television) repeat(10) {
            delay(50)
            if (runCatching { first.requestFocus() }.isSuccess) return@LaunchedEffect
        }
    }

    AppSheet(onDismissRequest = onDismiss, sheetState = sheet) {
        BackHandler(open != null) { open = null }
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically) {
            if (open != null) IconButton(onClick = { open = null }, modifier = Modifier.tvRing(CircleShape)) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back to filters")
            }
            Text(open?.label ?: "Filters", style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.weight(1f).padding(start = if (open == null) 16.dp else 4.dp))
            if (open == null && !facets.isEmpty) {
                TextButton(onClick = { onFacets(CatalogFacets()) }, modifier = Modifier.tvRing(CircleShape)) {
                    Text("Clear all")
                }
            }
        }
        val facet = open
        LazyColumn(Modifier.weight(1f, fill = false)) {
            if (facet == null) {
                // A series card has no length, theme or studio of its own.
                val shown = if (facets.contentType == "tv-series")
                    listOf(CatalogFacet.TYPE, CatalogFacet.GENRE, CatalogFacet.DECADE) else CatalogFacet.entries
                items(shown, key = { it.name }) { f ->
                    val value = facets[f]?.let(f::title)
                    val start = if (f == shown.first()) Modifier.focusRequester(first) else Modifier
                    SheetRow(start.tvRing().clickable { values = null; open = f }) {
                        Text(f.label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                        Text(value ?: "Any", style = MaterialTheme.typography.bodyLarge,
                            fontWeight = if (value == null) null else FontWeight.Bold,
                            color = if (value == null) MaterialTheme.colorScheme.onSurfaceVariant
                                else MaterialTheme.colorScheme.onSurface)
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null,
                            tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            } else {
                val chosen = facets[facet]
                val pick = { v: String? -> onFacets(facets.with(facet, v)); open = null }
                item(key = "any") { ValueRow("Any", null, chosen == null, Modifier.focusRequester(first)) { pick(null) } }
                items(values.orEmpty(), key = { it.value }) { o ->
                    ValueRow(facet.title(o.value), o.count, o.value == chosen) { pick(o.value) }
                }
            }
        }
        if (facet == null) Button(
            onClick = { scope.launch { sheet.hide(); onDismiss() } },
            modifier = Modifier.fillMaxWidth().padding(16.dp).tvRing(CircleShape),
        ) { Text("Show ${titleCount(total)}") }
    }
}

@Composable
private fun ValueRow(label: String, count: Int?, on: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) =
    SheetRow(modifier.tvRing().selectable(selected = on, onClick = onClick)) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge,
            fontWeight = if (on) FontWeight.Bold else null)
        if (count != null) Text(NumberFormat.getIntegerInstance().format(count),
            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Box(Modifier.size(24.dp)) {
            if (on) Icon(Icons.Filled.Check, null, tint = MaterialTheme.colorScheme.primary)
        }
    }

@Composable
private fun SheetRow(modifier: Modifier, content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) =
    Row(
        modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically, content = content,
    )
