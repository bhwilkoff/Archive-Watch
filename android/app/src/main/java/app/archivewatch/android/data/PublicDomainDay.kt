package app.archivewatch.android.data

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import app.archivewatch.android.BuildConfig
import app.archivewatch.android.MainActivity
import app.archivewatch.android.R
import app.archivewatch.android.studio.StudioRights
import java.util.Calendar

/** The Public Domain Day calendar (Apple's `PublicDomainDay`, Decision 137). */
object PublicDomainDay {
    /** Nothing entered by age between 1998 and 2019 (the Copyright Term
     *  Extension Act), so 1923 is the first class a Public Domain Day brought. */
    const val FIRST_CLASS = 1923

    fun classes(now: Long = System.currentTimeMillis()): List<Int> =
        (StudioRights.lastPublicDomainYear(now) downTo FIRST_CLASS).toList()

    /** DEBUG `--ez aw_pd_season true`: Home as it is in those two weeks. */
    @Volatile var forceSeason = false

    /** December 26 to January 8 on this device's calendar: Home's row stands
     *  directly under the hero (owner, 2026-12-16). Apple's `isSeason`. */
    fun isSeason(now: Long = System.currentTimeMillis()): Boolean {
        if (forceSeason) return true
        val c = Calendar.getInstance().apply { timeInMillis = now }
        val day = c.get(Calendar.DAY_OF_MONTH)
        return (c.get(Calendar.MONTH) == Calendar.DECEMBER && day >= 26) ||
            (c.get(Calendar.MONTH) == Calendar.JANUARY && day <= 8)
    }

    fun rowSubtitle(year: Int): String = "Published in $year, public domain since January 1"

    fun sentence(year: Int): String =
        "The Class of $year — works that entered the U.S. public domain on January 1, ${year + 96}."
}

/**
 * The three Public Domain Day reminders (docs/PUBLIC-DOMAIN-DAY-COPY.md, the A
 * wording, owner 2026-12-16), kept on this phone: nothing is sent to a server,
 * and there is no fourth. Apple's twin is `PublicDomainReminders.swift`;
 * `tools/test_public_domain_day.py` holds both to the document.
 */
object PublicDomainReminders {
    data class Reminder(val id: Int, val year: Int, val month: Int, val day: Int, val hour: Int,
                        val title: String, val body: String) {
        /** In the phone's own time zone. */
        fun at(): Long = Calendar.getInstance().apply {
            clear(); set(year, month - 1, day, hour, 0)
        }.timeInMillis
    }

    val all = listOf(
        Reminder(2027_1, 2026, 12, 30, 10, "Two days to Public Domain Day",
            "On January 1st, films from 1931 belong to everyone. Frankenstein and Dracula are just two of them."),
        Reminder(2027_2, 2027, 1, 1, 10, "Happy Public Domain Day!",
            "Frankenstein, Dracula and more films from 1931 are yours as of today. Which one will you watch first?"),
        Reminder(2027_3, 2027, 1, 6, 18, "Have you met the class of 1931?",
            "Seriously, when was the last time you watched a movie that was 95 years old? Tonight would be a great night for it."),
    )

    private const val CHANNEL = "public-domain-day"
    private const val EXTRA_ID = "reminder"

    /** Offered until the day itself, where the receiver is declared. */
    fun isOffered(now: Long = System.currentTimeMillis()): Boolean =
        BuildConfig.FLAVOR == "google" && all[1].at() > now

    fun promise(now: Long = System.currentTimeMillis()): String =
        if (all[0].at() > now) "Three reminders: December 30, January 1 and January 6. That's it!"
        else "Two reminders: January 1 and January 6. That's it!"

    private fun prefs(c: Context) = c.getSharedPreferences("public-domain-day", Context.MODE_PRIVATE)

    fun isOn(c: Context): Boolean = prefs(c).getBoolean("on", false)

    /** Android 13 asks; before that, the viewer may still have turned them off. */
    fun areAllowed(c: Context): Boolean = NotificationManagerCompat.from(c).areNotificationsEnabled()

    fun turnOn(c: Context) {
        prefs(c).edit().putBoolean("on", true).apply()
        schedule(c)
    }

    fun turnOff(c: Context) {
        prefs(c).edit().putBoolean("on", false).apply()
        all.forEach { alarms(c).cancel(pending(c, it)) }
    }

    /** Alarms do not outlive a restart or an update of the app. */
    fun schedule(c: Context) {
        if (!isOn(c)) return
        val now = System.currentTimeMillis()
        // Inexact on purpose: an exact alarm is a permission of its own, and a
        // reminder for a day need not be to the minute.
        all.filter { it.at() > now }.forEach {
            alarms(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, it.at(), pending(c, it))
        }
    }

    private fun alarms(c: Context) = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun pending(c: Context, r: Reminder) = PendingIntent.getBroadcast(
        c, r.id, Intent(c, PublicDomainReminderReceiver::class.java).putExtra(EXTRA_ID, r.id),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    internal fun show(c: Context, id: Int) {
        val r = all.firstOrNull { it.id == id } ?: return
        val nm = NotificationManagerCompat.from(c)
        nm.createNotificationChannel(
            NotificationChannelCompat.Builder(CHANNEL, NotificationManagerCompat.IMPORTANCE_DEFAULT)
                .setName("Public Domain Day").build())
        val open = PendingIntent.getActivity(
            c, r.id, Intent(Intent.ACTION_VIEW, Uri.parse("archivewatch://publicdomain"), c, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = NotificationCompat.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_film)
            .setContentTitle(r.title).setContentText(r.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(r.body))
            .setContentIntent(open).setAutoCancel(true).build()
        try { nm.notify(r.id, n) } catch (_: SecurityException) { /* turned off since */ }
    }

    internal fun idOf(intent: Intent): Int = intent.getIntExtra(EXTRA_ID, 0)
}

/** Shows a reminder at its time, and sets them again after a restart or update. */
class PublicDomainReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> PublicDomainReminders.schedule(context)
            else -> if (PublicDomainReminders.isOn(context)) {
                PublicDomainReminders.show(context, PublicDomainReminders.idOf(intent))
            }
        }
    }
}
