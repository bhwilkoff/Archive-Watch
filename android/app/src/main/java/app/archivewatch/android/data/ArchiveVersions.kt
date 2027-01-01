package app.archivewatch.android.data

import android.content.Context
import androidx.core.content.edit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder

/**
 * Every playable copy of a film on its archive.org item, so the VIEWER can
 * choose (the tvOS ArchiveVersions service, ported — owner 2026-08-17:
 * "providing the user with the ability to select themselves from the
 * different video … available for each title").
 *
 * Fetched ON DEMAND when the picker opens, never at Detail load — the file
 * list is exactly what /metadata returns, so it needs no catalog column and
 * cannot go stale. The choice is stored per-title by file NAME (device-local,
 * deliberately unsynced: the right copy depends on this screen and this
 * network), and the play URL is rebuilt deterministically so honouring a
 * choice never needs the network.
 */
object ArchiveVersions {

    data class Version(
        val name: String,
        val url: String,
        val sizeBytes: Long,
        val format: String,
        val heightPixels: Int?,
        val isDerivative: Boolean,
        // The file's own name, shown ONLY when the facts above do not tell two
        // copies apart. A multi-reel upload — Buster Keaton Rides Again is
        // reel1.mov and reel2.mov, same size, format and height — otherwise
        // renders as two identical rows, each of them HALF THE FILM. A choice
        // that plays the wrong half is worse than one that cannot play: it
        // looks like it worked.
        val disambiguator: String? = null,
        // The archive.org item the file is on: the title's own, or an upload
        // the catalog merged into it (Decision 040). Owner, 2026-09-22, on
        // Keaton's two Scarecrows: "folded together as different versions
        // that can be pulled in the versions picker". The merge folded the
        // cards and left the sound copy unreachable.
        val sourceItemID: String = "",
        val isOtherUpload: Boolean = false,
        /** The uploader's file this one is, or was made from. */
        val original: String = "",
        val seconds: Double? = null,
    ) {
        /** Bare name for the title's own item (every saved choice still
         *  reads), `@item:name` for a merged upload's file. */
        val choiceKey: String
            get() = if (isOtherUpload) "@$sourceItemID:$name" else name

        /** `480p · H.264 · 575 MB — Archive derivative` — literal, never "Best". */
        val label: String
            get() {
                val parts = buildList {
                    heightPixels?.takeIf { it > 0 }?.let { add("${it}p") }
                    format.takeIf { it.isNotEmpty() }
                        ?.let { add(it.replace(Regex("h\\.264", RegexOption.IGNORE_CASE), "H.264")) }
                    add(sizeText(sizeBytes))
                    disambiguator?.let { add(it) }
                    if (isOtherUpload) add("another upload")
                }
                val origin = if (isDerivative) "Archive derivative" else "uploader original"
                return parts.joinToString(" · ") + " — " + origin
            }
    }

    private val http = OkHttpClient()

    /** Merged-upload ids for a title, set by CatalogRepository per catalog. */
    @Volatile var mergedIDs: (suspend (String) -> List<String>)? = null

    /** Playable video copies on the title's item and on any upload merged
     *  into it, best quality first (resolution, then size as the tiebreak —
     *  bytes measure the encoder, not the transfer: a 240p MPEG-4 can
     *  outweigh a 480p H.264). [ownURL] is the title's own play url; for a
     *  bundle episode (Decision 166) it names the one file whose copies count. */
    suspend fun list(itemID: String, ownURL: String? = null): List<Version> {
        val own = if (itemID.isBundleFile) {
            archiveFileOf(ownURL)?.let { files(archiveItemOf(itemID), it) } ?: emptyList()
        } else files(itemID, null)
        val others = (mergedIDs?.invoke(itemID) ?: emptyList())
            .filter { it != itemID && !it.isBundleFile }
            .distinct()
            .flatMap { other -> files(other, null).map { it.copy(isOtherUpload = true) } }
        return ordered(own + others)
    }

