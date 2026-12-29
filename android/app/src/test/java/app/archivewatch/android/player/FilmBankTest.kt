package app.archivewatch.android.player

import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.nio.file.Files
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Future
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** A film played against an archive.org that behaves as badly as the real one. Fire TV, Decision 212. */
class FilmBankTest {
    private val folder: File = Files.createTempDirectory("bank").toFile()
    private val open = mutableListOf<AutoCloseable>()

    @After fun tidy() { open.forEach { it.close() }; folder.deleteRecursively() }

    private class NotFound : IOException("404")

    private fun http(url: String, client: OkHttpClient) = object : FilmSource {
        private var response: Response? = null
        override fun open(position: Long): Long {
            val r = client.newCall(Request.Builder().url(url).header("Range", "bytes=$position-").build()).execute()
            response = r
            if (r.code == 404) throw NotFound()
            return position + r.body.contentLength()
        }
        override fun read(into: ByteArray, offset: Int, length: Int) = response!!.body.byteStream().read(into, offset, length)
        override fun close() { response?.close(); response = null }
    }

    private fun archive(a: FakeArchive) = a.also { open += it }

    private fun bank(a: FakeArchive, capacity: Long = 64 * MB, firstAhead: Long = 48 * MB, silenceMs: Long = 300): FilmBank {
        val client = PlaybackHttp.client(OkHttpClient(), silenceMs = silenceMs)
        return FilmBank(folder, capacity, { it is NotFound }, firstAhead, retryMs = { 10 }) { http(a.url, client) }
            .also { b -> synchronized(open) { open += AutoCloseable { b.close() } } }
    }

    /** One load of the player's: where it is, and what it reads next. */
    private class Load(val bank: FilmBank, var at: Long = 0) {
        init { bank.open(at) }
        fun read(into: ByteArray, offset: Int = 0, n: Int = into.size) = bank.read(at, into, offset, n).also { if (it > 0) at += it }
    }

    private fun take(b: FilmBank, from: Long, n: Int): ByteArray {
        val load = Load(b, from)
        val out = ByteArray(n)
        var got = 0
        while (got < n) { val r = load.read(out, got, n - got); if (r < 0) break; got += r }
        return out.copyOf(got)
    }

    @Test(timeout = 20_000) fun `a film whose connection keeps dropping arrives whole and in order`() {
        val a = archive(FakeArchive(length = 9 * MB + 777, cutAfter = 700_000))
        assertArrayEquals(FakeArchive.film(0, a.length.toInt()), take(bank(a), 0, a.length.toInt() + 10))
        assertTrue("asked ${a.asked.size} times", a.asked.size > 10)
    }

    /** The ring is smaller than the film, so every byte is written over some other one. */
    @Test(timeout = 20_000) fun `a film bigger than the space for it arrives whole, and seeks land on the right bytes`() {
        val a = archive(FakeArchive(length = 24 * MB, cutAfter = 5 * MB))
        val b = bank(a, capacity = 2 * MB + 4_321)
        assertArrayEquals(FakeArchive.film(0, a.length.toInt()), take(b, 0, a.length.toInt()))
        for (place in listOf(20 * MB, 3 * MB, 3 * MB + 50_000, 17, 24 * MB - 10)) {
            val n = minOf(400_000, a.length - place).toInt()
            assertArrayEquals("at $place", FakeArchive.film(place, n), take(b, place, n))
        }
        assertEquals("nothing is left on the storage", 0, folder.listFiles()!!.size)
    }

    @Test(timeout = 20_000) fun `a few seconds back is played from storage`() {
        val a = archive(FakeArchive(length = 8 * MB))
        val b = bank(a)
        take(b, 0, 6 * MB.toInt())
        val asked = a.asked.size
        assertArrayEquals(FakeArchive.film(2 * MB, 500_000), take(b, 2 * MB, 500_000))
        assertEquals(asked, a.asked.size)
    }

