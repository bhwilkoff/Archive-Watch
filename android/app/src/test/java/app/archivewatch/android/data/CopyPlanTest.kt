package app.archivewatch.android.data

import app.archivewatch.android.data.ArchiveVersions
import app.archivewatch.android.data.ArchiveVersions.Version
import app.archivewatch.android.data.CopyPlan
import org.junit.Assert.assertEquals
import org.junit.Test

/** The cases of tools/test_copy_plan.py, which holds Swift to the same answers. */
class CopyPlanTest {
    private fun v(name: String, mb: Long, orig: String = name, item: String = "film", s: Double? = 5400.0) = Version(
        name = name, url = "https://archive.org/download/$item/$name", sizeBytes = mb * 1_000_000, format = "",
        heightPixels = null, isDerivative = orig != name, sourceItemID = item, isOtherUpload = item != "film",
        original = orig, seconds = s)
    private val master = v("a.mp4", 2000)
    private val h264 = v("a.ia.mp4", 800, "a.mp4")
    private val small = v("a_512kb.mp4", 300, "a.mp4")
    private val twin = v("b.ia.mp4", 700, "b.mp4", "twin", 5420.0)
    private val trailer = v("t.ia.mp4", 900, "t.mp4", "other", 180.0)
    private val unknown = v("u.mp4", 900, "u.mp4", "other2", null)
    private val reel2 = v("reel2.mp4", 1900)
    private val all = listOf(master, reel2, trailer, unknown, h264, twin, small)
    private fun order(failed: String, vararg tried: String) =
        CopyPlan.order(all, failed, null, setOf(failed, *tried)).map { it.choiceKey }

    @Test fun lighterThenAnotherUploadThenTheRest() =
        assertEquals(listOf("a.ia.mp4", "@twin:b.ia.mp4", "a_512kb.mp4"), order("a.mp4"))
    @Test fun aTriedCopyIsNotTriedAgain() =
        assertEquals(listOf("a_512kb.mp4"), order("a.mp4", "a.ia.mp4", "@twin:b.ia.mp4"))
    @Test fun aReelHasNoOtherCopyHere() = assertEquals(listOf("@twin:b.ia.mp4"), order("reel2.mp4"))
    @Test fun aFarHeavierUploadComesLast() = assertEquals(
        listOf("a.ia.mp4", "@twin:b.ia.mp4", "a_512kb.mp4", "@uhd:4k.ia.mp4"),
        CopyPlan.order(all + v("4k.ia.mp4", 3600, "4k.mp4", "uhd"), "a.mp4", null, setOf("a.mp4")).map { it.choiceKey })
    @Test fun withNoLengthAnotherUploadIsNotGuessed() =
        assertEquals(emptyList<String>(), CopyPlan.order(listOf(twin), "gone.mp4", null, setOf("gone.mp4")).map { it.choiceKey })
    @Test fun lengths() = assertEquals(listOf(5534.12, 5534.0, null, null),
        listOf("5534.12", "1:32:14", "", "x").map { ArchiveVersions.duration(it) })
}
