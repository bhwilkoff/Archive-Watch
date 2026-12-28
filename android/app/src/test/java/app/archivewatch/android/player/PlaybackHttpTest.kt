package app.archivewatch.android.player

import java.io.IOException
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient
import okhttp3.Request
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/** How long a film waits for archive.org. The shared client's 60 s outlasted what the player had in hand. */
class PlaybackHttpTest {
    private val shared = OkHttpClient.Builder().readTimeout(60, TimeUnit.SECONDS).build()

    @Test fun `a connection gone silent is given up while the player still has film`() {
        val c = PlaybackHttp.client(shared)
        assertEquals(30_000, c.readTimeoutMillis)
        FakeArchive(length = 60L * 1024 * 1024, silentAfterMs = 200).use { a ->
            val quick = PlaybackHttp.client(shared, firstByteMs = 5_000, silenceMs = 400)
            quick.newCall(Request.Builder().url(a.url).build()).execute().use { r ->
                val body = r.body.byteStream()
                val buf = ByteArray(8_192)
                body.read(buf)
                Thread.sleep(800)               // the player has enough, and stops reading
                val from = System.nanoTime()
                try { while (body.read(buf) >= 0) Unit; fail("read to the end") } catch (_: IOException) {}
                val waited = (System.nanoTime() - from) / 1_000_000
                assertTrue("waited $waited ms", waited < 3_000)
            }
        }
    }

    /** A cold storage node answers late; giving up on it stopped films from starting at all. */
    @Test fun `a slow first byte is waited for`() {
        FakeArchive(length = 100_000, firstByteMs = 900).use { a ->
            val quick = PlaybackHttp.client(shared, firstByteMs = 5_000, silenceMs = 300)
            repeat(2) {
                quick.newCall(Request.Builder().url(a.url).build()).execute().use { r ->
                    assertEquals(100_000, r.body.bytes().size)
                }
            }
        }
    }
}
