package app.archivewatch.android.data

/** One filter a grid can be narrowed by (Apple `CatalogFacet`). */
enum class CatalogFacet(val label: String) {
    TYPE("Type"), GENRE("Genre"), DECADE("Decade"), LENGTH("Length"), THEME("Theme"), STUDIO("Studio");

    /** What a stored value is called on screen: one table for every surface. */
    fun title(value: String): String = when (this) {
        TYPE -> when (value) {
            "feature-film" -> "Films"
            "tv-series" -> "TV Shows"
            "silent-film" -> "Silent"
            "short-film" -> "Shorts"
            "animation" -> "Animation"
            "documentary" -> "Documentary"
            "newsreel" -> "Newsreels"
            "ephemeral" -> "Ephemera"
            else -> value.replaceFirstChar { it.uppercase() }
        }
        DECADE -> "${value}s"
        LENGTH -> RuntimeBand.entries.firstOrNull { it.name == value }?.label ?: value
        THEME -> if (value.startsWith("world war ")) "World War " + value.drop(10).uppercase()
            else value.split(" ").joinToString(" ") { if (it in UPPER) it.uppercase() else it }
                .replaceFirstChar { it.uppercase() }
        GENRE -> value.replaceFirstChar { it.uppercase() }
        STUDIO -> value
    }

    private companion object {
        val UPPER = setOf("i", "ii", "iii", "usa", "wwii", "wwi", "fbi", "nasa")
    }
}

/** One choice in a filter list, with how many titles choosing it would show. */
data class FacetOption(val value: String, val count: Int)

/** What a person has narrowed a grid to. Every facet combines with every other. */
data class CatalogFacets(
    val contentType: String? = null,
    val genre: String? = null,
    val decade: Int? = null,
    val runtime: RuntimeBand? = null,
    val keyword: String? = null,
    val studio: String? = null,
) {
    val isEmpty: Boolean get() = this == CatalogFacets()

    operator fun get(facet: CatalogFacet): String? = when (facet) {
        CatalogFacet.TYPE -> contentType
        CatalogFacet.GENRE -> genre
        CatalogFacet.DECADE -> decade?.toString()
        CatalogFacet.LENGTH -> runtime?.name
        CatalogFacet.THEME -> keyword
        CatalogFacet.STUDIO -> studio
    }

    fun with(facet: CatalogFacet, value: String?): CatalogFacets = when (facet) {
        // A series card has no length, theme or studio of its own.
        CatalogFacet.TYPE -> if (value == "tv-series") CatalogFacets(value, genre, decade)
            else copy(contentType = value)
        CatalogFacet.GENRE -> copy(genre = value)
        CatalogFacet.DECADE -> copy(decade = value?.toIntOrNull())
        CatalogFacet.LENGTH -> copy(runtime = RuntimeBand.entries.firstOrNull { it.name == value })
        CatalogFacet.THEME -> copy(keyword = value)
        CatalogFacet.STUDIO -> copy(studio = value)
    }

    /** The set values in facet order: "Drama", "1940s". */
    val summary: List<String>
        get() = CatalogFacet.entries.mapNotNull { f -> this[f]?.let(f::title) }

    /**
     * The WHERE for these facets over `items i`, and its binds. A grid, its
     * count and the counts in its filter lists all use this one clause.
     *
     * Documentary is a SUBJECT, so it resolves by genre (8 items were ever
     * typed `documentary`, over a thousand carry the genre). It is a condition
     * of its own, never a default for `genre`: as one, Documentary + Drama
     * dropped Documentary and returned every drama.
     *
     * [searching] widens "no type chosen" from films to everything findable,
     * and TV Shows from series cards to their specials and episodes too.
     */
    fun where(searching: Boolean = false): Pair<String, List<Any?>> {
        val sql = mutableListOf<String>()
        val binds = mutableListOf<Any?>()
        when (contentType) {
            "tv-series" -> sql += if (searching) "i.contentType IN ('tv-series','tv-special','tv-episode')"
                else "i.contentType = 'tv-series'"
            "tv-special" -> sql += "i.contentType = 'tv-special'"
            else -> {
                // TV never appears in Movies: no series card, special or episode.
                if (!searching || (contentType != null && contentType != "documentary")) {
                    sql += "i.contentType NOT IN ('tv-series','tv-special','tv-episode')"
                }
                if (contentType == "documentary") {
                    sql += HAS_GENRE; binds += "Documentary"
                    sql += "i.contentType != 'animation'"
                } else if (contentType != null) {
                    sql += "i.contentType = ?"; binds += contentType
                }
                if (contentType != "commercial") sql += "i.contentType != 'commercial'"
            }
        }
        if (decade != null) { sql += "i.decade = ?"; binds += decade }
        if (runtime != null) sql += runtime.sql
        if (genre != null) { sql += HAS_GENRE; binds += genre }
        if (keyword != null) {
            sql += "i.archiveID IN (SELECT archiveID FROM item_keywords WHERE keyword = ?)"; binds += keyword
        }
        if (studio != null) {
            sql += "i.archiveID IN (SELECT archiveID FROM item_studios WHERE studio = ?)"; binds += studio
        }
        return sql.joinToString(" AND ") to binds
    }

    companion object {
        private const val HAS_GENRE = "i.archiveID IN (SELECT archiveID FROM item_genres WHERE genre = ?)"

        /** The Type choices, in the order every platform lists them. */
        val TYPES = listOf("feature-film", "tv-series", "silent-film", "short-film", "animation",
            "documentary", "newsreel", "ephemeral")

        /**
         * The AND clause for the categories hidden in Settings. Television takes
         * its specials and episodes with it. Documentary is a subject, found by
         * genre, so it is hidden by genre: by type alone the switch hid 12
         * titles of about 1,900.
         */
        fun hiddenSQL(hidden: Set<String>): String {
            if (hidden.isEmpty()) return ""
            val types = if ("tv-series" in hidden) hidden + setOf("tv-special", "tv-episode") else hidden
            val list = types.joinToString(",") { "'${it.replace("'", "")}'" }
            return " AND i.contentType NOT IN ($list)" + if ("documentary" !in hidden) "" else
                " AND (i.contentType IN ('animation','tv-series','tv-special','tv-episode') OR " +
                    "i.archiveID NOT IN (SELECT archiveID FROM item_genres WHERE genre = 'Documentary'))"
        }

        /** The choices for a joined facet, most titles first. [gate] is the app-wide AND clauses. */
        fun groupedSQL(facet: CatalogFacet, where: String, gate: String): String {
            val (table, column) = when (facet) {
                CatalogFacet.GENRE -> "item_genres" to "genre"
                CatalogFacet.THEME -> "item_keywords" to "keyword"
                else -> "item_studios" to "studio"
            }
            return "SELECT x.$column, COUNT(DISTINCT x.archiveID) c FROM $table x " +
                "JOIN items i ON i.archiveID = x.archiveID WHERE $where$gate " +
                "GROUP BY x.$column ORDER BY c DESC, x.$column LIMIT 40"
        }
    }
}
