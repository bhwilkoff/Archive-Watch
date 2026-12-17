package app.archivewatch.android.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SeriesUpNextTest {
    private fun ep(id: String, s: Int?, e: Int?, url: String? = "u") =
        SeriesEpisode(archiveID = id, seasonNumber = s, episodeNumber = e, downloadURL = url)
    private val show = SeriesDetail(seriesID = "x", seasons = listOf(
        SeriesSeason(0, listOf(ep("special", 0, 1))),
        SeriesSeason(1, listOf(ep("gone", 1, 1, null), ep("a", 1, 2), ep("b", 1, 3), ep("c", null, null))),
    ))
    private fun says(vararg seen: WatchProgress) = SeriesUpNext.of(show, seen.associateBy { it.archiveID })?.label

    @Test fun playsTheFirstPlayableNumberedEpisode() = assertEquals("Play S1, E2", says())
    @Test fun resumesTheLatest() = assertEquals("Resume S1, E3",
        says(WatchProgress("a", 99_000, 100_000, 1), WatchProgress("b", 40_000, 100_000, 2)))
    @Test fun goesOnToTheNext() = assertEquals("Next S1, E3", says(WatchProgress("a", 99_000, 100_000, 5)))
    @Test fun startsAgainAfterTheLast() = assertEquals("Play S1, E2", says(WatchProgress("c", 99_000, 100_000, 5)))
    @Test fun nothingToPlay() = assertNull(SeriesUpNext.of(SeriesDetail(seriesID = "y"), emptyMap()))
}
