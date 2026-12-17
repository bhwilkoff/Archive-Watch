package app.archivewatch.android.data

/**
 * The one play action a series page leads with (tvOS-DESIGN §3.4b, the Apple apps'
 * `SeriesUpNext`): the episode left part way, the one after the last finished, or
 * the first numbered episode.
 */
data class SeriesUpNext(val verb: String, val episode: SeriesEpisode) {
    val label: String
        get() {
            val s = episode.seasonNumber
            val e = episode.episodeNumber
            return when {
                s != null && e != null -> "$verb ${episodeNumberLabel(s, e).replace(" · ", ", ")}"
                e != null -> "$verb Episode $e"
                else -> verb
            }
        }

    companion object {
        fun of(series: SeriesDetail, seen: Map<String, WatchProgress>): SeriesUpNext? {
            val episodes = series.seasons.flatMap { it.episodes }.filter { it.downloadURL != null }
            val first = episodes.firstOrNull { it.seasonNumber != 0 } ?: episodes.firstOrNull() ?: return null
            val i = episodes.indices.filter { episodes[it].archiveID in seen }
                .maxByOrNull { seen.getValue(episodes[it].archiveID!!).updatedAt } ?: return SeriesUpNext("Play", first)
            val last = seen.getValue(episodes[i].archiveID!!)
            return when {
                !last.isComplete && last.positionMs > 10_000 -> SeriesUpNext("Resume", episodes[i])
                i + 1 < episodes.size -> SeriesUpNext("Next", episodes[i + 1])
                else -> SeriesUpNext("Play", first)
            }
        }
    }
}