    /**
     * The report: fine for a while, then a stop every 15 seconds, at 360p too. The film needs 2 MB/s;
     * archive.org gives 40 for the first 9 MB, then 1. Holding what a stick's memory
     * holds, the picture stops again and again. With the film ahead on storage it does not.
     */
    @Test(timeout = 60_000) fun `a long slow stretch is not seen by the viewer`() {
        val slow = { at: Long -> if (at < 9 * MB) 40 * MB else MB }
        val length = 14 * MB
        // Side by side: each plays seven seconds of film.
        fun stops(source: (FakeArchive) -> ((ByteArray) -> Int)): Future<Int> {
            val a = FakeArchive(length, speed = slow).also { synchronized(open) { open += it } }
            return CompletableFuture.supplyAsync { Viewer(rate = 2 * MB, memory = 2 * MB, length, source(a)).watch() }
        }
        val before = stops { a -> http(a.url, OkHttpClient()).let { it.open(0); { buf -> it.read(buf, 0, buf.size) } } }
        val now = stops { a -> Load(bank(a)).let { { buf -> it.read(buf) } } }
        assertTrue("memory alone should have stopped, or this shows nothing: ${before.get()}", before.get() >= 2)
        assertEquals(0, now.get())
    }

    /** archive.org drops a connection nobody reads. The bank hangs up instead, so it never meets one. */
    @Test(timeout = 30_000) fun `with enough ahead it hangs up, and asks again from the next byte`() {
        val a = archive(FakeArchive(length = 40 * MB, silentAfterMs = 250))
        val b = bank(a, firstAhead = 4 * MB, silenceMs = 5_000)
        val load = Load(b)
        waitFor { b.ahead >= 4 * MB }
        Thread.sleep(600)
        assertTrue("held ${b.ahead}", b.ahead < 5 * MB)
        var slowest = 0L
        val buf = ByteArray(64 * 1024)
        var at = 0L
        while (at < 12 * MB) {
            val t = System.nanoTime()
            val n = load.read(buf)
            slowest = maxOf(slowest, (System.nanoTime() - t) / 1_000_000)
            assertEquals(FakeArchive.byte(at), buf[0]); at += n
            if (at % (4 * MB) < n) Thread.sleep(300)
        }
        assertTrue("a read waited $slowest ms", slowest < 2_000)
        assertTrue("it never rested: ${a.asked}", a.asked.size > 1)
        assertEquals("asked for the same bytes twice", a.asked.sorted(), a.asked.toList())
    }

    @Test(timeout = 20_000) fun `off screen it stops asking, and comes back`() {
        val a = archive(FakeArchive(length = 40 * MB, speed = { 20 * MB }))
        val b = bank(a)
        b.open(0)
        waitFor { b.ahead > MB }
        b.hold(true)
        Thread.sleep(150)
        val held = b.ahead
        Thread.sleep(300)
        assertEquals(held, b.ahead)
        b.hold(false)
        waitFor { b.ahead > held + MB }
    }

    /** ExoPlayer cancels a load by interrupting its thread, on every seek. */
    @Test(timeout = 20_000) fun `an interrupted read does not break the next one`() {
        val a = archive(FakeArchive(length = 6 * MB, speed = { 3 * MB }))
        val b = bank(a)
        repeat(8) { i ->
            var thrown: Throwable? = null
            val t = thread {
                try { val buf = ByteArray(300_000); val l = Load(b, i * 100_000L); while (true) if (l.read(buf) < 0) break }
                catch (e: Throwable) { thrown = e }
            }
            Thread.sleep(40)
            t.interrupt(); t.join()
            assertTrue("$thrown", thrown == null || thrown is InterruptedIOException)
        }
        assertArrayEquals(FakeArchive.film(5 * MB, 200_000), take(b, 5 * MB, 200_000))
    }

    /** A load the player has given up may still be reading while the next one starts. */
    @Test(timeout = 20_000) fun `two loads at once never get each other's bytes`() {
        val b = bank(archive(FakeArchive(length = 24 * MB)), capacity = 2 * MB + 4_321)
        val wrong = java.util.concurrent.atomic.AtomicInteger()
        val right = AtomicLong()
        List(2) { who ->
            thread {
                val random = java.util.Random(who.toLong())
                repeat(150) {
                    val buf = ByteArray(1 + random.nextInt(90_000))
                    try {
                        val load = Load(b, (random.nextDouble() * 3 * MB).toLong() + who * 2 * MB)
                        repeat(8) {
                            val from = load.at
                            val n = load.read(buf)
                            for (i in 0 until n) if (buf[i] != FakeArchive.byte(from + i)) { wrong.incrementAndGet(); break }
                            right.addAndGet(n.toLong())
                        }
                    } catch (_: IOException) {}                 // told to ask again
                }
            }
        }.forEach { it.join() }
        assertEquals(0, wrong.get())
        assertTrue("only ${right.get()} bytes came", right.get() > 2 * MB)
    }

