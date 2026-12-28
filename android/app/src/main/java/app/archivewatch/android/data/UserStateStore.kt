package app.archivewatch.android.data

import android.content.Context
import androidx.sqlite.SQLiteConnection
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import androidx.sqlite.execSQL
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

data class WatchProgress(
    val archiveID: String,
    val positionMs: Long,
    val durationMs: Long,
    val updatedAt: Long,
    // Watch history (Decision 078 parity): durable, survives rewatches.
    val firstWatchedAt: Long = 0,
    val playCount: Int = 1,
    val everCompleted: Boolean = false,
) {
    /** Resumable window: 10s < position < 95% of duration. */
    val isResumable: Boolean
        get() = positionMs > 2_000 && durationMs > 0 && positionMs < durationMs * 95 / 100

    /** What Play says for a film left part way, in the words of the Apple apps. */
    val resumeLabel: String?
        get() = if (!isResumable) null else "Resume · ${maxOf(1, (durationMs - positionMs) / 60_000)} min"

    val isComplete: Boolean
        get() = durationMs > 0 && positionMs >= durationMs * 95 / 100

    /** "Have I watched this?" — durable: a rewatch never removes it. */
    val isWatched: Boolean get() = everCompleted || isComplete

    /** Share watched: the bar along a Continue Watching poster's foot. */
    val fraction: Float
        get() = if (durationMs > 0) (positionMs.toFloat() / durationMs).coerceIn(0f, 1f) else 0f

    /** What a Continue Watching card says in place of the year — the Apple
     *  apps' wording exactly (WatchProgress.remainingLabel). */
    val remainingLabel: String
        get() {
            if (durationMs > 0) {
                val m = minutes(durationMs - positionMs)
                return if (m >= 60) "${m / 60}h ${m % 60}m left" else "${m}m left"
            }
            return "${minutes(positionMs)}m watched"
        }

    /** Rounded up: a film with forty seconds to go read "0m left". */
    private fun minutes(ms: Long): Long = maxOf(1L, (ms + 59_999) / 60_000)
}

data class UserChannelRec(
    val id: String,
    val name: String,
    val genre: String?,
    val contentType: String?,
    val decade: Int?,
    val createdAt: Long,
    /** A channel that plays one of the viewer's playlists, in its order; when
     *  set the filters are unused. Every reader and writer carries it, sync
     *  included (Decision 170). */
    val playlistID: String? = null,
)

/** The viewer's own order of every guide channel ("drama", "user-<id>"),
 *  synced as `channelOrder: {ids, at}`, newest `at` wins. */
data class ChannelOrder(val ids: List<String>, val at: Long)

data class UserPlaylist(
    val id: String,
    val name: String,
    val archiveIDs: List<String>,
    val createdAt: Long,
    val modifiedAt: Long,
    /** The viewer's place for this list ("My Order"); null until arranged. */
    val sortIndex: Int? = null,
)

/**
 * A saved Clip Studio export definition — the Android twin of the iOS
 * `VideoClip` SwiftData model (CREATE-STUDIO-PLAN §3). Records the editorial
 * choices (source, in/out, aspect, caption, format) plus the cached output
 * filename so the Clips section in Library can re-share. If the cached file
 * is evicted, the definition is enough to re-export.
 */
data class VideoClip(
    val id: String,
    val sourceArchiveID: String,
    val sourceTitle: String,
    val inSeconds: Double,
    val durationSeconds: Double,
    val aspect: String,
    val format: String,
    val caption: String,
    val renderFilename: String,
    val createdAt: Long,
)

/**
 * Per-item user records (favorites, watch progress) in a tiny local
 * `user.sqlite` via the same BundledSQLiteDriver — the offline-first
 * local store (Drive App Data sync is the next wave, plan §6).
 */
class UserStateStore(context: Context) {
    private val connection: SQLiteConnection =
        BundledSQLiteDriver().open(context.filesDir.resolve("user.sqlite").path)
    private val mutex = Mutex()

