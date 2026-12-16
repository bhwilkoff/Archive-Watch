package app.archivewatch.android.data

import android.content.Context
import androidx.core.content.edit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async

/**
 * When a copy will not play (tvOS-DESIGN §8.0): which copy of the SAME film to try.
 * Swift's `CopyPlan` (ArchiveFallback.swift) in Kotlin, held by the same cases
 * (CopyPlanTest, tools/test_copy_plan.py). Until 2026-12-16 Android tried the same
 * file five times and then said the connection was lost.
 */
object CopyPlan {
    const val MOST = 4

    fun order(
        all: List<ArchiveVersions.Version>, failed: String, runtime: Double?, tried: Set<String>,
    ): List<ArchiveVersions.Version> {
        val bad = all.firstOrNull { it.choiceKey == failed }
        val length = bad?.seconds ?: runtime
        val ours = all.filter { v ->
            when {
                v.choiceKey in tried -> false
                bad != null && v.sourceItemID == bad.sourceItemID -> v.original == bad.original
                !v.isOtherUpload && bad?.isOtherUpload != true -> false
                else -> {
                    val s = v.seconds
                    s != null && length != null && length > 0 &&
                        kotlin.math.abs(s - length) <= maxOf(20.0, length * 0.03)
                }
            }
        }
        fun same(v: ArchiveVersions.Version) = v.sourceItemID == bad?.sourceItemID
        val size = bad?.sizeBytes ?: Long.MAX_VALUE
        // About the size of the copy that failed, or lighter, before anything heavier:
        // a 3.6 GB upload kept a Google TV from starting for another 25 s.
        val roomy = bad?.let { it.sizeBytes / 4 * 5 } ?: 1_500_000_000L
        val better = compareBy<ArchiveVersions.Version>({ it.sizeBytes > roomy }, { !it.isDerivative },
            { if (it.sizeBytes <= roomy) -it.sizeBytes else it.sizeBytes })
        val first = listOfNotNull(
            ours.filter { same(it) && it.sizeBytes < size / 2 }.maxByOrNull { it.sizeBytes },
            ours.filter { !same(it) }.sortedWith(better).firstOrNull(),
        )
        return first + ours.filter { it !in first }.sortedWith(better)
    }
}

/** One player's search for a copy that plays. */
class CopyRescue(private val context: Context, private val scope: CoroutineScope) {
    private var title = ""
    private var wanted = ""
    private var playing = ""
    private var copies: Deferred<List<ArchiveVersions.Version>>? = null
    private val tried = mutableSetOf<String>()

    fun begin(id: String, url: String) {
        playing = ArchiveVersions.keyOf(id, url) ?: return
        if (id == title) return
        title = id
        wanted = playing
        tried.clear()
        copies = scope.async { runCatching { ArchiveVersions.list(id, url) }.getOrDefault(emptyList()) }
    }

    /** The copy playing now has failed: the url to play instead, or null. */
    suspend fun next(): String? {
        val id = title
        if (id.isEmpty() || app.archivewatch.android.studio.StudioRoomCopy.isActive(id)) return null
        tried += playing
        if (tried.size >= CopyPlan.MOST) return null
        val all = copies?.await().orEmpty()
        if (id != title) return null
        return CopyPlan.order(all, wanted, null, tried).firstOrNull()?.url
    }

    /** The picture has held: play it first next time. */
    fun held() {
        if (playing != wanted && wanted in tried) ArchiveVersions.remember(context, title, playing, wanted)
    }
}
