package app.archivewatch.android.app

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Says why the app stopped answering, in the report Google Play already makes (Decision 205).
 *
 * Play's ANR report is taken after the wait, when the main thread has often moved on, so its
 * largest cluster shows an idle one. This thread asks the main thread for an answer once a
 * second while the app is on screen, and for a process's first 30 seconds. When none comes for [STALL_MS] it writes what it saw into
 * its OWN NAME, because a report lists every thread by name. Nothing is stored or sent: the
 * name holds times and code locations, never a title, a screen's content, or a person.
 */
internal object StallWitness {
    private const val ASK_EVERY_MS = 1_000L
    private const val LOOK_EVERY_MS = 500L
    const val STALL_MS = 2_000L
    /** How long a finished stall stays named: Play's report can be that late. */
    private const val KEEP_MS = 30_000L
    /** A process started in the background (a widget) is never on screen: stop asking. */
    private const val LAUNCH_MS = 30_000L
    const val QUIET = "AW stalls none"

    private val lock = ReentrantLock()
    private val shown = lock.newCondition()
    private var onScreen = false

    fun start() {
        val main = Looper.getMainLooper()
        val handler = if (Build.VERSION.SDK_INT >= 28) Handler.createAsync(main) else Handler(main)
        // Never the reason the app stops: whatever fails in here only ends the watch.
        Thread({ runCatching { watch(main.thread, handler) } }, QUIET).apply { isDaemon = true }.start()
    }

    fun onScreen(now: Boolean) = lock.withLock { onScreen = now; shown.signalAll() }

    private fun watch(main: Thread, handler: Handler) {
        val self = Thread.currentThread()
        val began = SystemClock.uptimeMillis()
        val mainId = android.os.Process.myPid()     // the main thread's id is the process's
        var namedAt = 0L
        while (true) {
            lock.withLock {
                while (!onScreen && SystemClock.uptimeMillis() - began > LAUNCH_MS) {
                    // A stall seen on screen must not be named in a report made hours later.
                    if (namedAt != 0L) { self.name = QUIET; namedAt = 0L }
                    shown.await()
                }
            }
            val answered = java.util.concurrent.CountDownLatch(1)
            val asked = SystemClock.uptimeMillis()
            val before = Cost.of(mainId)
            handler.post { answered.countDown() }
            var stack: Array<StackTraceElement>? = null
            var late = 0L
            while (true) {
                val slept = SystemClock.uptimeMillis()
                val done = answered.await(LOOK_EVERY_MS, TimeUnit.MILLISECONDS)
                val now = SystemClock.uptimeMillis()
                if (!done) late = maxOf(late, now - slept - LOOK_EVERY_MS)
                if (now - asked >= STALL_MS) {
                    if (!done) stack = main.stackTrace
                    self.name = name(now - asked, before, Cost.of(mainId), late, stack ?: emptyArray())
                    namedAt = now
                }
                if (done) break
            }
            if (namedAt != 0L && SystemClock.uptimeMillis() - namedAt > KEEP_MS) { self.name = QUIET; namedAt = 0L }
            Thread.sleep(ASK_EVERY_MS)
        }
    }

    /** What the main thread has used so far: processor time, time queued for a processor
     *  (both in ns, from the kernel's schedstat), and pages it had to fetch from storage. */
    data class Cost(val ran: Long, val queued: Long, val faults: Long) {
        companion object {
            fun of(tid: Int): Cost? = runCatching {
                val sched = File("/proc/self/task/$tid/schedstat").readText().trim().split(' ')
                // The second field, the command, can hold spaces: count from its closing bracket.
                val stat = File("/proc/self/task/$tid/stat").readText().substringAfterLast(')').trim().split(' ')
                Cost(sched[0].toLong(), sched[1].toLong(), stat[9].toLong())
            }.getOrNull()
        }
    }

    /**
     * `AW m62c12q39f21 l0 cd0/o:1 < ri/o:64`: tenths of a second the main thread was gone (m), on a
     * processor (c), and queued for one (q); storage page faults (f); how late this thread itself
     * woke (l: large means the whole process was starved or frozen); then the main thread's own code.
     *
     * No dots: the kernel keeps 15 characters of a thread's name, the first 15 only when it has none,
     * and some of Play's reports carry only those. `tools/stall_name.py` reads it back.
     */
    fun name(gone: Long, before: Cost?, after: Cost?, late: Long, stack: Array<StackTraceElement>): String {
        val cost = if (before == null || after == null) "" else
            "c${(after.ran - before.ran) / 100_000_000}q${(after.queued - before.queued) / 100_000_000}f${after.faults - before.faults}"
        val top = stack.firstOrNull()
        val ours = stack.filterNot { isSystem(it.className) }.take(12)
        val code = (listOfNotNull(top).filter { isSystem(it.className) } + ours)
            .joinToString(" < ") { "${it.className.replace('.', '/')}/${it.methodName}:${it.lineNumber}" }
        return "AW m${gone / 100}$cost l${late / 100} $code".trim().replace('.', '/').replace('@', '/')
    }

    private fun isSystem(c: String) = c.startsWith("android.") || c.startsWith("java.") || c.startsWith("com.android.") ||
        c.startsWith("dalvik.") || c.startsWith("libcore.") || c.startsWith("sun.") || c.startsWith("jdk.")
}