    /** Seen on a Mac once in three runs: the old load was past its check when a jump back reused the file under it. */
    @Test(timeout = 20_000) fun `a jump back while a read is on its way to the file never gives it the new bytes`() {
        val b = bank(archive(FakeArchive(length = 24 * MB)), capacity = 2 * MB + 4_321)
        b.open(5 * MB)
        waitFor { b.ahead > MB }
        val file = FilmBank::class.java.getDeclaredField("readLock").apply { isAccessible = true }.get(b)
        val place = 5 * MB + 100_000
        val got = CompletableFuture<Int>()
        val buf = ByteArray(50_000)
        val old = thread(start = false) { try { got.complete(b.read(place, buf, 0, buf.size)) } catch (e: IOException) { got.completeExceptionally(e) } }
        synchronized(file) {
            old.start()
            waitFor { old.state == Thread.State.BLOCKED }
            b.open(3 * MB)
            waitFor { b.ahead > MB }                // the ring puts 3 MB and 5 MB in nearly the same place
        }
        old.join()
        if (!got.isCompletedExceptionally) assertArrayEquals(FakeArchive.film(place, got.get()), buf.copyOf(got.get()))
    }

    /** Another copy is looked for at once (Decision 077), so a file that is not there must say so. */
    @Test(timeout = 5_000) fun `a film that is not there is said at once, as itself`() {
        val b = bank(archive(FakeArchive(length = MB, status = 404)))
        try { b.open(0); fail("opened") } catch (_: NotFound) {}
        try { b.open(0); fail("opened again") } catch (_: NotFound) {}
    }

    /** The player has its own patience and its own message, and it needs to hear. */
    @Test(timeout = 10_000) fun `a dead network is told once nothing is left, not before`() {
        val a = archive(FakeArchive(length = 20 * MB, speed = { 30 * MB }))
        val b = bank(a)
        val load = Load(b)
        waitFor { b.ahead > 3 * MB }
        a.close()
        val buf = ByteArray(64 * 1024)
        var got = 0L
        try { while (true) got += load.read(buf) } catch (e: IOException) { assertFalse(e is BankStorageException) }
        assertTrue("only $got played", got > 3 * MB)
    }

    @Test fun `a full stick keeps the film in memory, and a roomy one is not filled`() {
        val gb = 1024 * MB
        assertEquals(0, FilmBank.room(700 * MB))
        assertEquals(300 * MB, FilmBank.room(1200 * MB))
        assertEquals(gb, FilmBank.room(9 * gb))
        assertEquals(0, FilmBank.room(0))
    }

    private fun waitFor(what: () -> Boolean) { while (!what()) Thread.sleep(5) }

    /** Plays [rate] bytes a second out of [memory], as ExoPlayer does, and counts the stops. */
    private class Viewer(val rate: Long, val memory: Long, val length: Long, val source: (ByteArray) -> Int) {
        private val loaded = AtomicLong()
        private val played = AtomicLong()

        fun watch(): Int {
            thread(isDaemon = true) {
                val buf = ByteArray(64 * 1024)
                while (true) {
                    while (loaded.get() - played.get() > memory) Thread.sleep(2)
                    val n = source(buf)
                    if (n < 0) break
                    loaded.addAndGet(n.toLong())
                }
            }
            var stops = 0
            var playing = false
            var began = false
            var last = System.nanoTime()
            while (played.get() < length) {
                Thread.sleep(5)
                val now = System.nanoTime()
                val step = rate * (now - last) / 1_000_000_000
                last = now
                val ready = loaded.get() - played.get()
                if (!playing) { if (ready >= rate / 4 || loaded.get() >= length) { playing = true; began = true }; continue }
                if (ready < step && loaded.get() < length) { playing = false; if (began) stops++; continue }
                played.addAndGet(minOf(step, ready))
            }
            return stops
        }
    }

    private companion object { const val MB = FilmBank.MB }
}
