package app.archivewatch.android.player

import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.io.RandomAccessFile

/** One film's bytes, from wherever they come. One thread at a time uses it. */
interface FilmSource {
    /** Starts at [position]. The film's whole length, or -1 when the server does not say. */
    fun open(position: Long): Long

    /** Some bytes, or -1 at the end. */
    fun read(into: ByteArray, offset: Int, length: Int): Int

    fun close()
}

/** Storage failed, not the network: the film goes on without the bank. */
class BankStorageException(cause: IOException) : IOException("film bank: storage failed", cause)

/**
 * The film ahead of the viewer, kept on the television's storage (Decision 212).
 *
 * A stick gives an app so little memory that the player can hold only a couple of minutes, and
 * archive.org is sometimes slower than the film for much longer than that. Its own thread reads
 * the film as fast as archive.org sends it, so a slow stretch is met with what was saved
 * before it.
 *
 * The thread never sits on an open connection: archive.org drops one that nobody reads
 * (Decision 021). When there is enough ahead it hangs up, and asks again from the next byte
 * once a quarter of the room is free. A drop is asked again from the exact byte, and the
 * player is told only when it has nothing left to play.
 *
 * The file is a ring of [capacity] bytes, deleted while it is open, so the space comes back
 * even when the app is killed.
 */
