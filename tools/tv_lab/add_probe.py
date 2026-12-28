#!/usr/bin/env python3
"""Adds the lab's readout to PlayerScreen.kt in a build that is never shipped: add_probe.py CHECKOUT

The same lines go into the app as it is live and the app as it is changed, so the two are measured alike.
Twice a second: place, film in memory, state, frames drawn, heap. And every change of state or jump at once.
"""
import sys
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

path = Path(sys.argv[1]) / "android/app/src/main/java/app/archivewatch/android/ui/screens/PlayerScreen.kt"
source = path.read_text()
assert source.count(ANCHOR) == 1, "PlayerScreen.kt changed: give add_probe.py a new anchor"
path.write_text(source.replace(ANCHOR, PROBE + ANCHOR))
print("probe added to", path)