    private suspend fun files(itemID: String, episodeFile: String?): List<Version> = withContext(Dispatchers.IO) {
        runCatching {
            val req = Request.Builder()
                .url("https://archive.org/metadata/$itemID")
                .build()
            http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext emptyList()
                val files = JSONObject(resp.body.string())
                    .optJSONArray("files") ?: return@withContext emptyList()
                parse(itemID, files, episodeFile)
            }
        }.getOrDefault(emptyList())
    }

    /** [episodeFile] set: only that file and the derivatives of its original —
     *  a bundle item's other files are the series' OTHER episodes, and offering
     *  one as "a copy" would play the wrong episode. */
    internal fun parse(itemID: String, files: JSONArray, episodeFile: String?): List<Version> {
        val all = (0 until files.length()).mapNotNull { files.optJSONObject(it) }
        val keep: (JSONObject) -> Boolean = if (episodeFile == null) { _ -> true } else {
            val ep = all.firstOrNull { it.optString("name") == episodeFile }
            val root = ep?.takeIf { it.optString("source") == "derivative" }
                ?.optString("original")?.takeIf { it.isNotEmpty() } ?: episodeFile
            { f -> f.optString("name").let { it == episodeFile || it == root } || f.optString("original") == root }
        }
        val out = mutableListOf<Version>()
        for (f in all) {
            if (!keep(f)) continue
            val name = f.optString("name")
            if (CONTAINERS.none { name.lowercase().endsWith(it) }) continue
            val size = f.optString("size").toLongOrNull() ?: continue
            if (size <= 5_000_000) continue     // a stub, a sample, or a thumbnail
            out.add(
                Version(
                    name = name,
                    url = downloadURL(itemID, name),
                    sizeBytes = size,
                    format = f.optString("format"),
                    heightPixels = f.optString("height").toIntOrNull(),
                    isDerivative = f.optString("source") == "derivative",
                    sourceItemID = itemID,
                    original = if (f.optString("source") == "derivative")
                        f.optString("original").ifEmpty { name } else name,
                    seconds = duration(f.optString("length")),
                ),
            )
        }
        return out
    }

    /** archive.org writes a length as seconds ("5534.12") or as a clock ("1:32:14"). */
    internal fun duration(raw: String?): Double? {
        val parts = raw?.takeIf { it.isNotEmpty() }?.split(":")?.map { it.toDoubleOrNull() ?: return null } ?: return null
        return parts.fold(0.0) { t, p -> t * 60 + p }.takeIf { it > 0 }
    }

    /** One row per [Version.choiceKey], which the TV pickers key their rows
     *  by. A merged upload often carries the SAME file name as the title's own
     *  item (Betty_Boop_The_Candid_Candidate_1937 and its _944 twin share
     *  `The_Candid_Candidate_1937_512kb.mp4`), and a bare-name key crashed the
     *  TV's copy picker (Play clusters d1f2cb18, fe8e0f79, v66). */
    internal fun ordered(out: List<Version>): List<Version> {
                val sorted = out.distinctBy { it.choiceKey }.sortedWith(
                    compareByDescending<Version> { it.heightPixels ?: 0 }
                        .thenByDescending { it.sizeBytes },
                )
                // Two copies that render the same label are not a choice.
                val seen = sorted.groupingBy { it.label }.eachCount()
                return sorted.map {
                    if ((seen[it.label] ?: 0) > 1) it.copy(disambiguator = stem(it.name)) else it
                }
    }

    // MARK: per-title choice (SharedPreferences map, name-keyed)

    private const val PREFS = "aw.versionChoice"

    fun chosenName(context: Context, archiveID: String): String? =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(archiveID, null)

    /** The copy that is playing: the viewer's choice, or else the one the
     *  pipeline picked, read off its URL — so a picker marks it either way. */
    fun playingKey(context: Context, archiveID: String, url: String): String? {
        val chosen = chosenName(context, archiveID)
        working(context, archiveID, chosen ?: keyOf(archiveID, url))?.let { return it }
        return chosen ?: keyOf(archiveID, url)
    }

    /** What a play url is remembered by ([Version.choiceKey]). */
    fun keyOf(archiveID: String, url: String): String? {
        val path = url.substringAfter("/download/", "").takeIf { it.isNotEmpty() } ?: return null
        val item = path.substringBefore('/')
        val name = java.net.URLDecoder.decode(path.substringAfter('/', "").replace("+", "%2B"), "UTF-8")
        if (name.isEmpty()) return null
        return if (item == archiveItemOf(archiveID)) name else "@$item:$name"
    }

    private const val WORKING = "aw.workingCopy"
    private const val REMEMBER_MS = 14L * 86_400_000

    /** [works] played where [failed] would not. Two weeks, on this device: a slow
     *  server recovers, and the better copy deserves another chance. */
    fun remember(context: Context, archiveID: String, works: String, failed: String) =
        context.getSharedPreferences(WORKING, Context.MODE_PRIVATE).edit {
            putString(archiveID, listOf(System.currentTimeMillis().toString(), failed, works).joinToString("\n"))
        }

    private fun working(context: Context, archiveID: String, wanted: String?): String? {
        val m = context.getSharedPreferences(WORKING, Context.MODE_PRIVATE)
            .getString(archiveID, null)?.split("\n") ?: return null
        if (m.size != 3 || m[1] != wanted) return null
        return m[2].takeIf { System.currentTimeMillis() - (m[0].toLongOrNull() ?: 0) < REMEMBER_MS }
    }

    fun choose(context: Context, archiveID: String, version: Version?) {
        // A person's choice starts over.
        context.getSharedPreferences(WORKING, Context.MODE_PRIVATE).edit { remove(archiveID) }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit {
            if (version == null) remove(archiveID) else putString(archiveID, version.choiceKey)
        }
    }

    /** The URL to actually play: the viewer's choice when made, else the
     *  pipeline's pick unchanged. Rebuilt from the stored NAME so honouring
     *  a choice never waits on /metadata. */
    fun preferredURL(context: Context, archiveID: String, fallback: String): String {
        // IN A WATCH TOGETHER ROOM THE HOST CHOOSES (StudioRoomCopy).
        app.archivewatch.android.studio.StudioRoomCopy.url(archiveID, playable(fallback))?.let { return it }
        val chosen = chosenName(context, archiveID)
        val key = working(context, archiveID, chosen ?: keyOf(archiveID, fallback)) ?: chosen
            ?: return playable(fallback)
        val (item, name) = location(key, archiveID)
        return downloadURL(item, name)
    }

    /** `@item:name` is a merged upload's file; anything else is on the title's item. */
    fun location(key: String, archiveID: String): Pair<String, String> {
        val item = archiveItemOf(archiveID)
        if (!key.startsWith("@")) return item to key
        val colon = key.indexOf(':')
        if (colon < 2 || colon == key.length - 1) return item to key
        return key.substring(1, colon) to key.substring(colon + 1)
    }

    /**
     * Belt-and-braces for a raw archive.org url, matching what Apple's
     * `Catalog.playableURL` and Roku's `AWEncodeSpaces` already do. Every
     * playback path reaches the player through preferredURL, so this is the
     * one place it needs to happen.
     *
     * archive.org filenames routinely contain spaces and `#`. The pipeline
     * encodes them (`remediate_catalog.encode_download_urls`), but it only
     * ever ran over catalog.json — and TV episodes are not catalog items, so
     * 48% of the 4,702 episodes in the spines shipped with raw spaces
     * (measured 2026-09-06, fixed at source the same day). Apple and Roku
     * survived that because they carry this guard; Android had none.
     *
     * Only the two genuinely invalid characters are touched. Parentheses and
     * commas are legal in a url, and existing %XX escapes are left alone so
     * this cannot double-encode.
     */
    fun playable(url: String): String =
        if (!url.contains(' ') && !url.contains('#')) url
        else url.replace(" ", "%20").replace("#", "%23")

    /** Scenes (ANDROID-DESIGN §4.2b, WEB-DESIGN §4.4e): up to 12 of archive.org's
     *  own per-minute frames (`<file>.thumbs/<name>_SSSSSS.jpg`, the suffix is the
     *  second) of the copy that will PLAY — uploads of one film differ in
     *  length, so another copy's frame would start at the wrong moment. */
    data class Scene(val seconds: Int, val imageURL: String)

    suspend fun scenes(context: Context, archiveID: String, fallback: String): List<Scene> {
        val frames = frames(preferredURL(context, archiveID, fallback)).filter { it.seconds >= 30 }
        if (frames.size < 4) return emptyList()
        val want = minOf(12, frames.size)
        return List(want) { k -> frames[k * frames.size / want] }
    }

    /** Every per-minute frame archive.org published for THIS file, in time
     *  order: Scenes samples twelve; Clip Studio's filmstrip fills its slots
     *  from them instead of decoding the remote film. */
    suspend fun frames(url: String): List<Scene> =
        withContext(Dispatchers.IO) {
            runCatching {
                val m = Regex("^https://archive\\.org/download/([^/]+)/(.+)$").find(url) ?: return@runCatching emptyList()
                val item = java.net.URLDecoder.decode(m.groupValues[1], "UTF-8")
                val file = m.groupValues[2].split("/").joinToString("/") {
                    java.net.URLDecoder.decode(it.replace("+", "%2B"), "UTF-8")
                }
                val req = Request.Builder().url("https://archive.org/metadata/$item").build()
                val files = http.newCall(req).execute().use { resp ->
                    if (!resp.isSuccessful) return@runCatching emptyList()
                    JSONObject(resp.body.string()).optJSONArray("files")
                } ?: return@runCatching emptyList()
                val frames = (0 until files.length()).mapNotNull { i ->
                    val f = files.optJSONObject(i) ?: return@mapNotNull null
                    if (f.optString("format") != "Thumbnail" || f.optString("original") != file) return@mapNotNull null
                    val t = Regex("_(\\d{6})\\.jpg$").find(f.optString("name"))?.groupValues?.get(1)?.toIntOrNull()
                        ?: return@mapNotNull null
                    Scene(t, downloadURL(item, f.optString("name")))
                }.sortedBy { it.seconds }
                    // An item can publish two thumbnail sets for one file, and
                    // the Scenes rows key on the second: a repeated second was
                    // a duplicate lazy key (Play: Compose IllegalArgumentException
                    // inside a row inside a list, v69, TV and phone).
                    .distinctBy { it.seconds }
                frames
            }.getOrDefault(emptyList())
        }

    private fun downloadURL(itemID: String, name: String): String {
        val encoded = name.split("/").joinToString("/") {
            URLEncoder.encode(it, "UTF-8").replace("+", "%20")
        }
        return "https://archive.org/download/$itemID/$encoded"
    }

    // Containers Media3 decodes natively. The test used to be `.mp4` only,
    // which is an EXTENSION test standing in for a codec test — and it hid
    // originals ExoPlayer plays perfectly well. A viewer on Reddit
    // (2026-09-11): "it doesn't give you the option to play the full quality
    // original file unless it's h264 (or some other subset)". On Android that
    // was entirely our filter: Media3 ships extractors for Matroska, WebM and
    // the whole MP4/QuickTime family.
    // 
    // Measured over 80 random catalog items, of ~212 ORIGINAL uploads: 138
    // mp4, 46 avi, 12 mpeg, 7 mkv, 6 mov, 2 m4v.
    //
    // AVI IS DELIBERATELY NOT HERE, and this is settled rather than pending.
    // Media3 does ship an AVI extractor, so the container was never the
    // question — the codec inside is. Sampled across 120 catalog items, the
    // .avi originals are 36 Cinepak to 6 DivX: Cinepak is a 1992 codec no
    // Android MediaCodec and no Apple device decodes. Adding AVI would list
    // an option that cannot play for six files in seven, which is the exact
    // dead end this filter exists to prevent. The same measurement rules out
    // .mpeg/.mpg (MPEG-1 and MPEG-2, which few Android devices decode) and
    // Ogg Theora, which Media3 does not support at all.
    private val CONTAINERS = listOf(".mp4", ".mkv", ".webm", ".mov", ".m4v")

    // The file's base name without directory or extension — "reel1" from
    // busterkeatonridesagain/busterkeatonridesagainreel1.mov. Long archive
    // names repeat the item id, which tells the viewer nothing, so the tail is
    // what is kept.
    internal fun stem(name: String): String {
        val base = name.substringAfterLast('/').substringBeforeLast('.').trim()
        if (base.length <= 24) return base
        // Cut at a separator, not mid-token: a bare suffix produced
        // "-38_L001973_FR-B463_H264", which starts inside a word and reads
        // like damage rather than a name.
        val tail = base.takeLast(24)
        val i = tail.indexOfFirst { it == '_' || it == '-' }
        val trimmed = (if (i >= 0) tail.substring(i + 1) else tail).trim()
        return if (trimmed.length >= 8) trimmed else tail
    }

    private fun sizeText(bytes: Long): String = when {
        bytes >= 1_000_000_000 -> String.format(java.util.Locale.US, "%.1f GB", bytes / 1e9)
        else -> String.format(java.util.Locale.US, "%.0f MB", bytes / 1e6)
    }
}
