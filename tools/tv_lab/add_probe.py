#!/usr/bin/env python3
"""Makes a checkout into the lab's build of the app, which is never shipped: add_probe.py CHECKOUT CA_PEM

The same lines go into the app as it is live and the app as it is changed, so the two are measured alike.
AWPROBE, twice a second in the player: place, film in memory, state, frames drawn, heap; and every change
of state or jump at once. AWDISK, every three seconds: what the app holds on the storage. An Android TV
image has no root, so the app itself reads its own storage, and does what lab.py asks of it there.
It also trusts the stand-in's certificate.
"""
import shutil, sys
from pathlib import Path

ANCHOR = "    // Android 17 hands Cast devices on the LAN to an app only once it holds\n"
PROBE = '''    DisposableEffect(player) {
        fun say(what: String) {
            val rt = Runtime.getRuntime()
            android.util.Log.i("AWPROBE", "$what t=${android.os.SystemClock.elapsedRealtime()} " +
                "pos=${player.currentPosition} ahead=${player.totalBufferedDuration} state=${player.playbackState} " +
                "wants=${player.playWhenReady} item=${player.currentMediaItemIndex} " +
                "frames=${player.videoDecoderCounters?.renderedOutputBufferCount ?: 0} " +
                "dropped=${player.videoDecoderCounters?.droppedBufferCount ?: 0} cues=${player.currentCues.cues.size} " +
                "heap=${(rt.totalMemory() - rt.freeMemory()) / 1024} heapMax=${rt.maxMemory() / 1024} " +
                "file=${player.currentMediaItem?.localConfiguration?.uri?.lastPathSegment?.replace(' ', '_')}")
        }
        val hears = object : androidx.media3.common.Player.Listener {
            override fun onPlaybackStateChanged(state: Int) = say("STATE")
            override fun onPositionDiscontinuity(
                old: androidx.media3.common.Player.PositionInfo, new: androidx.media3.common.Player.PositionInfo, reason: Int,
            ) = say("JUMP reason=$reason from=${old.positionMs}")
            override fun onPlayerError(error: androidx.media3.common.PlaybackException) = say("ERROR code=${error.errorCodeName}")
        }
        player.addListener(hears)
        val hand = android.os.Handler(android.os.Looper.getMainLooper())
        val tick = object : Runnable { override fun run() { say("TICK"); hand.postDelayed(this, 500) } }
        tick.run()
        onDispose { say("GONE"); hand.removeCallbacks(tick); player.removeListener(hears) }
    }
'''

DISK = '''package app.archivewatch.android

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.system.Os
import android.util.Base64
import android.util.Log
import java.io.File

object LabDisk {
    fun start(context: Context) {
        Thread({ while (true) { say(context, "TICK"); Thread.sleep(3000) } }, "lab-disk").start()
        val hears = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                when (i.getStringExtra("do")) {
                    "clear" -> context.cacheDir.listFiles()?.forEach { it.deleteRecursively() }
                    "subs" -> File(context.cacheDir, "subs").apply { mkdirs() }
                        .let { File(it, i.getStringExtra("id") + ".vtt") }
                        .writeText((0 until 1200 step 2).joinToString("\\n\\n", "WEBVTT\\n\\n", "\\n") {
                            fun at(s: Int) = "%02d:%02d:%02d.000".format(s / 3600, s / 60 % 60, s % 60)
                            at(it) + " --> " + at(it + 2) + "\\nFETCHED " + it
                        })
                }
                say(context, "DID")
            }
        }
        val on = IntentFilter("AWLAB")
        if (android.os.Build.VERSION.SDK_INT >= 33) context.registerReceiver(hears, on, Context.RECEIVER_EXPORTED)
        else context.registerReceiver(hears, on)
    }

    private fun say(context: Context, what: String) {
        val film = HashMap<Long, Long>()
        File("/proc/self/fd").listFiles()?.forEach {
            runCatching {
                if ("film-ahead" in Os.readlink(it.path)) Os.stat(it.path).let { s -> film[s.st_ino] = s.st_blocks * 512 }
            }
        }
        val left = File(context.cacheDir, "film-ahead").walk().filter { it.isFile }.sumOf { it.length() }
        Log.i("AWDISK", "$what saved=${film.values.sum()} left=$left free=${context.cacheDir.usableSpace} " +
            "catalog=${context.filesDir.list()?.filter { "sqlite" in it }?.joinToString(",")}")
    }
}
'''


def insert(path, anchor, text, after=False):
    source = path.read_text()
    assert source.count(anchor) == 1, f"{path.name} changed: give add_probe.py a new anchor"
    path.write_text(source.replace(anchor, anchor + text if after else text + anchor))


main = Path(sys.argv[1]) / "android/app/src/main"
code = main / "java/app/archivewatch/android"
insert(code / "ui/screens/PlayerScreen.kt", ANCHOR, PROBE)
insert(code / "app/ArchiveWatchApplication.kt", "        StallWitness.start()\n",
       "        app.archivewatch.android.LabDisk.start(this)\n", after=True)
(code / "LabDisk.kt").write_text(DISK)
shutil.copy(sys.argv[2], main / "res/raw/tv_lab_ca.pem")
insert(main / "res/xml/network_security_config.xml", '            <certificates src="@raw/isrg_root_x1" />\n',
       '            <certificates src="@raw/tv_lab_ca" />\n')
print("the lab's build is ready in", main)