    /** Bumped on every mutation so screens can re-query. */
    private val _changes = MutableStateFlow(0)
    val changes: StateFlow<Int> = _changes

    init {
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS favorites (id TEXT PRIMARY KEY, addedAt INTEGER)",
        )
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS progress (" +
                "id TEXT PRIMARY KEY, position INTEGER, duration INTEGER, at INTEGER)",
        )
        // Watch-history columns (Decision 078 parity), additive migration:
        // ALTER TABLE throws when the column exists — swallowed on purpose.
        for (col in listOf(
            "ALTER TABLE progress ADD COLUMN firstAt INTEGER DEFAULT 0",
            "ALTER TABLE progress ADD COLUMN plays INTEGER DEFAULT 1",
            "ALTER TABLE progress ADD COLUMN everDone INTEGER DEFAULT 0",
        )) {
            try { connection.execSQL(col) } catch (_: Exception) {}
        }
        // Playlists (personalization wave): archiveIDs newline-joined — no JSON
        // dependency in this store, ids never contain newlines.
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS playlists (" +
                "id TEXT PRIMARY KEY, name TEXT, ids TEXT, " +
                "createdAt INTEGER, modifiedAt INTEGER)",
        )
        try { connection.execSQL("ALTER TABLE playlists ADD COLUMN sortIndex INTEGER") } catch (_: Exception) {}
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS channels (" +
                "id TEXT PRIMARY KEY, name TEXT, genre TEXT, " +
                "contentType TEXT, decade INTEGER, createdAt INTEGER)",
        )
        try { connection.execSQL("ALTER TABLE channels ADD COLUMN playlistID TEXT") } catch (_: Exception) {}
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS channel_order (k TEXT PRIMARY KEY, ids TEXT, at INTEGER)",
        )
        // Deletion markers for cross-device sync (Decision 028 / the Apple
        // #84 lesson): without a tombstone, a favorite removed here is
        // resurrected by the next pull from a device that still has it.
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS tombstones (" +
                "kind TEXT, id TEXT, at INTEGER, PRIMARY KEY (kind, id))",
        )
        // Clip Studio exports (CREATE-STUDIO-PLAN §3). Mirrors VideoClip.
        connection.execSQL(
            "CREATE TABLE IF NOT EXISTS clips (" +
                "id TEXT PRIMARY KEY, sourceArchiveID TEXT, sourceTitle TEXT, " +
                "inSeconds REAL, durationSeconds REAL, aspect TEXT, format TEXT, " +
                "caption TEXT, renderFilename TEXT, createdAt INTEGER)",
        )
    }

    // --- favorites ---

    suspend fun favoriteIDs(): List<String> = dbCall {
        query("SELECT id FROM favorites ORDER BY addedAt DESC") { it.getText(0) }
    }

    suspend fun isFavorite(id: String): Boolean = dbCall {
        query("SELECT 1 FROM favorites WHERE id = ?", listOf(id)) { true }.isNotEmpty()
    }

    suspend fun toggleFavorite(id: String): Boolean {
        val nowFavorite = dbCall {
            val exists = query("SELECT 1 FROM favorites WHERE id = ?", listOf(id)) { true }.isNotEmpty()
            val now = System.currentTimeMillis()
            if (exists) {
                exec("DELETE FROM favorites WHERE id = ?", listOf(id))
                exec("INSERT OR REPLACE INTO tombstones (kind, id, at) VALUES ('fav', ?, ?)", listOf(id, now))
            } else {
                exec(
                    "INSERT OR REPLACE INTO favorites (id, addedAt) VALUES (?, ?)",
                    listOf(id, now),
                )
                exec("DELETE FROM tombstones WHERE kind = 'fav' AND id = ?", listOf(id))
            }
            !exists
        }
        _changes.value += 1
        return nowFavorite
    }

    // --- watch progress ---

    /** With no space left the place in the film is not kept, and the film goes on: these writes
     *  come from the player, where the error would close the app. */
    private suspend fun playingOn(write: () -> Unit) {
        try {
            dbCall(write)
        } catch (e: android.database.SQLException) {
            android.util.Log.w("AWPLAY", "place not saved", e)
        }
    }

    // ONE write path with history semantics (Decision 078): first-watch
    // date, session counting (>6h gap = new session), durable everCompleted.
    /** `notify = false` writes without bumping `changes`: the player's
     *  periodic save, so playing a film does not re-query every screen and
     *  schedule a Drive round trip every five seconds (I2). */
    suspend fun saveProgress(id: String, positionMs: Long, durationMs: Long, notify: Boolean = true) {
        if (durationMs <= 0) return
        val now = System.currentTimeMillis()
        playingOn {
            val prior = query(
                "SELECT at, firstAt, plays, everDone FROM progress WHERE id = ?", listOf(id),
            ) { Triple(it.getLong(0), it.getLong(1) to it.getLong(2), it.getLong(3)) }.firstOrNull()
            val lastAt = prior?.first ?: 0L
            val firstAt = prior?.second?.first?.takeIf { it > 0 } ?: (prior?.first ?: now)
            var plays = (prior?.second?.second ?: 1L).coerceAtLeast(1)
            if (prior != null && now - lastAt > 6 * 3600_000L) plays += 1
            val done = if ((prior?.third ?: 0L) != 0L ||
                positionMs >= durationMs * 95 / 100) 1L else 0L
            exec(
                "INSERT OR REPLACE INTO progress " +
                    "(id, position, duration, at, firstAt, plays, everDone) " +
                    "VALUES (?, ?, ?, ?, ?, ?, ?)",
                listOf(id, positionMs, durationMs, now, firstAt, plays, done),
            )
        }
        if (notify) _changes.value += 1
    }

    /**
     * Put a title into the watch HISTORY without a resume position — the
     * Apple `historyOnly` write (Decision 078). An ephemeral lineup (Party
     * Play, a channel) never persists WHERE the viewer was, because those
     * positions filled Continue Watching with cartoons a party had shown the
     * room; but it does belong in the record of what was watched. A prior
     * resume position is kept, so calling this on a film mid-resume loses
     * nothing. `isResumable` requires position > 0, so a fresh row here never
     * reaches Continue Watching.
     */
    suspend fun recordHistory(id: String, durationMs: Long) {
        val now = System.currentTimeMillis()
        playingOn {
            val prior = query(
                "SELECT position, duration, at, firstAt, plays, everDone FROM progress WHERE id = ?",
                listOf(id),
            ) { listOf(it.getLong(0), it.getLong(1), it.getLong(2), it.getLong(3), it.getLong(4), it.getLong(5)) }
                .firstOrNull()
            val lastAt = prior?.get(2) ?: 0L
            val firstAt = prior?.get(3)?.takeIf { it > 0 } ?: (prior?.get(2) ?: now)
            var plays = (prior?.get(4) ?: 1L).coerceAtLeast(1)
            if (prior != null && now - lastAt > 6 * 3600_000L) plays += 1
            exec(
                "INSERT OR REPLACE INTO progress " +
                    "(id, position, duration, at, firstAt, plays, everDone) " +
                    "VALUES (?, ?, ?, ?, ?, ?, ?)",
                listOf(id, prior?.get(0) ?: 0L, prior?.get(1)?.takeIf { it > 0 } ?: durationMs,
                       now, firstAt, plays, prior?.get(5) ?: 0L),
            )
        }
        _changes.value += 1
    }

    /**
     * Remove a title from the watch history (owner, 2026-09-29: "You should be
     * able to remove items from history if you want"). Its resume position
     * goes with it. The "wp" stone is Apple's key for the same act, so the
     * removal reaches every device; watching the title again writes a newer
     * `at` and it returns.
     */
    suspend fun removeFromHistory(id: String) {
        dbCall {
            exec("DELETE FROM progress WHERE id = ?", listOf(id))
            exec("INSERT OR REPLACE INTO tombstones (kind, id, at) VALUES ('wp', ?, ?)",
                 listOf(id, System.currentTimeMillis()))
        }
        _changes.value += 1
    }

    /** Sync's side of [removeFromHistory]: the row only. */
    suspend fun removeProgressRaw(id: String) = dbCall {
        exec("DELETE FROM progress WHERE id = ?", listOf(id))
    }

    suspend fun progressFor(id: String): WatchProgress? = dbCall {
        query(
            "SELECT id, position, duration, at, firstAt, plays, everDone " +
                "FROM progress WHERE id = ?", listOf(id),
        ) {
            WatchProgress(it.getText(0), it.getLong(1), it.getLong(2), it.getLong(3),
                          it.getLong(4), it.getLong(5).toInt(), it.getLong(6) != 0L)
        }.firstOrNull()
    }

    /** Raw upsert for the Drive-sync merge: writes exactly what the merge
     *  decided, no session semantics re-applied. */
    suspend fun putProgressRaw(
        id: String, positionMs: Long, durationMs: Long,
        at: Long, firstAt: Long, plays: Int, everDone: Boolean,
    ) {
        dbCall {
            exec(
                "INSERT OR REPLACE INTO progress " +
                    "(id, position, duration, at, firstAt, plays, everDone) " +
                    "VALUES (?, ?, ?, ?, ?, ?, ?)",
                listOf(id, positionMs, durationMs, at, firstAt, plays.toLong(),
                       if (everDone) 1L else 0L),
            )
        }
    }

    /** The complete watch record, newest first (Decision 078 parity). */
    suspend fun history(limit: Int = 500): List<WatchProgress> = dbCall {
        query(
            "SELECT id, position, duration, at, firstAt, plays, everDone " +
                "FROM progress ORDER BY at DESC LIMIT ?", listOf(limit),
        ) {
            WatchProgress(it.getText(0), it.getLong(1), it.getLong(2), it.getLong(3),
                          it.getLong(4), it.getLong(5).toInt(), it.getLong(6) != 0L)
        }
    }

    /** Resumable items, most recent first — the Continue Watching source. */
    suspend fun continueWatching(limit: Int = 30): List<WatchProgress> = dbCall {
        query(CONTINUE_WATCHING_SQL, listOf(limit.toLong())) {
            WatchProgress(it.getText(0), it.getLong(1), it.getLong(2), it.getLong(3))
        }
    }

    // --- playlists ---

    /** Every playlist, in My Order (PlaylistOrder.inMyOrder). */
    suspend fun playlists(): List<UserPlaylist> = PlaylistOrder.inMyOrder(dbCall {
        query("SELECT id, name, ids, createdAt, modifiedAt, sortIndex FROM playlists") {
            UserPlaylist(
                id = it.getText(0),
                name = it.getText(1),
                archiveIDs = it.getText(2).split('\n').filter { id -> id.isNotEmpty() },
                createdAt = it.getLong(3),
                modifiedAt = it.getLong(4),
                sortIndex = if (it.isNull(5)) null else it.getLong(5).toInt(),
            )
        }
    })

    suspend fun createPlaylist(name: String, firstID: String? = null) {
        val now = System.currentTimeMillis()
        dbCall {
            exec(
                "INSERT OR REPLACE INTO playlists (id, name, ids, createdAt, modifiedAt) VALUES (?, ?, ?, ?, ?)",
                listOf("pl-" + now.toString(36), name, firstID ?: "", now, now),
            )
        }
        _changes.value += 1
    }

    /**
     * Create a playlist holding a WHOLE list at once — what importing a shared
     * link needs. `createPlaylist` above takes a single first id because every
     * other caller starts a playlist from one film's Detail page.
     *
     * The ids are stored newline-separated, the same shape every other write
     * here uses (see togglePlaylistItem below).
     */
    suspend fun createPlaylist(name: String, archiveIDs: List<String>) {
        val now = System.currentTimeMillis()
        dbCall {
            exec(
                "INSERT OR REPLACE INTO playlists (id, name, ids, createdAt, modifiedAt) VALUES (?, ?, ?, ?, ?)",
                listOf("pl-" + now.toString(36), name, archiveIDs.joinToString("\n"), now, now),
            )
        }
        _changes.value += 1
    }

    /** Add/remove an item; returns true when the item is now IN the playlist. */
    suspend fun togglePlaylistItem(playlistID: String, archiveID: String): Boolean {
        val added = dbCall {
            val ids = query("SELECT ids FROM playlists WHERE id = ?", listOf(playlistID)) { it.getText(0) }
                .firstOrNull()?.split('\n')?.filter { it.isNotEmpty() }?.toMutableList()
                ?: return@dbCall false
            val adding = !ids.remove(archiveID)
            if (adding) ids.add(archiveID)
            exec(
                "UPDATE playlists SET ids = ?, modifiedAt = ? WHERE id = ?",
                listOf(ids.joinToString("\n"), System.currentTimeMillis(), playlistID),
            )
            adding
        }
        _changes.value += 1
        return added
    }

    suspend fun renamePlaylist(playlistID: String, name: String) {
        dbCall {
            exec("UPDATE playlists SET name = ?, modifiedAt = ? WHERE id = ?",
                 listOf(name, System.currentTimeMillis(), playlistID))
        }
        _changes.value += 1
    }

    /** Replace a playlist's films (a removal or a move), keeping its place. */
    suspend fun setPlaylistItems(playlistID: String, archiveIDs: List<String>) {
        dbCall {
            exec("UPDATE playlists SET ids = ?, modifiedAt = ? WHERE id = ?",
                 listOf(archiveIDs.joinToString("\n"), System.currentTimeMillis(), playlistID))
        }
        _changes.value += 1
    }

    /** Give the lists, in the order the viewer arranged, their places. */
    suspend fun arrangePlaylists(ordered: List<UserPlaylist>) {
        val changed = PlaylistOrder.arrange(ordered, System.currentTimeMillis())
        if (changed.isEmpty()) return
        dbCall {
            for (p in changed) exec("UPDATE playlists SET sortIndex = ?, modifiedAt = ? WHERE id = ?",
                                    listOf(p.sortIndex, p.modifiedAt, p.id))
        }
        _changes.value += 1
    }

    suspend fun deletePlaylist(playlistID: String) {
        dbCall {
            exec("DELETE FROM playlists WHERE id = ?", listOf(playlistID))
            exec("INSERT OR REPLACE INTO tombstones (kind, id, at) VALUES ('pl', ?, ?)",
                 listOf(playlistID, System.currentTimeMillis()))
        }
        _changes.value += 1
    }

    /** tvOS Detail parity: mark a title watched/unwatched without playing it.
     *  Preserves any existing resume position; clearing also clears everDone. */
    suspend fun setWatched(archiveID: String, watched: Boolean) {
        val now = System.currentTimeMillis()
        dbCall {
            val existing = query(
                "SELECT position, duration, at, firstAt, plays FROM progress WHERE id = ?",
                listOf(archiveID),
            ) { c -> listOf(c.getLong(0), c.getLong(1), c.getLong(2), c.getLong(3), c.getLong(4)) }
                .firstOrNull()
            val (pos0, dur, _, firstAt, plays) = existing ?: listOf(0L, 0L, now, now, 0L)
            val (pos, at) = markedProgress(watched, pos0, dur, now)
            exec(
                "INSERT OR REPLACE INTO progress (id, position, duration, at, firstAt, plays, everDone) " +
                    "VALUES (?, ?, ?, ?, ?, ?, ?)",
                listOf(archiveID, pos, dur, at, firstAt, plays, if (watched) 1 else 0),
            )
        }
        _changes.value += 1
    }

    companion object {
        /**
         * `WatchProgress.isResumable`, asked in SQL. It was read as the newest
         * `limit * 4` rows filtered in Kotlin, so a history with many finished
         * or merely recorded films (recordHistory writes position 0) pushed
         * every resumable film out of the window and the row came back empty.
         */
        const val CONTINUE_WATCHING_SQL =
            "SELECT id, position, duration, at FROM progress " +
                "WHERE position > 2000 AND duration > 0 AND position < duration * 95 / 100 " +
                "ORDER BY at DESC LIMIT ?"

        /**
         * Marking and un-marking are both the viewer's edit, stamped now: under
         * the old stamp the flag never reached a device holding the same row.
         */
        fun markedProgress(watched: Boolean, positionMs: Long, durationMs: Long, now: Long): Pair<Long, Long> =
            if (watched) positionMs to now else unmarkedProgress(positionMs, durationMs, now)

        /**
         * An un-mark: a position at 95% or more still reads as watched
         * (isWatched, completedIDs), so it starts over, and the record is
         * stamped now so the sync merge lets this edit win over older copies.
         */
        fun unmarkedProgress(positionMs: Long, durationMs: Long, now: Long): Pair<Long, Long> {
            val complete = durationMs > 0 && positionMs >= durationMs * 95 / 100
            return (if (complete) 0L else positionMs) to now
        }

        /**
         * The merged "ever completed" flag. It was a union, so an un-mark
         * (Mark Unwatched) came back on the next sync. When both records carry
         * the flag the newer one wins; every writer keeps the flag it already
         * has, so a newer false is an un-mark. A record without the field (an
         * older writer) only ever adds (Decision 078).
         */
        fun mergedEverDone(mineDone: Boolean?, mineAt: Long, cloudDone: Boolean?, cloudAt: Long): Boolean {
            if (mineDone == null) return cloudDone == true
            if (cloudDone == null) return mineDone
            return if (cloudAt > mineAt) cloudDone else mineDone
        }
    }

    suspend fun isWatched(archiveID: String): Boolean = dbCall {
        query(
            "SELECT everDone = 1 OR (duration > 0 AND position >= duration * 95 / 100) " +
                "FROM progress WHERE id = ?",
            listOf(archiveID),
        ) { it.getLong(0) == 1L }.firstOrNull() ?: false
    }

    /** Completed (>=95%) archiveIDs — the hide-watched source. */
    suspend fun completedIDs(): Set<String> = dbCall {
        query(
            "SELECT id FROM progress WHERE everDone = 1 " +
                "OR (duration > 0 AND position >= duration * 95 / 100)",
        ) { it.getText(0) }.toSet()
    }

    // --- user channels ---

    suspend fun userChannels(): List<UserChannelRec> = dbCall {
        query("SELECT id, name, genre, contentType, decade, createdAt, playlistID FROM channels ORDER BY createdAt DESC") {
            UserChannelRec(
                id = it.getText(0), name = it.getText(1),
                genre = if (it.isNull(2)) null else it.getText(2),
                contentType = if (it.isNull(3)) null else it.getText(3),
                decade = if (it.isNull(4)) null else it.getLong(4).toInt(),
                createdAt = it.getLong(5),
                playlistID = if (it.isNull(6)) null else it.getText(6).takeIf { s -> s.isNotEmpty() },
            )
        }
    }

    suspend fun createUserChannel(name: String, genre: String?, contentType: String?, decade: Int?,
                                  playlistID: String? = null): String {
        val now = System.currentTimeMillis()
        val fromList = playlistID != null
        dbCall {
            exec(
                "INSERT OR REPLACE INTO channels (id, name, genre, contentType, decade, createdAt, playlistID) " +
                    "VALUES (?, ?, ?, ?, ?, ?, ?)",
                listOf("uc-" + now.toString(36), name,
                       if (fromList) null else genre, if (fromList) null else contentType,
                       if (fromList) null else decade, now, playlistID),
            )
        }
        _changes.value += 1
        return "uc-" + now.toString(36)
    }

    // --- channel order ---

    suspend fun channelOrder(): ChannelOrder? = dbCall {
        query("SELECT ids, at FROM channel_order WHERE k = 'order'") {
            ChannelOrder(it.getText(0).split('\n').filter { id -> id.isNotEmpty() }, it.getLong(1))
        }.firstOrNull()
    }

    /** Stores the guide's full order as the viewer left it. */
    suspend fun saveChannelOrder(ids: List<String>) {
        putChannelOrderRaw(ChannelOrder(ids, System.currentTimeMillis()))
        _changes.value += 1
    }

    suspend fun putChannelOrderRaw(o: ChannelOrder) = dbCall {
        exec("INSERT OR REPLACE INTO channel_order (k, ids, at) VALUES ('order', ?, ?)",
             listOf(o.ids.joinToString("\n"), o.at))
    }

    suspend fun deleteUserChannel(id: String) {
        dbCall {
            exec("DELETE FROM channels WHERE id = ?", listOf(id))
            exec("INSERT OR REPLACE INTO tombstones (kind, id, at) VALUES ('ch', ?, ?)",
                 listOf(id, System.currentTimeMillis()))
        }
        _changes.value += 1
    }

    // --- sync seams (app.archivewatch.android.sync.DriveSync) ---
    //
    // Raw reads and writes for the merge: they write exactly what the merge
    // decided and bump `changes` ONCE via [endRemoteApply], so screens refresh
    // but the sync's own writes never re-trigger a sync.

    data class Tombstone(val kind: String, val id: String, val at: Long)

    suspend fun favoritesWithTime(): List<Pair<String, Long>> = dbCall {
        query("SELECT id, addedAt FROM favorites") { it.getText(0) to it.getLong(1) }
    }

    suspend fun tombstones(): List<Tombstone> = dbCall {
        query("SELECT kind, id, at FROM tombstones") { Tombstone(it.getText(0), it.getText(1), it.getLong(2)) }
    }

    suspend fun putFavoriteRaw(id: String, addedAt: Long) = dbCall {
        exec("INSERT OR REPLACE INTO favorites (id, addedAt) VALUES (?, ?)", listOf(id, addedAt))
        exec("DELETE FROM tombstones WHERE kind = 'fav' AND id = ?", listOf(id))
    }

    suspend fun removeFavoriteRaw(id: String) = dbCall {
        exec("DELETE FROM favorites WHERE id = ?", listOf(id))
    }

    suspend fun putPlaylistRaw(p: UserPlaylist) = dbCall {
        exec(
            "INSERT OR REPLACE INTO playlists (id, name, ids, createdAt, modifiedAt, sortIndex) VALUES (?, ?, ?, ?, ?, ?)",
            listOf(p.id, p.name, p.archiveIDs.joinToString("\n"), p.createdAt, p.modifiedAt, p.sortIndex),
        )
        exec("DELETE FROM tombstones WHERE kind = 'pl' AND id = ?", listOf(p.id))
    }

    suspend fun removePlaylistRaw(id: String) = dbCall {
        exec("DELETE FROM playlists WHERE id = ?", listOf(id))
    }

    suspend fun putChannelRaw(c: UserChannelRec) = dbCall {
        exec(
            "INSERT OR REPLACE INTO channels (id, name, genre, contentType, decade, createdAt, playlistID) " +
                "VALUES (?, ?, ?, ?, ?, ?, ?)",
            listOf(c.id, c.name, c.genre, c.contentType, c.decade, c.createdAt, c.playlistID),
        )
        exec("DELETE FROM tombstones WHERE kind = 'ch' AND id = ?", listOf(c.id))
    }

    suspend fun removeChannelRaw(id: String) = dbCall {
        exec("DELETE FROM channels WHERE id = ?", listOf(id))
    }

    suspend fun putTombstoneRaw(t: Tombstone) = dbCall {
        exec("INSERT OR REPLACE INTO tombstones (kind, id, at) VALUES (?, ?, ?)", listOf(t.kind, t.id, t.at))
    }

    /** One `changes` bump after a merge, tagged so the sync trigger can tell
     *  its own write from the viewer's. */
    @Volatile var lastRemoteApplyChange: Int = -1
        private set
    fun endRemoteApply(wrote: Boolean = true) {
        if (!wrote) return
        _changes.value += 1
        lastRemoteApplyChange = _changes.value
    }

    // --- clips (Clip Studio) ---

    suspend fun clips(): List<VideoClip> = dbCall {
        query(
            "SELECT id, sourceArchiveID, sourceTitle, inSeconds, durationSeconds, " +
                "aspect, format, caption, renderFilename, createdAt " +
                "FROM clips ORDER BY createdAt DESC",
        ) {
            VideoClip(
                id = it.getText(0),
                sourceArchiveID = it.getText(1),
                sourceTitle = it.getText(2),
                inSeconds = it.getDouble(3),
                durationSeconds = it.getDouble(4),
                aspect = it.getText(5),
                format = it.getText(6),
                caption = it.getText(7),
                renderFilename = it.getText(8),
                createdAt = it.getLong(9),
            )
        }
    }

    suspend fun saveClip(
        sourceArchiveID: String,
        sourceTitle: String,
        inSeconds: Double,
        durationSeconds: Double,
        aspect: String,
        format: String,
        caption: String,
        renderFilename: String,
    ) {
        val now = System.currentTimeMillis()
        dbCall {
            exec(
                "INSERT OR REPLACE INTO clips (id, sourceArchiveID, sourceTitle, " +
                    "inSeconds, durationSeconds, aspect, format, caption, " +
                    "renderFilename, createdAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                listOf(
                    "clip-" + now.toString(36), sourceArchiveID, sourceTitle,
                    inSeconds, durationSeconds, aspect, format, caption,
                    renderFilename, now,
                ),
            )
        }
        _changes.value += 1
    }

    suspend fun deleteClip(id: String) {
        dbCall { exec("DELETE FROM clips WHERE id = ?", listOf(id)) }
        _changes.value += 1
    }

    // --- plumbing ---

    private suspend fun <T> dbCall(block: () -> T): T =
        withContext(Dispatchers.IO) { mutex.withLock { block() } }

    private fun exec(sql: String, binds: List<Any?>) {
        val stmt = connection.prepare(sql)
        try {
            bindAll(stmt, binds)
            stmt.step()
        } finally {
            stmt.close()
        }
    }

    private fun <T> query(
        sql: String,
        binds: List<Any?> = emptyList(),
        map: (androidx.sqlite.SQLiteStatement) -> T,
    ): List<T> {
        val out = mutableListOf<T>()
        val stmt = connection.prepare(sql)
        try {
            bindAll(stmt, binds)
            while (stmt.step()) out.add(map(stmt))
        } finally {
            stmt.close()
        }
        return out
    }

    private fun bindAll(stmt: androidx.sqlite.SQLiteStatement, binds: List<Any?>) {
        binds.forEachIndexed { i, value ->
            val idx = i + 1
            when (value) {
                null -> stmt.bindNull(idx)
                is String -> stmt.bindText(idx, value)
                is Int -> stmt.bindLong(idx, value.toLong())
                is Long -> stmt.bindLong(idx, value)
                is Double -> stmt.bindDouble(idx, value)
                else -> stmt.bindText(idx, value.toString())
            }
        }
    }
}
