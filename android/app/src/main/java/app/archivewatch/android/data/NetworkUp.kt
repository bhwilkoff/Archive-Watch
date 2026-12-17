package app.archivewatch.android.data

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import kotlinx.coroutines.delay

/**
 * Whether there is a network at all. A film that fails without one says nothing about
 * its copy, and trying the others then would spend them all and remember a worse one
 * (tvOS-DESIGN §8.0; Swift's NetworkUp).
 */
object NetworkUp {
    /** DEBUG `--es aw_net_down 0,40`: seconds after launch with no network. */
    @Volatile var door: ClosedFloatingPointRange<Double>? = null
    private val launched = android.os.SystemClock.elapsedRealtime()
    val doorIsClosed: Boolean
        get() = door?.contains((android.os.SystemClock.elapsedRealtime() - launched) / 1000.0) == true

    fun now(context: Context): Boolean {
        if (doorIsClosed) return false
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork ?: return false) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }

    suspend fun comes(context: Context, withinMs: Long = 60_000): Boolean {
        val until = android.os.SystemClock.elapsedRealtime() + withinMs
        while (!now(context)) {
            if (android.os.SystemClock.elapsedRealtime() > until) return false
            delay(500)
        }
        return true
    }
}
