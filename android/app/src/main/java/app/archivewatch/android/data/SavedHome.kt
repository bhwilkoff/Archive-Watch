package app.archivewatch.android.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.util.Locale

/**
 * The Home for the NEXT launch, built behind this one (ANDROID-DESIGN §4.1d).
 *
 * Working Home out takes a Google TV about four seconds, and it was done from nothing
 * every time the app opened, over "Loading the archive…". The last one is drawn at once
 * instead and stays for the visit: a page is never swapped in front of the viewer.
 */
@Serializable
data class SavedHome(
    /** What it was chosen under: the settings, and whether the whole catalog was there. */
    val chosenFor: String,
    /** The newest public-domain class. A Home from last year is not shown on January 1. */
    val publicDomainYear: Int,
    val catalogStamp: Long,
    val hero: List<CatalogItem>,
    /** Tonight's film for the days ahead, so a launch tomorrow leads with tomorrow's. */
    val tonight: Map<String, CatalogItem>,
    val rows: List<Row>,
    val categories: List<FeaturedCategory>,
    val decades: List<Decade>,
) {
    @Serializable data class Row(val id: String, val title: String, val items: List<CatalogItem>)
    @Serializable data class Decade(val decade: Int, val count: Int)

    companion object {
        private fun file(context: Context) = File(context.filesDir, "home.next.json")

        fun day(ms: Long = System.currentTimeMillis()): String =
            java.text.SimpleDateFormat("yyyy-MM-dd", Locale.US).format(java.util.Date(ms))

        suspend fun read(context: Context, json: Json): SavedHome? = withContext(Dispatchers.IO) {
            runCatching { json.decodeFromString(serializer(), file(context).readText()) }.getOrNull()
        }

        suspend fun write(context: Context, json: Json, home: SavedHome) = withContext(Dispatchers.IO) {
            runCatching {
                val part = File(context.filesDir, "home.next.part")
                part.writeText(json.encodeToString(serializer(), home))
                part.renameTo(file(context))
            }
            Unit
        }

        // The cards of Continue Watching, so it stands in its place from the first
        // frame and does not push the page down when the catalog opens. WHICH films
        // and how far in are read live; only their cards are kept here.
        private fun cards(context: Context) = File(context.filesDir, "home.continue.json")
        private val cardMap = kotlinx.serialization.builtins.MapSerializer(
            kotlinx.serialization.serializer<String>(), CatalogItem.serializer())

        suspend fun readCards(context: Context, json: Json): Map<String, CatalogItem> = withContext(Dispatchers.IO) {
            runCatching { json.decodeFromString(cardMap, cards(context).readText()) }.getOrDefault(emptyMap())
        }

        suspend fun writeCards(context: Context, json: Json, map: Map<String, CatalogItem>) = withContext(Dispatchers.IO) {
            runCatching { cards(context).writeText(json.encodeToString(cardMap, map)) }
            Unit
        }
    }
}
