package app.archivewatch.android.data

import androidx.compose.runtime.saveable.listSaver

/** Filters survive rotation and process death, on the phone and the television. */
val CatalogFacetsSaver = listSaver<CatalogFacets, String>(
    save = { f -> CatalogFacet.entries.map { f[it].orEmpty() } },
    restore = { saved ->
        CatalogFacet.entries.foldIndexed(CatalogFacets()) { i, f, facet ->
            f.with(facet, saved[i].ifEmpty { null })
        }
    },
)
