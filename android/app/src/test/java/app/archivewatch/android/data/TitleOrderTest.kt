package app.archivewatch.android.data

import org.junit.Assert.assertEquals
import org.junit.Test

/** The same list as tools/test_title_order.py runs through Swift. */
class TitleOrderTest {
    private val want = listOf("An Age of Kings", "\"Berlin: Symphony of a Great City\"", "(Broken) Blossoms", "A Corner in Wheat",
        "Élan", "“Far East”", "The General", "The \"Quoted\" Film", "Theodora", "¿Who Is Zero?")
    private val last = listOf("26 Men", "国立映画アーカイブ")

    @Test fun atoz() = assertEquals(want + last, TitleOrder.sorted((last + want).reversed()) { it })
    @Test fun ztoaStillEndsOnNumbers() = assertEquals(want.reversed() + last.reversed(),
        TitleOrder.sorted(want + last, descending = true) { it })
}
