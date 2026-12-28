package app.archivewatch.android.player

import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.analytics.PlayerId
import androidx.media3.exoplayer.source.MediaSource.MediaPeriodId
import androidx.media3.exoplayer.source.SinglePeriodTimeline
import androidx.media3.exoplayer.upstream.Allocation
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Media3's own load control, holding a film in a Fire Stick's memory. Decision 212. */
class PlaybackBufferTest {
    private val player = PlayerId.UNSET
    private val timeline = SinglePeriodTimeline(HOUR_US, true, false, false, null, MediaItem.EMPTY)
    private val period = MediaPeriodId(timeline.getUidOfPeriod(0))

    private fun now(aheadUs: Long, stopped: Boolean) =
        LoadControl.Parameters(player, timeline, period, 0L, aheadUs, 1f, true, stopped, C.TIME_UNSET, C.TIME_UNSET)

    /** Seconds of a [mbps] film in hand after five minutes of play on a connection with speed to spare. */
    private fun ahead(buffer: PlaybackBuffer, mbps: Int): Double {
        val control = buffer.loadControl().apply { onPrepared(player) }
        val memory = control.getAllocator(player)
        val pieceUs = 64L * 1024 * 8 / mbps            // how long one 64 KB piece of it plays
        val held = ArrayDeque<Allocation>()
        val behind = control.getBackBufferDurationUs(player) / pieceUs
        var playedAndKept = 0L
        repeat((300_000_000 / pieceUs).toInt()) {
            for (i in 0 until 20) {
                if (!control.shouldContinueLoading(now((held.size - playedAndKept) * pieceUs, false))) break
                held.addLast(memory.allocate())
            }
            if (held.size > playedAndKept) playedAndKept++
            if (playedAndKept > behind) { memory.release(held.removeFirst()); playedAndKept-- }
        }
        return (held.size - playedAndKept) * pieceUs / 1e6
    }

    /** What was already watched used up most of the memory, so a big film had 8 s in hand. */
    @Test fun `a high quality film keeps enough ahead in a stick's memory`() {
        val shipped = PlaybackBuffer(50_000, 120_000, 48 * MB, afterStopMs = 5_000, behindMs = 30_000)
        val was = ahead(shipped, mbps = 10)
        assertTrue("the settings that shipped held $was s, so this shows nothing", was < 12)
        for (memoryOnly in listOf(true, false)) {
            val held = ahead(PlaybackBuffer.of(192L * MB, memoryOnly), mbps = 10)
            assertTrue("$held s ahead, memoryOnly=$memoryOnly", held > 25)
        }
    }

    /** A television with no room on its storage has only memory for a slow stretch. */
    @Test fun `with no storage a small film fills the memory there is`() {
        val held = ahead(PlaybackBuffer.of(192L * MB, memoryOnly = true), mbps = 1)
        assertTrue("$held s", held > 280)
    }

    @Test fun `after a stop it waits for fifteen seconds, or for all that memory can hold`() {
        val buffer = PlaybackBuffer.of(64L * MB, memoryOnly = false)      // a 16 MB buffer
        val control = buffer.loadControl().apply { onPrepared(player) }
        assertTrue("the start is quick", control.shouldStartPlayback(now(3_000_000, stopped = false)))
        assertFalse(control.shouldStartPlayback(now(10_000_000, stopped = true)))
        assertTrue(control.shouldStartPlayback(now(15_000_000, stopped = true)))
        // 16 MB is 7 s of a 20 Mbps film. Waiting for fifteen would be waiting for ever.
        repeat(16 * 16) { control.getAllocator(player).allocate() }
        assertTrue(control.shouldStartPlayback(now(7_000_000, stopped = true)))
    }

    private companion object {
        const val MB = 1024 * 1024
        const val HOUR_US = 3_600_000_000L
    }
}
