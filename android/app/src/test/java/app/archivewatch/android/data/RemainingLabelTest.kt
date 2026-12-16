package app.archivewatch.android.data

import app.archivewatch.android.data.WatchProgress
import org.junit.Assert.assertEquals
import org.junit.Test

class RemainingLabelTest {
    private fun label(at: Long, of: Long) = WatchProgress("x", at * 1000, of * 1000, 0).remainingLabel

    @Test fun roundsUpAndNeverSaysZero() {
        assertEquals("1m left", label(20, 60))
        assertEquals("49m left", label(60, 3_000))
        assertEquals("1h 12m left", label(0, 4_320))
        assertEquals("1m watched", label(5, 0))
    }
}
