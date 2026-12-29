package app.archivewatch.android.player

import android.net.Uri
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import java.io.File
import java.io.IOException

/**
 * One player's films, read through a [FilmBank]. Everything that is not a film over http (a
 * subtitle, a file) and every film once the storage has failed goes to [direct] as before.
 */
@OptIn(UnstableApi::class)
class FilmBanks(
    private val folder: File,
    private val capacity: Long,
    private val http: DataSource.Factory,
    private val direct: DataSource.Factory,
) : DataSource.Factory {
    private var url: String? = null
    private var bank: FilmBank? = null
    private var held = false
    private var over = capacity <= 0

    override fun createDataSource(): DataSource = Banked(direct.createDataSource())

    /** The film [spec] asks for; null to read it directly. A new film takes the last one's place. */
    @Synchronized private fun bankFor(spec: DataSpec): FilmBank? {
        if (over || !isFilm(spec)) return null
        val wanted = spec.uri.toString()
        if (wanted == url) return bank
        bank?.close()
        bank = null
        url = null
        val node = Node()
        return try {
            FilmBank(folder, capacity, ::isFinal) { NodeSource(http, spec, node) }
        } catch (e: IOException) {
            lost(e)
            null
        }?.also { it.hold(held); bank = it; url = wanted }
    }

    @Synchronized private fun lost(why: IOException) {
        Log.w("AWPLAY", "no storage for the film ahead, memory only", why)
        release()
    }

    /** Bytes of the film saved past the player's place. */
    val ahead: Long @Synchronized get() = bank?.ahead ?: 0

    @Synchronized fun hold(on: Boolean) { held = on; bank?.hold(on) }

    @Synchronized fun release() {
        over = true
        bank?.close()
        bank = null
        url = null
    }

    private inner class Banked(private val direct: DataSource) : DataSource {
        private var from: FilmBank? = null
        private var spec: DataSpec? = null
        private var at = 0L

        override fun open(dataSpec: DataSpec): Long {
            val b = bankFor(dataSpec) ?: return direct.open(dataSpec)
            from = b
            spec = dataSpec
            at = dataSpec.position
            return watching { b.open(dataSpec.position) }.let { if (it < 0) C.LENGTH_UNSET.toLong() else it }
        }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            val b = from ?: return direct.read(buffer, offset, length)
            val n = watching { b.read(at, buffer, offset, length) }
            if (n < 0) return C.RESULT_END_OF_INPUT
            at += n
            return n
        }

        /** A full stick is not a broken film: the player's own retry reads it from the network. */
        private inline fun <T> watching(what: () -> T): T = try { what() } catch (e: BankStorageException) {
            lost(e)
            throw e
        }

        override fun getUri(): Uri? = if (from != null) spec?.uri else direct.uri
        override fun getResponseHeaders(): Map<String, List<String>> =
            if (from != null) emptyMap() else direct.responseHeaders
        override fun addTransferListener(transferListener: TransferListener) = direct.addTransferListener(transferListener)

        override fun close() {
            if (from != null) { from = null; spec = null } else direct.close()
        }
    }

    companion object {
        private val NOT_FILMS = setOf("vtt", "srt", "m3u8", "ts")

        private fun isFilm(spec: DataSpec) =
            spec.uri.scheme?.startsWith("http") == true && spec.length == C.LENGTH_UNSET.toLong() &&
                spec.uri.lastPathSegment?.substringAfterLast('.', "")?.lowercase() !in NOT_FILMS

        /** Not there, or past its end: asking again gives the same answer. */
        private fun isFinal(e: IOException) =
            (e as? HttpDataSource.InvalidResponseCodeException)?.responseCode in setOf(403, 404, 410, 416)
    }
}

/** Where the film was last found, kept across seeks. */
private class Node { @Volatile var uri: Uri? = null }

/**
 * A film on archive.org. Every request to archive.org/download is sent on to the storage node that
 * holds the file, half a second to a second each time (Decision 031), so the node is asked
 * directly until it fails, and then archive.org is asked where the film is now.
 */
@OptIn(UnstableApi::class)
private class NodeSource(
    private val http: DataSource.Factory,
    private val spec: DataSpec,
    private val node: Node,
) : FilmSource {
    private var source: DataSource? = null

    override fun open(position: Long): Long {
        node.uri?.let {
            try { return ask(it, position) } catch (_: IOException) { node.uri = null }
        }
        return ask(spec.uri, position)
    }

    private fun ask(uri: Uri, position: Long): Long {
        val s = http.createDataSource()
        source = s
        try {
            val left = s.open(spec.buildUpon().setUri(uri).setPosition(position).build())
            node.uri = s.uri
            return if (left == C.LENGTH_UNSET.toLong()) -1 else position + left
        } catch (e: IOException) {
            close()
            throw e
        }
    }

    override fun read(into: ByteArray, offset: Int, length: Int): Int = try {
        source!!.read(into, offset, length)
    } catch (e: IOException) {
        node.uri = null
        throw e
    }

    override fun close() { source?.let { source = null; it.close() } }
}