class FilmBank(
    folder: File,
    private val capacity: Long,
    private val fatal: (IOException) -> Boolean = { false },
    /** Kept ahead at the start; [EARNED] more for every byte watched, so a film that is
     *  opened and left does not cost archive.org a whole film. */
    private val firstAhead: Long = 48L * MB,
    private val retryMs: (Int) -> Long = { (250L * it).coerceAtMost(2_000L) },
    private val newSource: () -> FilmSource,
) {
    @Suppress("PLATFORM_CLASS_MAPPED_TO_KOTLIN") private val lock = Object()     // wait and notify
    private val writeLock = Any()
    private val readLock = Any()
    private val writer: RandomAccessFile
    private val reader: RandomAccessFile

    // All under [lock]. The bank holds the film's bytes [start, end).
    private var start = 0L
    private var end = 0L
    private var at = 0L                 // the player's next byte
    private var watched = 0L
    private var length = UNKNOWN
    private var run = 0                 // a seek outside the bank starts a new one
    private var fill = 0                // and empties the file, so a read under way is worth nothing
    private var working = false
    private var failure: IOException? = null
    private var held = false
    private var closed = false

    init {
        folder.mkdirs()
        val file = File.createTempFile("film", null, folder)
        try {
            writer = RandomAccessFile(file, "rw")
            reader = RandomAccessFile(file, "r")
        } finally {
            file.delete()
        }
    }

    /** Bytes saved past the player's place. */
    val ahead: Long get() = synchronized(lock) { (end - at).coerceAtLeast(0) }

    /** Moves to [position]. The bytes left from there, or -1 when nobody knows. */
    fun open(position: Long): Long = synchronized(lock) {
        if (closed) throw IOException("film bank: closed")
        at = position
        failure = null
        // Just past the edge is nearer than a new connection. The oldest piece may be going:
        // one more chunk can be on its way in.
        if (position < maxOf(start, end + CHUNK - capacity) || position > end + NEAR) begin(position)
        else if (!working && end != length) begin(end, keep = true)
        lock.notifyAll()
        while (length == UNKNOWN) await()
        if (length < 0) -1 else (length - position).coerceAtLeast(0)
    }

    /**
     * As [java.io.InputStream.read], from [position]: waits for a byte, and gives what there is.
     * The caller says where it is each time, because a load the player has given up can still be
     * reading when the next one starts, and must not move it.
     */
    fun read(position: Long, into: ByteArray, offset: Int, wanted: Int): Int {
        if (wanted == 0) return 0
        val n: Int
        val from: Int
        synchronized(lock) {
            while (true) {
                if (position < start || position > end + NEAR) throw moved()
                if (position < end) break
                if (length >= 0 && position >= length) return -1
                await()
            }
            at = position
            n = minOf(wanted.toLong(), end - position, capacity - position % capacity).toInt()
            from = fill
        }
        // Not a FileChannel: the player interrupts this thread to cancel a load, and an
        // interrupted channel closes for good.
        synchronized(readLock) {
            try {
                reader.seek(position % capacity)
                reader.readFully(into, offset, n)
            } catch (e: IOException) {
                throw if (synchronized(lock) { closed }) IOException("film bank: closed", e) else BankStorageException(e)
            }
        }
        synchronized(lock) {
            if (from != fill || position < start) throw moved()     // written over while it was read
            at = position + n
            watched += n
            lock.notifyAll()
        }
        return n
    }

    /** Someone else has moved the bank. The player asks again, and is given its place. */
    private fun moved() = IOException("film bank: moved")

    /** Off screen: what is saved stays, and nothing more is asked for. */
    fun hold(on: Boolean) = synchronized(lock) { held = on; lock.notifyAll() }

    fun close() {
        synchronized(lock) {
            if (closed) return
            closed = true
            run++
            lock.notifyAll()
        }
        // The caller is the main thread, and a write may be under way.
        Thread({
            synchronized(writeLock) { runCatching { writer.close() } }
            synchronized(readLock) { runCatching { reader.close() } }
        }, "film-bank-close").start()
    }

    /** Waits for the worker. Told of a failure only here, when the player has nothing to go on with. */
    private fun await() {
        failure?.let { failure = null; throw it }
        if (closed) throw IOException("film bank: closed")
        try { lock.wait() } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
            throw InterruptedIOException()
        }
    }

    private fun begin(position: Long, keep: Boolean = false) {
        if (!keep) { start = position; end = position; fill++ }
        val mine = ++run
        working = true
        Thread({ work(mine) }, "film-bank").apply { isDaemon = true }.start()
    }

    private fun mostAhead() =
        minOf(capacity - capacity / 8 - CHUNK, firstAhead + EARNED * watched)

    private enum class Next { READ, REST, DONE, GONE }

    private fun next(mine: Int, connected: Boolean): Next = when {
        run != mine -> Next.GONE
        length >= 0 && end >= length -> Next.DONE
        held -> Next.REST
        else -> {
            val most = mostAhead()
            if (end - at < (if (connected) most else most - most / 4)) Next.READ else Next.REST
        }
    }

    private fun work(mine: Int) {
        val chunk = ByteArray(CHUNK)
        val source = newSource()
        var connected = false
        var fails = 0
        fun hangUp() { if (connected) { connected = false; runCatching { source.close() } } }
        try {
            while (true) {
                when (synchronized(lock) { next(mine, connected) }) {
                    Next.GONE -> return
                    Next.DONE -> { synchronized(lock) { if (run == mine) working = false }; return }
                    Next.REST -> {
                        hangUp()
                        synchronized(lock) { while (next(mine, false) == Next.REST) lock.wait() }
                    }
                    Next.READ -> try {
                        if (!connected) {
                            val from = synchronized(lock) { end }
                            connected = true
                            val total = source.open(from)
                            synchronized(lock) {
                                if (run != mine) return
                                length = if (total >= 0) total else ENDLESS
                                lock.notifyAll()
                            }
                        }
                        val n = source.read(chunk, 0, chunk.size)
                        if (n < 0) {
                            synchronized(lock) {
                                if (run != mine) return
                                if (length >= 0 && end < length) throw EOFException("film bank: cut short at $end of $length")
                                length = end
                                lock.notifyAll()
                            }
                        } else if (n > 0) {
                            fails = 0
                            if (!save(mine, chunk, n)) return
                        }
                    } catch (e: IOException) {
                        hangUp()
                        val over = e is BankStorageException || fatal(e)
                        fails++
                        synchronized(lock) {
                            if (run != mine) return
                            // One drop is everyday; a second with nothing in between is news.
                            if (over || fails > 1) failure = e
                            if (over) working = false
                            lock.notifyAll()
                            if (over) return
                            val until = System.nanoTime() + retryMs(fails) * 1_000_000
                            while (run == mine) {
                                val left = (until - System.nanoTime()) / 1_000_000
                                if (left <= 0) break
                                lock.wait(left)
                            }
                        }
                    }
                }
            }
        } catch (_: InterruptedException) {
        } finally {
            hangUp()
        }
    }

    /** False when a seek has made these bytes nobody's. */
    private fun save(mine: Int, chunk: ByteArray, n: Int): Boolean = synchronized(writeLock) {
        val from = synchronized(lock) {
            if (run != mine) return false
            failure = null
            // Room first, so the player is never shown bytes that are being written over.
            start = maxOf(start, end + n - capacity)
            end
        }
        try {
            val first = minOf(n.toLong(), capacity - from % capacity).toInt()
            writer.seek(from % capacity)
            writer.write(chunk, 0, first)
            if (first < n) { writer.seek(0); writer.write(chunk, first, n - first) }
        } catch (e: IOException) {
            throw BankStorageException(e)
        }
        synchronized(lock) {
            if (run != mine) return false
            end = from + n
            lock.notifyAll()
        }
        true
    }

    companion object {
        const val MB = 1024L * 1024
        private const val CHUNK = 64 * 1024
        private const val NEAR = 256L * 1024
        private const val EARNED = 4
        private const val UNKNOWN = -2L     // not asked yet
        private const val ENDLESS = -1L     // asked, and the server does not say

        /** What a television can spare for the film ahead: half of what is free past a reserve,
         *  at most [MOST]; 0 when that is too little to help. */
        fun room(freeBytes: Long): Long =
            ((freeBytes - RESERVE) / 2).coerceAtMost(MOST).let { if (it < LEAST) 0 else it }

        // Fire OS and Android call storage low at about 500 MB, and stop installs and updates.
        private const val RESERVE = 600L * MB
        private const val LEAST = 128L * MB
        private const val MOST = 1024L * MB
    }
}
