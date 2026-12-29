package app.archivewatch.android.player

import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

/**
 * archive.org as it was measured (Decisions 021, 031, 034), on this machine: one film over ranged
 * requests, on connections that are cut, go silent when nobody reads them, answer late, or slow down.
 */
class FakeArchive(
    val length: Long,
    /** Bytes sent before the connection is dropped; 0 never. */
    val cutAfter: Long = 0,
    /** A reader that stops for this long finds the connection open and silent; 0 never. */
    val silentAfterMs: Long = 0,
    val firstByteMs: Long = 0,
    val status: Int = 206,
    /** Bytes a second, by the place in the film: the clock of a busy computer cannot move the slow stretch. */
    val speed: (Long) -> Long = { Long.MAX_VALUE },
) : AutoCloseable {
    private val server = ServerSocket(0, 50, InetAddress.getLoopbackAddress())
    private val sockets = CopyOnWriteArrayList<Socket>()
    val asked = CopyOnWriteArrayList<Long>()
    val url = "http://127.0.0.1:${server.localPort}/film.mp4"

    init {
        thread(isDaemon = true) {
            while (true) {
                val s = try { server.accept() } catch (_: SocketException) { break }
                sockets += s
                thread(isDaemon = true) { runCatching { s.use(::serve) } }
            }
        }
    }

    private fun serve(s: Socket) {
        s.sendBufferSize = 64 * 1024
        val lines = s.getInputStream().bufferedReader()
        while (true) {
            var from = 0L
            var any = false
            while (true) {
                val l = lines.readLine() ?: return
                if (l.isEmpty()) break
                any = true
                if (l.startsWith("Range:", true)) from = l.substringAfter("bytes=").substringBefore('-').toLong()
            }
            if (!any) return
            asked += from
            if (firstByteMs > 0) Thread.sleep(firstByteMs)
            val out = s.getOutputStream()
            if (status != 206) {
                out.write("HTTP/1.1 $status No\r\nContent-Length: 0\r\n\r\n".toByteArray()); out.flush()
                continue
            }
            out.write(("HTTP/1.1 206 Partial Content\r\nContent-Length: ${length - from}\r\n" +
                "Content-Range: bytes $from-${length - 1}/$length\r\n\r\n").toByteArray())
            var at = from
            var due = System.nanoTime()
            while (at < length) {
                val n = minOf(16_384L, length - at).toInt()
                val before = System.nanoTime()
                out.write(film(at, n))
                val blocked = (System.nanoTime() - before) / 1_000_000
                if (silentAfterMs in 1..blocked) { Thread.sleep(120_000); return }
                at += n
                val rate = speed(at)
                if (rate != Long.MAX_VALUE) {
                    // By the time it is due, so a sleep that runs over is made up, by a tenth of a second at most.
                    due = maxOf(due, System.nanoTime() - 100_000_000) + n * 1_000_000_000L / rate
                    ((due - System.nanoTime()) / 1_000_000).let { if (it > 0) Thread.sleep(it) }
                }
                if (cutAfter > 0 && at - from >= cutAfter) { s.setSoLinger(true, 0); return }
            }
        }
    }

    override fun close() { server.close(); sockets.forEach { runCatching { it.close() } } }

    companion object {
        /** Every byte tells its own place, so a wrong one is seen. */
        fun film(at: Long, n: Int) = ByteArray(n) { i -> byte(at + i) }
        fun byte(at: Long) = (at xor (at shr 8) xor (at shr 16) * 31).toByte()
    }
}
