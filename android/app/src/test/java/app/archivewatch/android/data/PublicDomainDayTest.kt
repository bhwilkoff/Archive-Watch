package app.archivewatch.android.data

import app.archivewatch.android.data.PublicDomainDay
import app.archivewatch.android.data.PublicDomainReminders
import java.util.Calendar
import org.junit.Assert.assertEquals
import org.junit.Test

class PublicDomainDayTest {
    private fun at(y: Int, m: Int, d: Int, h: Int = 12) =
        Calendar.getInstance().apply { clear(); set(y, m - 1, d, h, 0) }.timeInMillis

    @Test fun theRowLeadsHomeForTwoWeeks() {
        val days = listOf(at(2026, 12, 25, 23) to false, at(2026, 12, 26, 0) to true, at(2027, 1, 1) to true,
                          at(2027, 1, 8, 23) to true, at(2027, 1, 9, 0) to false, at(2027, 6, 26) to false)
        days.forEach { (t, want) -> assertEquals("$t", want, PublicDomainDay.isSeason(t)) }
    }

    @Test fun theNewClassArrivesWithTheYear() {
        assertEquals(1930, PublicDomainDay.classes(at(2026, 12, 30)).first())
        assertEquals(1931, PublicDomainDay.classes(at(2027, 1, 2)).first())
        assertEquals(1923, PublicDomainDay.classes().last())
    }

    @Test fun theWordsFollowTheDatesLeft() {
        assertEquals("Three", PublicDomainReminders.promise(at(2026, 12, 20)).substringBefore(' '))
        assertEquals("Two", PublicDomainReminders.promise(at(2026, 12, 31)).substringBefore(' '))
        assertEquals(false, PublicDomainReminders.isOffered(at(2027, 1, 1, 11)))
    }
}
