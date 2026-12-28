package app.archivewatch.android.player

import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit

/**
 * The client a film is read through: the shared one, with a film's patience.
 *
 * archive.org drops a connection the player has stopped reading, often without a word. The
 * shared client waits 60 s before it calls that a failure, and the player starts reading again
 * with 50 s in hand, so the picture stopped before the drop was even noticed. Twelve seconds of
 * silence is a dead connection (Decision 021). The first byte keeps longer: a cold storage node
 * is slow to answer, and giving up on it early once stopped films from starting (Decision 031).
 */
object PlaybackHttp {
    fun client(shared: OkHttpClient, firstByteMs: Long = 30_000, silenceMs: Long = 12_000): OkHttpClient =
        shared.newBuilder()
            .readTimeout(firstByteMs, TimeUnit.MILLISECONDS)
            .addNetworkInterceptor { chain ->
                chain.proceed(chain.request()).also {
                    it.body.source().timeout().timeout(silenceMs, TimeUnit.MILLISECONDS)
                }
            }
            .build()
}
