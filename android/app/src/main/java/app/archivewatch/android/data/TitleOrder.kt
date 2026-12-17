package app.archivewatch.android.data

/** Where a title stands in A to Z, for a list in memory: the rule of
 *  `CatalogDatabase.TITLE_ORDER`, and of the Apple apps' `TitleOrder`. */
object TitleOrder {
    private const val MARKS = " \"'“”‘’«»([¡¿.…,#!*-"

    fun key(title: String): String {
        val t = title.trimStart { it in MARKS }
        for (article in listOf("the ", "an ", "a ")) {
            if (t.startsWith(article, ignoreCase = true)) {
                val rest = t.drop(article.length).trimStart { it in MARKS }
                if (rest.isNotEmpty()) return rest
            }
        }
        return t
    }

    private fun tail(key: String): Boolean {
        val c = key.take(1).let { java.text.Normalizer.normalize(it, java.text.Normalizer.Form.NFD) }.firstOrNull()
        return c == null || (c !in 'a'..'z' && c !in 'A'..'Z')
    }

    fun <T> sorted(list: List<T>, descending: Boolean = false, title: (T) -> String): List<T> {
        val by = java.text.Collator.getInstance().apply { strength = java.text.Collator.SECONDARY }
        val order = Comparator<Pair<T, String>> { a, b -> by.compare(a.second, b.second) }
        return list.map { it to key(title(it)) }
            .sortedWith(compareBy<Pair<T, String>> { tail(it.second) }.then(if (descending) order.reversed() else order))
            .map { it.first }
    }
}
