package app.archivewatch.android

import app.archivewatch.android.ui.tv.clock
import org.junit.Assert.assertEquals
import org.junit.Test

class TransportClockTest {
    @Test fun saysTheTimePlainly() {
        assertEquals(listOf("0:00", "0:09", "4:07", "59:59", "1:00:00", "1:31:54"),
                     listOf(-5L, 9_900L, 247_000L, 3_599_000L, 3_600_000L, 5_514_000L).map(::clock))
    }
}
