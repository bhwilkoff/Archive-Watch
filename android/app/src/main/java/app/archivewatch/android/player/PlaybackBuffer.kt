package app.archivewatch.android.player

import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl

/**
 * How much film ExoPlayer holds in memory, and when it goes on after a stop (Decision 212).
 *
 * The bytes are Java heap, so they are capped at a quarter of it: buffering by time alone ran a
 * 256 MB heap out of memory (Play cluster c4b5f96e). What has been watched counts against the same
 * cap. Thirty seconds of it left 8 s ahead at 10 Mbps on a 192 MB heap, and nothing at 13.
 */
@OptIn(UnstableApi::class)
data class PlaybackBuffer(
    val minMs: Int,
    val maxMs: Int,
    val bytes: Int,
    val startMs: Int = 2_500,
    /** Five seconds was gone in fifteen whenever archive.org sent less than the film needs, so
     *  the picture stopped four times a minute. */
    val afterStopMs: Int = 15_000,
    val behindMs: Int = 10_000,
) {
    fun loadControl(): DefaultLoadControl = DefaultLoadControl.Builder()
        .setBufferDurationsMs(minMs, maxMs, startMs, afterStopMs)
        .setTargetBufferBytes(bytes)
        .setPrioritizeTimeOverSizeThresholds(false)
        .setBackBuffer(behindMs, true)
        .build()

    companion object {
        private const val MB = 1024L * 1024

        /** [memoryOnly]: a television with no room for a [FilmBank]. It holds all that its memory
         *  allows, and one number for both limits keeps it reading, so archive.org never finds the
         *  connection idle. A phone does not: it may be on mobile data, and is often put away. */
        fun of(heapBytes: Long, memoryOnly: Boolean): PlaybackBuffer {
            val bytes = (heapBytes / 4).coerceIn(16 * MB, 128 * MB).toInt()
            return if (memoryOnly) PlaybackBuffer(600_000, 600_000, bytes) else PlaybackBuffer(50_000, 120_000, bytes)
        }
    }
}
