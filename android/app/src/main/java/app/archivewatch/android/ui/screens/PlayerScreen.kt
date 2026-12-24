package app.archivewatch.android.ui.screens

import app.archivewatch.android.ui.uniqueBy
import android.app.Activity
import androidx.core.content.edit
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.core.net.toUri
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ActivityInfo
import android.net.Uri
import android.view.View
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import androidx.media3.ui.PlayerControlView
import androidx.media3.ui.PlayerView
import app.archivewatch.android.studio.StudioController
import app.archivewatch.android.studio.StudioSyncFollower
import app.archivewatch.android.ui.StudioPanel
import app.archivewatch.android.ui.StudioReadout
import app.archivewatch.android.BuildConfig
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.PlaySpec
import app.archivewatch.android.data.captionsFor
import app.archivewatch.android.data.synopsisProvenance
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import app.archivewatch.android.cast.CastCaption
import app.archivewatch.android.cast.CastSupport
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.PlaybackPresence
import app.archivewatch.android.ui.tv.LocalIsTelevision
import app.archivewatch.android.ui.tv.tvFocusable
import app.archivewatch.android.ui.tv.ClaimInitialFocus
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.collectAsState
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.Arrangement
import androidx.glance.appwidget.updateAll
import app.archivewatch.android.ui.tv.TvDims
import app.archivewatch.android.ui.tv.tvPlaybackKeys
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Resolve the host Activity from a Compose context (the player is a pushed route in the
 *  single Activity, so fullscreen/orientation must act on — and restore — that Activity). */
private fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private fun Activity.setImmersive(on: Boolean) {
    val controller = WindowCompat.getInsetsController(window, window.decorView)
    if (on) {
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
    } else {
        controller.show(WindowInsetsCompat.Type.systemBars())
    }
}

/**
 * Full-screen Media3 player. The Archive resets idle connections;
 * ExoPlayer's ranged loads + a patient LoadErrorHandlingPolicy resume
 * from the byte offset instead of failing playback — the Android analog
 * of the tvOS ResilientStreamLoader (Decision 021, plan §3). Never adds
 * a bitrate ceiling: the published derivative is highest-quality by policy.
 */
@OptIn(UnstableApi::class)
@Composable
fun PlayerScreen(container: AppContainer, nav: Nav, spec: PlaySpec) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    // Watch Together Studio's film-audio tap (docs/WATCH-TOGETHER.md §6.2).
    //
    // It is installed HERE, on every playback, because a Media3 audio
    // processor belongs to the `AudioSink` chain and that chain is fixed at
    // `ExoPlayer.Builder` time. Attaching it when the host goes live is too
    // late to reach anything, which is exactly how every Android broadcast
    // went out with no audio track at all (§9).
    //
    // Idle cost is two atomics and a strided peak scan; it allocates only
    // while a broadcast is listening. Gated at 29 for the same reason the
    // thermal read below is: the Studio is google-only (Decision 129) and
    // this file compiles into the amazon flavour at minSdk 23, which keeps
    // Media3's default sink untouched.
    val studioTap = remember {
        if (android.os.Build.VERSION.SDK_INT >= 29)
            app.archivewatch.android.studio.StudioFilmAudioTap() else null
    }
    DisposableEffect(studioTap) {
        studioTap?.let { StudioController.attachTap(it) }
        onDispose { studioTap?.let { StudioController.detachTap(it) } }
    }

    // Audio Sync (ANDROID-DESIGN §5.4): per playback session, never saved.
    val audioSync = remember(spec.url) { app.archivewatch.android.player.AudioSyncOffset() }

    val player = remember(spec.url) {
        val httpFactory = OkHttpDataSource.Factory(container.okHttp)
            .setUserAgent("ArchiveWatch-Android/1.0")
        val policy = object : DefaultLoadErrorHandlingPolicy() {
            override fun getRetryDelayMsFor(
                loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo,
            ): Long {
                // A file that is not there will not appear: eight tries kept a
                // viewer waiting 30 s for it before another copy was looked for.
                val http = loadErrorInfo.exception as? androidx.media3.datasource.HttpDataSource.InvalidResponseCodeException
                if (http?.responseCode in setOf(403, 404, 410)) return C.TIME_UNSET
                // Network drops/resets: modest linear backoff, capped at 5s.
                // Every load error arrives as an IOException, so this applies
                // to all of them (the check that said so was always true).
                return (1000L * loadErrorInfo.errorCount).coerceAtMost(5_000L)
            }

            override fun getMinimumLoadableRetryCount(dataType: Int): Int = 8
        }
        // Deep TIME headroom, because the Archive resets idle connections and
        // a few seconds of buffer cannot ride one out (the tvOS
        // ResilientStreamLoader pins 300s; this is the Android analog) — but
        // under a BYTE ceiling, because ExoPlayer's buffer is Java heap.
        // This used setPrioritizeTimeOverSizeThresholds(true), which is what
        // DISABLES the byte cap: 120 s ahead + 30 s back of a 15 Mbps 1080p
        // upload is ~280 MB against a 256 MB heap. Play cluster c4b5f96e
        // (OutOfMemoryError inside MediaCodec.getInputBuffer, build 60) is
        // that. A quarter of the heap still buys the full 120 s at the 2-4
        // Mbps most of the catalog runs at, and ~30 s at 15 Mbps.
        val heapQuarter = (Runtime.getRuntime().maxMemory() / 4)
            .coerceIn(16L * 1024 * 1024, 128L * 1024 * 1024).toInt()
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                50_000,   // minBufferMs
                120_000,  // maxBufferMs
                2_500,    // bufferForPlaybackMs
                5_000,    // bufferForPlaybackAfterRebufferMs
            )
            .setTargetBufferBytes(heapQuarter)
            .setPrioritizeTimeOverSizeThresholds(false)
            .setBackBuffer(30_000, true)                // cheap re-seek without refetch
            .build()
        ExoPlayer.Builder(context)
            .setRenderersFactory(
                app.archivewatch.android.player.AudioSyncRenderersFactory(
                    context, audioSync,
                    audioSink = studioTap?.let { t -> t::audioSink },
                ),
            )
            .setMediaSourceFactory(
                // `DefaultDataSource.Factory` resolves file:// itself and hands
                // http(s) to the same OkHttp upstream. The subtitles a viewer
                // fetched with Get Subtitles are a FILE in the cache, and an
                // HTTP-only factory fails a file:// URI with "Source error",
                // which reads exactly like a network problem (as `aw_play_url`'s
                // local sync clip showed, §9.fff).
                DefaultMediaSourceFactory(
                    androidx.media3.datasource.DefaultDataSource.Factory(context, httpFactory)
                ).setLoadErrorHandlingPolicy(policy),
            )
            .setLoadControl(loadControl)
            // Media3's Previous rewinds the title past 3 s. In a list of films
            // that throws away the viewer's place instead of going back.
            .apply { if (spec.playlist) setMaxSeekToPreviousPositionMs(Long.MAX_VALUE) }
            .build()
            .apply {
                // Binge queue (episodes): all entries load as Media3 items so
                // end-of-item advance + next/previous are native behavior.
                // The viewer's per-title copy choice (ArchiveVersions, the
                // tvOS picker's port) beats the pipeline's pick.
                val mediaItems = if (spec.queue.isNotEmpty()) {
                    spec.queue.mapIndexed { i, e ->
                        // A season queue is built from the spine, which carries
                        // no tracks; the episode the viewer pressed Play on
                        // brings its own, so it keeps them.
                        val caps = if (e.captions.isEmpty() && i == spec.queueIndex && e.id == spec.id)
                            spec.captions else e.captions
                        MediaItem.Builder()
                            .setUri(firstCopy(context, e.id, e.url))
                            .setMediaId(e.id)
                            .setSubtitleConfigurations(subtitleConfigurations(context, e.id, caps))
                            .setMediaMetadata(
                                MediaMetadata.Builder()
                                    .setTitle(e.title)
                                    .setSubtitle(e.subtitle)
                                    .setDescription(e.description)
                                    .build(),
                            )
                            .build()
                    }
                } else {
                    listOf(
                        MediaItem.Builder()
                            .setUri(app.archivewatch.android.ui.DeepLinks.pendingPlayURL.value
                                ?: firstCopy(context, spec.id, spec.url))
                            .setMediaId(spec.id)
                            // Side-loaded subtitles (Decision 039): Media3 plays
                            // SRT/VTT natively and lists them in the subtitle
                            // button. English (auto) defaults on.
                            .setSubtitleConfigurations(subtitleConfigurations(context, spec.id, spec.captions))
                            .setMediaMetadata(
                                MediaMetadata.Builder()
                                    .setTitle(spec.title)
                                    .setSubtitle(spec.subtitle)
                                    .setDescription(spec.description)
                                    .build(),
                            )
                            .build(),
                    )
                }
                setMediaItems(mediaItems, spec.queueIndex.coerceIn(0, mediaItems.size - 1),
                              spec.startPositionMs)
                if (spec.startMuted || app.archivewatch.android.ui.DeepLinks.forceMute) volume = 0f
                playWhenReady = true
                prepare()
            }
    }

    // A nudge belongs to the title it was set on: the next one starts in sync.
    DisposableEffect(player) {
        val l = object : Player.Listener {
            override fun onMediaItemTransition(item: MediaItem?, reason: Int) = audioSync.reset()
        }
        player.addListener(l)
        onDispose { player.removeListener(l) }
    }

    // Lock-screen / notification media controls (the MediaSession parity row).
    //
    // ⚠️ TV-NP: a *video* app must NOT surface background/Now-Playing media
    // controls on TV, and must pause when the user switches away. So the
    // MediaSession is phone/tablet ONLY — on TV it is a quality-review failure,
    // not a feature (docs/TV-DESIGN.md §5.4, Decision 047).
    val isTv = LocalIsTelevision.current
    // Android 17 hands Cast devices on the LAN to an app only once it holds
    // ACCESS_LOCAL_NETWORK; without it the Cast button never appears. Asked
    // once, from the player (where casting happens), on a phone with Cast; a
    // viewer who declines is not asked again (Decision 154: gated by OS version).
    if (!isTv && CastSupport.IS_SUPPORTED && android.os.Build.VERSION.SDK_INT >= 37) {
        val localNetwork = "android.permission.ACCESS_LOCAL_NETWORK"
        val askLocalNetwork = androidx.activity.compose.rememberLauncherForActivityResult(
            androidx.activity.result.contract.ActivityResultContracts.RequestPermission(),
        ) { granted -> android.util.Log.i("AWCAST", "local network permission granted=$granted") }
        LaunchedEffect(Unit) {
            val prefs = context.getSharedPreferences("aw_permissions", android.content.Context.MODE_PRIVATE)
            val held = androidx.core.content.ContextCompat.checkSelfPermission(context, localNetwork) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
            if (!held && !prefs.getBoolean("asked_local_network", false)) {
                prefs.edit { putBoolean("asked_local_network", true) }
                askLocalNetwork.launch(localNetwork)
            }
        }
    }
    val mediaSession = remember(player, isTv) {
        // Its own id: a channel change composes the next player before this
        // one's session is released, and two sessions may not share the
        // default id (IllegalStateException on the Pixel).
        if (isTv) null else MediaSession.Builder(context, player)
            .setId("player-" + System.identityHashCode(player))
            .build()
    }
    DisposableEffect(mediaSession) { onDispose { mediaSession?.release() } }

    // TV-NP, second half: pause on switch-away. On phones the player keeps
    // going (background audio + PiP are deliberate parity features); on TV it
    // must stop.
    if (isTv) {
        val lifecycleOwner = LocalLifecycleOwner.current
        DisposableEffect(lifecycleOwner, player) {
            val observer = LifecycleEventObserver { _, event ->
                if (event == Lifecycle.Event.ON_STOP) player.pause()
            }
            lifecycleOwner.lifecycle.addObserver(observer)
            onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
        }
    }

    // Resume when 10s < saved position < 95% of duration. Channel lineups
    // FOLLOW A ROOM (§11), if one was joined from Library. Here because this
    // is where the ExoPlayer exists — the same reason every other Studio hook
    // is where it is. Everything after this is silent (§11.2a): the film does
    // what the host's film is doing and nobody is asked anything.
    //
    // It runs BEFORE the resume effect below and disables it, because a room
    // says where the film is and a saved position says where THIS viewer left
    // it — and in a room the host's answer is the only one that matters.
    val followScope = rememberCoroutineScope()
    var followingRoom by remember { mutableStateOf(false) }
    LaunchedEffect(spec.id) {
        val code = StudioSyncFollower.pending ?: return@LaunchedEffect
        val film = StudioSyncFollower.pendingFilm
        if (film != null && film != spec.id) return@LaunchedEffect
        StudioSyncFollower.pending = null
        StudioSyncFollower.pendingFilm = null
        followingRoom = true
        StudioSyncFollower.join(followScope, player, code)
    }
    DisposableEffect(Unit) {
        onDispose { if (followingRoom) StudioSyncFollower.stop(player) }
    }

    // skip this (join-in-progress beats per-title resume).
    LaunchedEffect(spec.id) {
        if (followingRoom) return@LaunchedEffect
        if (!spec.persistProgress || spec.startPositionMs > 0) return@LaunchedEffect
        container.userState.progressFor(spec.id)?.let { saved ->
            if (saved.isResumable) player.seekTo(saved.positionMs)
        }
    }

    // A DEBUG `aw_play_url` override plays a TEST clip under the film's id:
    // its progress is the clip's, not the film's. It saved "1m left" for a
    // 93-minute Nosferatu on the Google TV from a 2-minute sync clip
    // (Android loop, 2026-09-29), so an override never writes progress.
    val playURLOverride = remember(spec.url) {
        app.archivewatch.android.ui.DeepLinks.pendingPlayURL.value != null
    }

    // Persist progress against the CURRENT queue item, so each binged episode
    // resumes independently. Every 5 s while PLAYING, written quietly; the
    // rest of the app (and Drive sync) hears about it at most once a minute,
    // and at once on a pause, an advance, or leaving the player (below).
    LaunchedEffect(spec.id) {
        if (!spec.persistProgress || playURLOverride) return@LaunchedEffect
        var notifiedAt = 0L
        var lastID: String? = null
        var lastPos = 0L
        var lastDur = 0L
        val effect = this
        val listener = object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying) return
                val d = player.duration
                if (d <= 0) return
                val id = player.currentMediaItem?.mediaId ?: spec.id
                val pos = player.currentPosition
                // Coming back to a queue title whose length is already known
                // stops the player at 0 before its resume seek lands; saving
                // that would erase the place it is about to resume from.
                if (pos <= 0 && spec.playlist) return
                notifiedAt = System.currentTimeMillis()
                effect.launch { container.userState.saveProgress(id, pos, d) }
            }

            override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
                val prev = lastID ?: return
                if (prev == item?.mediaId || lastDur <= 0) return
                // An episode that played to its end is finished, not stuck at
                // its last five-second mark.
                val pos = if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) lastDur else lastPos
                val d = lastDur
                // Spent: the next title has not been sampled yet, and a second
                // transition must not read this title's numbers as its own.
                lastID = null
                lastDur = 0L
                notifiedAt = System.currentTimeMillis()
                effect.launch { container.userState.saveProgress(prev, pos, d) }
            }
        }
        player.addListener(listener)
        try {
            while (true) {
                delay(5_000)
                if (!player.isPlaying) continue
                val duration = player.duration
                val id = player.currentMediaItem?.mediaId ?: spec.id
                if (duration > 0) {
                    val pos = player.currentPosition
                    val now = System.currentTimeMillis()
                    val notify = now - notifiedAt >= 60_000L
                    if (notify) notifiedAt = now
                    container.userState.saveProgress(id, pos, duration, notify = notify)
                    lastID = id; lastPos = pos; lastDur = duration
                }
            }
        } finally {
            player.removeListener(listener)
        }
    }

    // An ephemeral lineup writes no resume position (above) but DOES enter the
    // watch history once a title has run 60 seconds — the tvOS rule since
    // 2026-08-15 (a full record of everything ever watched; a channel-surf is
    // not "watched"). Without this a Party Play film was unfindable afterwards.
    LaunchedEffect(spec.id) {
        if (spec.persistProgress) return@LaunchedEffect
        var recordedFor: String? = null
        // Sixty seconds WATCHED, not a playhead past 60 s: a channel joins its
        // program minutes in, so the playhead test recorded every tune-in
        // within five seconds — a channel-surf entered the history.
        var watchingID: String? = null
        var watchedMs = 0L
        while (true) {
            delay(5_000)
            val id = player.currentMediaItem?.mediaId ?: spec.id
            if (id != watchingID) { watchingID = id; watchedMs = 0L }
            if (player.isPlaying) watchedMs += 5_000L
            if (id != recordedFor && watchedMs >= 60_000L) {
                container.userState.recordHistory(id, player.duration.coerceAtLeast(0L))
                recordedFor = id
            }
        }
    }

    DisposableEffect(spec.url) {
        onDispose {
            val duration = player.duration
            val position = player.currentPosition
            val id = player.currentMediaItem?.mediaId ?: spec.id
            val endedTitle = player.currentMediaItem?.mediaMetadata?.title?.toString() ?: spec.title
            android.util.Log.i("AWTV", "player dispose id=$id pos=$position dur=$duration persist=${spec.persistProgress}")
            player.release()
            if (duration > 0 && spec.persistProgress && !playURLOverride) {
                // container.scope, NOT the composable's rememberCoroutineScope:
                // this runs in onDispose, when the composition scope is being
                // cancelled — a launch on it silently never executes (the
                // Watch Next publish was a no-op until this was measured on
                // the Google TV, 2026-08-27; the periodic 5s ticker is what
                // made resume work all along).
                container.scope.launch {
                    container.userState.saveProgress(id, position, duration)
                    runCatching {
                        app.archivewatch.android.widgets.ContinueWatchingWidget()
                            .updateAll(context)
                    }
                    // Google TV launcher row (PARITY §8): the viewer's own
                    // resume state, nothing else (TV-DESIGN §1.4). Finished
                    // films leave the row.
                    if (position >= duration * 95 / 100) {
                        app.archivewatch.android.data.TvWatchNext.remove(context, id)
                    } else if (position > 10_000) {
                        val poster = container.catalog.db?.item(id)?.posterURL
                        app.archivewatch.android.data.TvWatchNext.publishResume(
                            context, id, endedTitle, poster, position, duration,
                        )
                    }
                }
            }
        }
    }

    // Title + description overlay that fades in/out IN SYNC with the transport
    // controls. Media3 exposes the controller's visibility natively
    // (setControllerVisibilityListener) — no timer mirroring needed. The text
    // tracks the CURRENT item so a binged episode updates it on advance.
    var controlsVisible by remember { mutableStateOf(true) }
    var playerViewRef by remember { mutableStateOf<PlayerView?>(null) }
    // Autoplay next (the Apple apps' "More Like This" mode, the web's opt-in
    // end card): a film chosen by the viewer, not a channel, a lineup or a
    // room, and never under a live broadcast.
    val autoplayOn = container.settings.autoplayNext.collectAsState(initial = false)
    val autoplayEligible = spec.queue.isEmpty() && spec.persistProgress && spec.channelIndex == null
    var upNext by remember { mutableStateOf<app.archivewatch.android.data.CatalogItem?>(null) }
    var nowTitle by remember { mutableStateOf(spec.title) }
    var nowDescription by remember { mutableStateOf(spec.description) }
    var nowID by remember { mutableStateOf(spec.id) }
    val nowCaptions = spec.captionsFor(nowID)
    // A channel's queue carries no synopses: read the program on from the catalog.
    val onNow = rememberWhatsOn(container, nowID, spec.channelIndex != null)
    var showWhatsOn by remember { mutableStateOf(false) }
    val listPosition = if (spec.playlist) {
        app.archivewatch.android.data.PlaylistPlay.position(
            spec.queue.indexOfFirst { it.id == nowID }, spec.queue.size,
        )
    } else null
    // Surfaced only once recovery is spent — a film that recovers should say
    // nothing at all.
    var playbackError by remember(spec.url) { mutableStateOf<String?>(null) }
    DisposableEffect(player) {
        // A mid-film failure used to END THE FILM SILENTLY. ExoPlayer retries a
        // load 8 times (the policy above), and when those are spent it emits
        // onPlayerError and goes IDLE — and nothing here implemented that
        // callback, so playback stopped with no message and no recovery. A
        // viewer reported exactly that on 2026-09-11: "the movie play for about
        // five minutes and then stops". archive.org resetting a connection is
        // the ordinary event Decision 021 exists for, so re-preparing at the
        // same position is the right answer, not an error screen.
        var recoveries = 0
        var lastRecoveryAt = 0L
        val maxRecoveries = 5
        var began = false                  // this title has shown a picture
        var switching = false
        var watch: kotlinx.coroutines.Job? = null
        val rescue = app.archivewatch.android.data.CopyRescue(context, scope)

        fun begin() {
            val id = player.currentMediaItem?.mediaId ?: return
            val own = spec.queue.firstOrNull { it.id == id }?.url ?: spec.url
            rescue.begin(id, app.archivewatch.android.data.ArchiveVersions.preferredURL(context, id, own))
        }

        fun giveUp() {
            playbackError = if (began) {
                "Playback stopped — the connection to archive.org was lost." +
                    if (spec.persistProgress) " Your place is saved; try playing again in a moment."
                    else " Try playing again in a moment."
            } else {
                "This title couldn't be played. The copy on archive.org may have been removed or is temporarily unavailable."
            }
        }

        /** Another copy of this film, where the viewer was; [none] when there is no other. */
        fun switchCopy(none: () -> Unit) {
            if (switching) return          // the error and the 25 s watch can both ask
            switching = true
            val index = player.currentMediaItemIndex
            val item = player.currentMediaItem ?: run { switching = false; return none() }
            val pos = player.currentPosition
            scope.launch {
                try {
                // No network is nobody's bad copy: wait for it, then play this one.
                if (!app.archivewatch.android.data.NetworkUp.now(context)) {
                    if (!app.archivewatch.android.data.NetworkUp.comes(context)) return@launch none()
                    if (player.currentMediaItem?.mediaId != item.mediaId) return@launch
                    android.util.Log.i("AWPLAY", "network back, same copy at $pos")
                    recoveries = 0
                    player.seekTo(index, pos)
                    player.prepare()
                    player.play()
                    armStart(player, scope, { watch }, { watch = it }, { began }) { switchCopy(::giveUp) }
                    return@launch
                }
                val other = rescue.next()
                if (player.currentMediaItem?.mediaId != item.mediaId) return@launch
                if (other == null) return@launch none()
                android.util.Log.i("AWPLAY", "another copy -> $other at $pos")
                rescue.begin(item.mediaId, other)
                recoveries = 0
                player.replaceMediaItem(index, item.buildUpon().setUri(other).build())
                player.seekTo(index, pos)
                player.prepare()
                player.play()
                armStart(player, scope, { watch }, { watch = it }, { began }) { switchCopy(::giveUp) }
                } finally { switching = false }
            }
        }

        val listener = object : Player.Listener {
            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                val recoverable = error.errorCode in
                    androidx.media3.common.PlaybackException.ERROR_CODE_IO_UNSPECIFIED..
                    androidx.media3.common.PlaybackException.ERROR_CODE_IO_NO_PERMISSION
                val now = android.os.SystemClock.elapsedRealtime()
                // Forgive the budget once playback has genuinely held: a long
                // film may legitimately meet several resets an hour apart, and
                // those must not share an allowance with a burst in one minute.
                if (now - lastRecoveryAt > 90_000L) recoveries = 0
                // A film that never started, or a file this device cannot read, is
                // answered with another copy; one that stopped gets its own back.
                if (!began || !recoverable || recoveries >= maxRecoveries ||
                    !app.archivewatch.android.data.NetworkUp.now(context)) {
                    switchCopy(::giveUp)
                    return
                }
                recoveries++
                lastRecoveryAt = now
                val pos = player.currentPosition
                // setMediaItem replaces the whole timeline: a queue would lose
                // every title after this one and stop at the end of it.
                if (player.mediaItemCount > 1) {
                    player.seekTo(player.currentMediaItemIndex, pos)
                    player.prepare()
                    player.play()
                    return
                }
                player.currentMediaItem?.let {
                    player.setMediaItem(it, pos)
                    player.prepare()
                    player.play()
                }
            }

            override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
                if (item?.mediaId != nowID) { began = false; begin() }
                item?.mediaMetadata?.let { md ->
                    nowTitle = md.title?.toString() ?: spec.title
                    nowDescription = md.description?.toString() ?: md.subtitle?.toString()
                }
                item?.mediaId?.let { nowID = it }
                playbackError = null
                // setMediaItems' start position reaches only the first title.
                val id = item?.mediaId
                if (spec.playlist && id != null) {
                    scope.launch {
                        val saved = container.userState.progressFor(id)
                        if (saved?.isResumable == true && player.currentMediaItem?.mediaId == id) {
                            player.seekTo(saved.positionMs)
                        }
                    }
                }
            }

            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_READY && !began) {
                    began = true
                    watch?.cancel()
                    watch = scope.launch {
                        kotlinx.coroutines.delay(30_000)
                        if (player.isPlaying) rescue.held()
                    }
                }
                // OWNER ITEM 13: the film ends and the show does not, and
                // until now nobody was told. `STATE_ENDED` is the player
                // saying so; a frame counter reaching zero is true of
                // buffering too.
                if (state == Player.STATE_ENDED) StudioController.filmEnded = true
                if (state == Player.STATE_READY && player.isPlaying) {
                    StudioController.filmEnded = false
                }
                if (state == Player.STATE_ENDED && !player.hasNextMediaItem()) {
                    if (autoplayOn.value && autoplayEligible && !followingRoom && !StudioController.isLive) {
                        scope.launch {
                            val next = nextFilm(container, spec.id)
                            if (next != null) upNext = next else if (isTv) nav.pop()
                        }
                    } else if (isTv || spec.playlist) nav.pop()   // a list ends where it ends (§4.3b)
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                // A host who seeks back is watching again.
                if (isPlaying) StudioController.filmEnded = false
            }

            override fun onVideoSizeChanged(videoSize: androidx.media3.common.VideoSize) {
                // Feed the real video aspect to PiP so the window isn't 16:9-forced
                // for a 4:3 archival film.
                if (videoSize.width > 0 && videoSize.height > 0) {
                    PlaybackPresence.aspect.value = videoSize.width to videoSize.height
                }
            }
        }
        player.addListener(listener)
        begin()
        armStart(player, scope, { watch }, { watch = it }, { began }) { switchCopy(::giveUp) }
        onDispose { watch?.cancel(); player.removeListener(listener) }
    }

    // Publish playback presence so MainActivity can auto-enter PiP on leave, and
    // ALWAYS restore orientation + system bars when the player route is popped
    // (covers backing out while in the fullscreen/landscape state).
    DisposableEffect(Unit) {
        PlaybackPresence.active.value = true
        onDispose {
            PlaybackPresence.active.value = false
            context.findActivity()?.let { activity ->
                activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                activity.setImmersive(false)
            }
        }
    }

    // Cast hand-off (backlog C4). Deliberately POLLED rather than wired to a
    // SessionManagerListener: that type only exists in the google flavor, and
    // referencing it here would break the structural GMS split that keeps Fire
    // TV safe (docs/TV-DESIGN.md §6.6). Polling costs nothing — it runs only
    // while the player is on screen, and the whole block compiles away to a
    // no-op on amazon, where IS_SUPPORTED is a const false.
    //
    // Not offered on TV: a television is a Cast RECEIVER, not a sender.
    if (!isTv && CastSupport.IS_SUPPORTED) {
        var handedOff by remember(spec.url) { mutableStateOf(false) }
        LaunchedEffect(spec.url) {
            while (true) {
                delay(700)
                val casting = CastSupport.isCasting()
                if (casting && !handedOff) {
                    // What is PLAYING, not what was opened: a binged episode, the
                    // viewer's chosen copy, and that item's own tracks.
                    val now = player.currentMediaItem
                    val local = now?.localConfiguration
                    val ok = CastSupport.loadMedia(
                        url = local?.uri?.toString() ?: spec.url,
                        title = now?.mediaMetadata?.title?.toString() ?: spec.title,
                        description = (now?.mediaMetadata?.description ?: now?.mediaMetadata?.subtitle)
                            ?.toString() ?: spec.description,
                        // VTT over http(s) only. The receiver fetches the URL
                        // itself and parses it as text/vtt, so an .srt fails
                        // there and a cached file:// track cannot be reached
                        // (Decision 039).
                        captions = local?.subtitleConfigurations.orEmpty()
                            .filter {
                                (it.mimeType == MimeTypes.TEXT_VTT || it.uri.path?.endsWith(".vtt", true) == true) &&
                                    it.uri.scheme?.startsWith("http") == true
                            }
                            .map { CastCaption(it.language ?: "und", it.label ?: (it.language ?: ""), it.uri.toString()) },
                        positionMs = player.currentPosition,
                    )
                    if (ok) {
                        handedOff = true
                        player.pause()      // the TV owns playback; don't double the audio
                    }
                } else if (!casting && handedOff) {
                    handedOff = false       // route ended — pick it back up here
                    player.play()
                }
            }
        }
    }

    // TV overlay visibility is OUR OWN state machine: tvPlaybackKeys consumes
    // the remote before Media3's controller ever shows, so the controller
    // visibility listener NEVER fires on TV — controlsVisible sat at its
    // initial value forever (measured on the Google TV 2026-08-27: the title
    // overlay never faded, and a Back gated on it became a Back TRAP, §1.7).
    // Any handled key shows the overlay; it fades after 4s of playback.
    var tvInteraction by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    var showTvMenu by remember { mutableStateOf(false) }
    var showPhoneMenu by remember { mutableStateOf(false) }
    // Picture-in-Picture: no chrome at all. The PiP tile is a thumbnail; the
    // title overlay and Media3's controller both covered the film there
    // (user report with screenshots, 2026-09-03).
    val inPip by PlaybackPresence.inPip.collectAsState()
    val overlayVisible = controlsVisible && !inPip
    if (isTv) {
        LaunchedEffect(tvInteraction) {
            controlsVisible = true
            delay(4_000)
            // A slow archive start must not pin the overlay: wait for real
            // playback, then fade. A paused film keeps its overlay (the
            // viewer paused to read it).
            while (!player.isPlaying) delay(500)
            controlsVisible = false
        }
        // Coming back to a film paused by leaving: its title, its place and its pause show
        // (they stay while it is paused), or the screen is a still with no explanation.
        val owner = LocalLifecycleOwner.current
        DisposableEffect(owner) {
            val back = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_START) tvInteraction += 1 }
            owner.lifecycle.addObserver(back)
            onDispose { owner.lifecycle.removeObserver(back) }
        }
        // A new title in a list says what it is and where the list has reached.
        LaunchedEffect(nowID) { if (spec.playlist) tvInteraction += 1 }
        // The ten-foot Back contract (tvOS parity): overlay visible -> Back
        // dismisses it; only a second Back leaves the film. The options panel
        // takes precedence (registered later = wins).
        androidx.activity.compose.BackHandler(enabled = controlsVisible && !showTvMenu) {
            controlsVisible = false
        }
        androidx.activity.compose.BackHandler(enabled = showTvMenu) {
            showTvMenu = false
        }
    }

    // §9.1: the engine attaches to the player that already exists rather than
    // building a second one. A no-op unless this is the film Detail armed.
    LaunchedEffect(spec.id) {
        // §6.5's input is supplied from HERE because `PowerManager` needs a
        // Context and the engine holds none. Guarded on the API level rather
        // than the flavour: the Studio is google-only (minSdk 29, Decision
        // 129) but this file compiles into the amazon flavour too, at 23.
        StudioController.startIfArmed(this, spec.id, 1280, 720, context = context, thermalStatus = {
            if (android.os.Build.VERSION.SDK_INT >= 29) {
                (context.getSystemService(android.content.Context.POWER_SERVICE)
                    as? android.os.PowerManager)?.currentThermalStatus ?: 0
            } else 0
        })
        // The engine builds its textures on its OWN thread, so the film
        // surface does not exist the instant `startIfArmed` returns — and it
        // is not Compose state, so nothing recomposes when it appears. Hand it
        // to the player once it is real, then keep sampling health.
        var handedOver = false
        while (StudioController.isLive) {
            if (!handedOver) {
                StudioController.filmSurface?.let {
                    player.setVideoSurface(it)
                    handedOver = true
                }
            }
            // The film's shape, every poll. A LISTENER would be tidier and is
            // wrong here: the surface is handed to the player inside this same
            // loop, so a listener registered at build time fires before the
            // Studio exists and one registered after can miss the only event.
            player.videoSize.let { vs ->
                if (vs.width > 0 && vs.height > 0) {
                    val par = if (vs.pixelWidthHeightRatio > 0f) vs.pixelWidthHeightRatio else 1f
                    StudioController.reportFilmAspect(vs.width * par / vs.height)
                }
            }
            StudioController.pollHealth()
            // The sink-lead measurement feeds the ENGINE's audio correction
            // (§9.iii), so it runs in every build — only the log line below is
            // DEBUG. A correction that exists solely in a debug build would fix
            // the broadcast nobody watches.
            StudioController.attachedTap?.let { t ->
                val rate = t.sampleRate; val ch = t.channelCount
                if (rate > 0 && ch > 0) {
                    val tapSec = t.bytesSeen.get().toDouble() / (rate.toDouble() * ch * 2)
                    StudioController.reportAudioLead(
                        ((tapSec - player.currentPosition / 1000.0) * 1_000_000).toLong())
                }
            }
            if (BuildConfig.DEBUG) {
                // §9.ggg: WHY does audio lead video by ~0.7 s? The hypothesis is
                // that `TeeAudioProcessor` taps PCM on its way INTO the audio
                // sink — audio the player has not played yet — so the tap runs
                // ahead of playback by the sink's buffer depth, and its sample
                // clock therefore timestamps content earlier than the video
                // that accompanies it.
                //
                // If that is right, (playback position - tap seconds) sits at a
                // constant NEGATIVE value equal to that lead. If it is wrong,
                // the two track each other and the cause is elsewhere.
                StudioController.attachedTap?.let { t ->
                    val rate = t.sampleRate
                    val ch = t.channelCount
                    if (rate > 0 && ch > 0) {
                        val tapSec = t.bytesSeen.get().toDouble() / (rate.toDouble() * ch * 2)
                        val posSec = player.currentPosition / 1000.0
                        android.util.Log.i("AWSTUDIOLEAD", String.format(
                            "playback=%.3f s  tap=%.3f s  playback-tap=%+.3f s",
                            posSec, tapSec, posSec - tapSec))
                        // The tap runs AHEAD, so this is positive (§9.hhh).
                        StudioController.reportAudioLead(
                            ((tapSec - posSec) * 1_000_000).toLong())
                    }
                }
            }
            kotlinx.coroutines.delay(if (handedOver) 1000 else 100)
        }
        // The show ended: give the video BACK to the screen. The player was
        // rendering into the engine's texture, and nothing returned it — the
        // AndroidView's `update` re-assigns the same player, which PlayerView
        // ignores — so a host who pressed End was left looking at a black
        // player while the film ran on with nowhere to draw (2026-09-25).
        // Detaching and re-attaching makes PlayerView re-bind its own surface.
        if (handedOver) {
            player.clearVideoSurface()
            playerViewRef?.let { v -> v.player = null; v.player = player }
        }
    }
    // Ending the show must not outlive the surface producing it — the lesson
    // that came out of a harness left running in someone's living room.
    // container.scope: the composition scope is already cancelled in onDispose,
    // so a launch on it never ran and the camera and broadcast outlived the player.
    DisposableEffect(spec.id) {
        onDispose { container.scope.launch(kotlinx.coroutines.Dispatchers.Main) { StudioController.end() } }
    }

    // Channel up/down (iOS-DESIGN §2.5d): the next channel replaces this
    // player route, and the roots key the player by its spec, so it rebuilds.
    val surf: ((Int) -> Unit)? = spec.channelIndex?.let { index ->
        { step: Int ->
            scope.launch {
                val next = app.archivewatch.android.data.ChannelSurf.step(index, step, channelAds(container))
                    ?: return@launch
                val at = nav.stack.indexOfLast { it is app.archivewatch.android.ui.Route.Player }
                if (at >= 0) nav.stack[at] = app.archivewatch.android.ui.Route.Player(next)
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            // TV-PC / TV-PP (docs/TV-DESIGN.md §5.2). Media3's PlayerView
            // handles most remote keys once its controller has focus, but the
            // quality bar is that these ALWAYS work during playback — including
            // while the controller is hidden, which is when a viewer is most
            // likely to press them. Handled explicitly rather than assumed.
            .then(
                if (isTv) {
                    Modifier.tvPlaybackKeys(
                        player,
                        onInteraction = { tvInteraction += 1 },
                        onMenu = { showTvMenu = true },
                        onChannel = surf,
                        enabled = !showTvMenu && upNext == null,
                    )
                } else Modifier,
            ),
    ) {
        // A room guest's one line (SHAREPLAY §11.6.1a), over the film.
        StudioSyncFollower.notice?.let { text ->
            Box(
                Modifier.fillMaxSize().zIndex(12f).padding(top = 20.dp),
                contentAlignment = androidx.compose.ui.Alignment.TopCenter,
            ) {
                Text(
                    text,
                    color = Color.White,
                    modifier = Modifier
                        .background(Color(0xBF000000), androidx.compose.foundation.shape.RoundedCornerShape(50))
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                )
            }
        }
        playbackError?.let { msg ->
            // zIndex, not source order: a Box draws later children on top, and
            // this sits above the AndroidView that follows it.
            Box(
                Modifier.fillMaxSize()
                    .zIndex(10f)
                    .background(Color(0xCC000000)),
                contentAlignment = androidx.compose.ui.Alignment.Center,
            ) {
                Text(
                    msg,
                    color = Color.White,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                    modifier = Modifier.padding(32.dp),
                )
            }
        }
        // WATCH TOGETHER STUDIO (ANDROID-DESIGN §9.1/§9.4). No new screen: the
        // Studio is this player with surfaces over it. zIndex, not source
        // order — a Box draws later children on top and the AndroidView below
        // would otherwise cover these.
        if (StudioController.isLive) {
            // THE PROGRAM, on the host's screen (§6.2j). `setVideoSurface` is
            // exclusive on Android, so while the Studio is live the player
            // renders into the ENGINE's texture and the engine paints the
            // composed program here — film, camera tile and lower third, the
            // same frame the audience is getting. PlayerView is still beneath
            // this, still owning the transport (§5.1/§9.1); it simply has no
            // video of its own to show.
            AndroidView(
                factory = { ctx ->
                    android.view.SurfaceView(ctx).apply {
                        holder.addCallback(object : android.view.SurfaceHolder.Callback {
                            override fun surfaceCreated(h: android.view.SurfaceHolder) {
                                StudioController.setDisplaySurface(h.surface)
                            }
                            override fun surfaceChanged(
                                h: android.view.SurfaceHolder, f: Int, w: Int, ht: Int,
                            ) {
                                StudioController.setDisplaySurface(h.surface)
                            }
                            override fun surfaceDestroyed(h: android.view.SurfaceHolder) {
                                // A SurfaceView is destroyed and recreated on
                                // every window change; holding a stale EGL
                                // surface across that is a black screen.
                                StudioController.setDisplaySurface(null)
                            }
                        })
                    }
                },
                modifier = Modifier.fillMaxSize().zIndex(5f),
            )
            var askEnd by remember { mutableStateOf(false) }
            val requestEnd: () -> Unit = {
                if (StudioController.health.showState == "LIVE") askEnd = true
                else scope.launch { StudioController.end() }   // a preview: nobody is watching
            }
            Box(
                Modifier.fillMaxSize().zIndex(11f).padding(16.dp),
                contentAlignment = androidx.compose.ui.Alignment.TopStart,
            ) {
                StudioReadout(
                    health = StudioController.health,
                    onOpenPanel = { StudioController.panelOpen = true },
                    onEnd = requestEnd,
                )
            }
            if (StudioController.panelOpen) {
                StudioPanel(
                    health = StudioController.health,
                    onDismiss = { StudioController.panelOpen = false },
                    onEnd = requestEnd,
                )
            }
            // One tap may not end what an audience is watching (macOS §D37,
            // iOS §8.8, tvOS's Menu): the same question on every platform.
            if (askEnd) {
                androidx.compose.material3.AlertDialog(
                    onDismissRequest = { askEnd = false },
                    title = { Text("End the broadcast?") },
                    confirmButton = {
                        androidx.compose.material3.TextButton(onClick = {
                            askEnd = false
                            scope.launch { StudioController.end() }
                        }) { Text("End Broadcast") }
                    },
                    dismissButton = {
                        androidx.compose.material3.TextButton(onClick = { askEnd = false }) {
                            Text("Keep Streaming")
                        }
                    },
                )
            }
        }
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    playerViewRef = this
                    // TV owns the remote through tvPlaybackKeys and draws its
                    // own overlay, so Media3's controller must not exist there.
                    // It was enabled unconditionally, and the recorded
                    // invariant "the controller never shows on TV" is FALSE in
                    // the ENDED state: at the end of a film it appeared with
                    // nothing focused, and its visibility listener re-armed the
                    // Back handler on each toggle, so escaping took four BACK
                    // presses. On the Fire TV the same controller took focus at
                    // t+4s and the film never started at all.
                    useController = !isTv
                    keepScreenOn = true
                    setShowNextButton(spec.queue.size > 1)
                    setShowPreviousButton(spec.queue.size > 1)
                    setShowSubtitleButton(true)   // archive files rarely carry tracks; harmless when absent
                    setControllerVisibilityListener(
                        PlayerView.ControllerVisibilityListener { visibility ->
                            if (BuildConfig.DEBUG) android.util.Log.i("AWPLAYER", "controller visibility=$visibility")
                            controlsVisible = visibility == View.VISIBLE
                        },
                    )
                    // Registering this listener is what makes Media3 draw the
                    // fullscreen button. Toggle landscape + immersive system bars;
                    // both are restored on dispose (the player shares the Activity).
                    setFullscreenButtonClickListener { isFullScreen ->
                        val activity = ctx.findActivity() ?: return@setFullscreenButtonClickListener
                        if (isFullScreen) {
                            activity.requestedOrientation =
                                ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                            activity.setImmersive(true)
                        } else {
                            activity.requestedOrientation =
                                ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                            activity.setImmersive(false)
                        }
                    }
                }
            },
            update = { view ->
                view.player = player
                // While the Studio owns the video output, the player renders
                // into the engine's texture instead of this view (§6.2j).
                StudioController.filmSurface?.let { player.setVideoSurface(it) }
                val wantController = !isTv && !inPip
                // Captions keep out of the edge a television cuts, and stand over the time
                // readout while it shows. Padding, not setBottomPaddingFraction: a WebVTT
                // cue names its own line and ignores the fraction.
                if (isTv) view.subtitleView?.run {
                    setBottomPaddingFraction(0f)
                    val floor = ((if (overlayVisible) 78 else 27) * resources.displayMetrics.density).toInt()
                    if (paddingBottom != floor) setPadding(0, 0, 0, floor)
                }
                if (view.useController != wantController) {
                    view.useController = wantController
                    if (!wantController) view.hideController()
                }
            },
            modifier = Modifier.fillMaxSize().onGloballyPositioned { c ->
                val b = c.boundsInWindow()
                PlaybackPresence.viewBounds.value = android.graphics.Rect(
                    b.left.toInt(), b.top.toInt(), b.right.toInt(), b.bottom.toInt())
            },
        )

        // Phone: a slim top bar that fades WITH the transport controls — back,
        // the title on one line, and an options button (captions / speed /
        // copies / autoplay). The synopsis is not drawn over a film on a
        // phone: three lines of prose across a 4:3 frame was the "unnecessary
        // text" a user reported, and the sheet below is where the real
        // choices live. TV keeps its title + description overlay (TV-DESIGN).
        if (!isTv) {
            AnimatedVisibility(
                visible = overlayVisible,
                enter = fadeIn(),
                exit = fadeOut(),
                modifier = Modifier.align(Alignment.TopStart).fillMaxWidth(),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(
                            Brush.verticalGradient(
                                listOf(Color.Black.copy(alpha = 0.6f), Color.Transparent),
                            ),
                        )
                        .windowInsetsPadding(WindowInsets.systemBars)
                        .padding(horizontal = 4.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = { nav.pop() }) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back", tint = Color.White)
                    }
                    Text(
                        text = nowTitle,
                        style = MaterialTheme.typography.titleMedium,
                        color = Color.White,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    listPosition?.let {
                        Text(
                            it,
                            style = MaterialTheme.typography.labelLarge,
                            color = Color.White,
                            maxLines = 1,
                            modifier = Modifier.padding(start = 8.dp, end = 4.dp),
                        )
                    }
                    if (CastSupport.IS_SUPPORTED) {
                        // Sized explicitly: unbounded in a Row, the
                        // MediaRouteButton measured to the whole remaining
                        // width and a full screen of height, which pushed the
                        // title and options button off screen and centred the
                        // back arrow mid-film (Pixel 8a, first build).
                        AndroidView(
                            factory = { ctx -> CastSupport.createCastButton(ctx) ?: View(ctx) },
                            modifier = Modifier.padding(horizontal = 4.dp).size(48.dp),
                        )
                    }
                    IconButton(onClick = { showPhoneMenu = true }) {
                        Icon(Icons.Default.MoreVert, contentDescription = "Player options", tint = Color.White)
                    }
                }
            }
        }

        if (!isTv && surf != null) {
            AnimatedVisibility(
                visible = overlayVisible,
                enter = fadeIn(),
                exit = fadeOut(),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .windowInsetsPadding(WindowInsets.systemBars)
                    .padding(top = 56.dp),
            ) {
                Row(
                    modifier = Modifier.background(Color.Black.copy(alpha = 0.6f), CircleShape),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IconButton(onClick = { showWhatsOn = false; surf(-1) }) {
                        Icon(Icons.Default.KeyboardArrowUp, contentDescription = "Previous channel", tint = Color.White)
                    }
                    Text(
                        spec.subtitle.orEmpty(),
                        style = MaterialTheme.typography.titleSmall,
                        color = Color.White,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .clickable(enabled = onNow?.synopsis?.isNotBlank() == true, onClickLabel = "What is on") {
                                showWhatsOn = !showWhatsOn
                                // Held long enough to read, then the chrome's own timing returns.
                                playerViewRef?.controllerShowTimeoutMs =
                                    if (showWhatsOn) WHATS_ON_HOLD_MS else PlayerControlView.DEFAULT_SHOW_TIMEOUT_MS
                                playerViewRef?.showController()
                            }
                            .widthIn(min = 96.dp, max = 220.dp)
                            .padding(vertical = 12.dp),
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                    )
                    IconButton(onClick = { showWhatsOn = false; surf(1) }) {
                        Icon(Icons.Default.KeyboardArrowDown, contentDescription = "Next channel", tint = Color.White)
                    }
                }
            }
        }

        if (!isTv && surf != null) {
            AnimatedVisibility(
                visible = overlayVisible && showWhatsOn,
                enter = fadeIn(),
                exit = fadeOut(),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .windowInsetsPadding(WindowInsets.systemBars)
                    .padding(top = 112.dp, start = 16.dp, end = 16.dp),
            ) {
                onNow?.let { WhatsOnCard(it) { showWhatsOn = false } }
            }
            LaunchedEffect(overlayVisible) {
                if (!overlayVisible && showWhatsOn) {
                    showWhatsOn = false
                    playerViewRef?.controllerShowTimeoutMs = PlayerControlView.DEFAULT_SHOW_TIMEOUT_MS
                }
            }
        }

        AnimatedVisibility(
            visible = isTv && overlayVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.TopStart).fillMaxWidth(),
        ) {
            // A top scrim keeps white text legible over bright frames (the
            // bottom transport bar already has Media3's own scrim).
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(
                        Brush.verticalGradient(
                            listOf(Color.Black.copy(alpha = 0.9f), Color.Black.copy(alpha = 0.7f), Color.Transparent),
                        ),
                    )
                    .windowInsetsPadding(WindowInsets.systemBars)
                    // TVs report no system-bar insets, so the phone's 20/16dp
                    // put the title hard against the panel edge where overscan
                    // clips it (docs/TV-DESIGN.md §4.2 — artwork may cross that
                    // line, text may not). Caught on the emulator.
                    .padding(
                        horizontal = if (isTv) TvDims.OverscanH else 20.dp,
                        vertical = if (isTv) TvDims.OverscanV else 16.dp,
                    ),
            ) {
                if (surf != null) {
                    Text(
                        text = spec.subtitle.orEmpty().uppercase(),
                        style = MaterialTheme.typography.labelLarge,
                        color = Color.White.copy(alpha = 0.85f),
                    )
                }
                listPosition?.let {
                    Text(
                        text = it,
                        style = MaterialTheme.typography.labelLarge,
                        color = Color.White.copy(alpha = 0.85f),
                    )
                }
                Text(
                    text = nowTitle,
                    style = MaterialTheme.typography.titleLarge,
                    color = Color.White,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                // On a channel the description is the program's own, never the queue's channel name.
                (if (surf != null) onNow?.synopsis else nowDescription)?.takeIf { it.isNotBlank() }?.let { desc ->
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = desc,
                        style = MaterialTheme.typography.bodyMedium,
                        color = Color.White.copy(alpha = 0.85f),
                        maxLines = 3,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (surf != null) {
                        onNow?.synopsisProvenance?.let {
                            Text(
                                text = it,
                                style = MaterialTheme.typography.labelMedium,
                                color = Color.White.copy(alpha = 0.7f),
                            )
                        }
                    }
                }
            }
        }

        AnimatedVisibility(
            visible = isTv && overlayVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth(),
        ) { app.archivewatch.android.ui.tv.TvTransportReadout(player, spec.runtimeSeconds) }

        // The Cast affordance is Google's own MediaRouteButton (device picker,
        // connection states and accessibility for free), placed in the phone
        // top bar above. Renders nothing when Cast is unusable.

        upNext?.let { next ->
            UpNextCard(
                title = next.title,
                isTv = isTv,
                onPlay = {
                    val at = nav.stack.indexOfLast { it is app.archivewatch.android.ui.Route.Player }
                    if (at >= 0) nav.stack[at] = app.archivewatch.android.ui.Route.Player(PlaySpec(
                        id = next.archiveID,
                        title = next.title,
                        description = next.synopsis,
                        url = next.downloadURL!!,
                        captions = next.captions ?: emptyList(),
                        runtimeSeconds = next.runtimeSeconds,
                    ))
                },
                onCancel = { upNext = null; if (isTv) nav.pop() },
                modifier = Modifier.align(Alignment.BottomEnd),
            )
        }

        if (!isTv && showPhoneMenu) {
            PhonePlayerOptionsSheet(
                player = player,
                audioSync = audioSync,
                spec = spec,
                captions = nowCaptions,
                container = container,
                onDismiss = { showPhoneMenu = false },
            )
        }

        if (isTv && showTvMenu) {
            TvPlayerOptionsPanel(
                player = player,
                audioSync = audioSync,
                spec = spec,
                captions = nowCaptions,
                container = container,
                onDismiss = { showTvMenu = false },
                onOpenTitle = { id ->
                    // Leave the lineup for the film's own Detail: the player
                    // route pops and Detail pushes over the lineup's landing
                    // page, so Back returns to Party Play (tvOS twin).
                    nav.pop(); nav.openItem(id)
                },
            )
        }
    }
}

/**
 * The phone's in-player options: Subtitles, Speed, Copies, Autoplay — the
 * things a viewer actually reaches for mid-film, on a native M3 bottom sheet
 * (the iOS player's menu, in the Android idiom). Media3's own gear covers
 * speed too; this sheet is the one place ALL of them are discoverable.
 */
@androidx.annotation.OptIn(UnstableApi::class)
@kotlin.OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PhonePlayerOptionsSheet(
    player: ExoPlayer,
    audioSync: app.archivewatch.android.player.AudioSyncOffset,
    spec: PlaySpec,
    captions: List<app.archivewatch.android.data.Caption>,
    container: AppContainer,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val autoplay by container.settings.autoplayNext.collectAsState(initial = false)
    var speed by remember { androidx.compose.runtime.mutableFloatStateOf(player.playbackParameters.speed) }
    var textOff by remember {
        mutableStateOf(player.trackSelectionParameters.disabledTrackTypes.contains(C.TRACK_TYPE_TEXT))
    }
    val tracks = remember(spec.id) { subtitleTracks(player) }
    var shownTrack by remember { mutableStateOf(shownSubtitle(player)) }
    var versions by remember {
        mutableStateOf<List<app.archivewatch.android.data.ArchiveVersions.Version>?>(null)
    }
    var chosenVersion by remember {
        mutableStateOf(app.archivewatch.android.data.ArchiveVersions.playingKey(context, spec.id, spec.url))
    }
    LaunchedEffect(spec.id) {
        if (spec.queue.isEmpty()) versions = if (app.archivewatch.android.studio.StudioRoomCopy.isActive(spec.id)) null else app.archivewatch.android.data.ArchiveVersions.list(spec.id, spec.url)
    }

    app.archivewatch.android.ui.AppSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        Column(
            Modifier
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(bottom = 16.dp),
        ) {
            // A channel keeps the one clock: no skipping its programs.
            if (spec.channelIndex == null && player.hasNextMediaItem()) {
                ListItem(
                    headlineContent = {
                        Text(when {
                            spec.playlist -> "Next"
                            spec.persistProgress -> "Play next episode"
                            else -> "Play next"
                        })
                    },
                    modifier = Modifier.clickable { player.skipInQueue(forward = true); onDismiss() },
                )
                HorizontalDivider()
            }
            if (spec.playlist && player.hasPreviousMediaItem()) {
                ListItem(
                    headlineContent = { Text("Previous") },
                    modifier = Modifier.clickable { player.skipInQueue(forward = false); onDismiss() },
                )
                HorizontalDivider()
            }

            Text(
                "Speed",
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, top = 12.dp, bottom = 4.dp),
            )
            // Scrollable: six chips overflow a phone width, and a wrapped
            // chip reading "2.0" over "x" was on the glass (Pixel 8a).
            Row(
                Modifier
                    .fillMaxWidth()
                    .horizontalScroll(rememberScrollState())
                    .padding(horizontal = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f).forEach { s ->
                    FilterChip(
                        selected = speed == s,
                        onClick = {
                            speed = s
                            player.setPlaybackSpeed(s)
                        },
                        label = {
                            // "2.0x" is four glyphs of nothing; trailing
                            // zeros go, so the row reads 0.5x 0.75x 1x …
                            val t = if (s == s.toInt().toFloat()) s.toInt().toString()
                                    else s.toString().trimEnd('0').trimEnd('.')
                            Text(t + "x", maxLines = 1)
                        },
                    )
                }
            }

            Text(
                "Subtitles",
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 16.dp, top = 16.dp, bottom = 4.dp),
            )
            if (tracks.isEmpty()) {
                Text(
                    "No subtitles are published for this version. Use Get Subtitles on the title page.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp),
                )
            } else {
                ListItem(
                    headlineContent = { Text("Off") },
                    leadingContent = { RadioButton(selected = textOff, onClick = null) },
                    modifier = Modifier.clickable {
                        player.trackSelectionParameters = player.trackSelectionParameters
                            .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
                        textOff = true
                    },
                )
                tracks.forEach { t ->
                    ListItem(
                        headlineContent = { Text(t.label.orEmpty()) },
                        leadingContent = { RadioButton(selected = !textOff && shownTrack == t.label, onClick = null) },
                        modifier = Modifier.clickable {
                            chooseSubtitle(player, t)
                            textOff = false
                            shownTrack = t.label
                        },
                    )
                }
            }

            versions?.takeIf { it.isNotEmpty() }?.let { v ->
                Text(
                    "Versions",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 16.dp, top = 16.dp, bottom = 4.dp),
                )
                v.forEach { ver ->
                    ListItem(
                        headlineContent = { Text(ver.label) },
                        leadingContent = { RadioButton(selected = chosenVersion == ver.choiceKey, onClick = null) },
                        modifier = Modifier.clickable {
                            app.archivewatch.android.data.ArchiveVersions.choose(context, spec.id, ver)
                            chosenVersion = ver.choiceKey
                            val pos = player.currentPosition
                            player.currentMediaItem?.buildUpon()?.setUri(ver.url)?.build()?.let {
                                player.setMediaItem(it, pos)
                                player.prepare()
                                player.play()
                            }
                            onDismiss()
                        },
                    )
                }
            }

            // Only where it acts: a film the viewer chose. A lineup or an
            // episode run always advances, so the switch there did nothing.
            if (spec.queue.isEmpty() && spec.persistProgress && spec.channelIndex == null) {
            HorizontalDivider(Modifier.padding(top = 12.dp))
            ListItem(
                headlineContent = { Text("Autoplay next") },
                trailingContent = {
                    Switch(
                        checked = autoplay,
                        onCheckedChange = { on -> scope.launch { container.settings.setAutoplayNext(on) } },
                    )
                },
            )
            }

            // A Cast receiver plays its own sound against its own picture; the
            // nudge acts only on this device's player.
            if (!CastSupport.isCasting()) {
                var syncMs by remember { androidx.compose.runtime.mutableIntStateOf(audioSync.offsetMs) }
                HorizontalDivider(Modifier.padding(top = 12.dp))
                ListItem(
                    headlineContent = { Text("Audio Sync") },
                    trailingContent = {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            androidx.compose.material3.TextButton(
                                onClick = { audioSync.nudge(-1); syncMs = audioSync.offsetMs },
                                enabled = syncMs > -app.archivewatch.android.player.AudioSyncOffset.LIMIT_MS,
                            ) { Text("Earlier") }
                            Text(
                                app.archivewatch.android.player.AudioSyncOffset.label(syncMs),
                                style = MaterialTheme.typography.bodyMedium,
                                modifier = Modifier.widthIn(min = 52.dp),
                                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                            )
                            androidx.compose.material3.TextButton(
                                onClick = { audioSync.nudge(1); syncMs = audioSync.offsetMs },
                                enabled = syncMs < app.archivewatch.android.player.AudioSyncOffset.LIMIT_MS,
                            ) { Text("Later") }
                        }
                    },
                )
            }
        }
    }
}

/**
 * The tvOS transport-bar menu, as the native Android TV in-player options
 * panel (D-pad UP / MENU): Play Next, Mute, Subtitles, Autoplay Next, and
 * Choose a Copy — mid-film, position-preserving.
 */
@Composable
private fun TvPlayerOptionsPanel(
    player: androidx.media3.exoplayer.ExoPlayer,
    audioSync: app.archivewatch.android.player.AudioSyncOffset,
    spec: PlaySpec,
    captions: List<app.archivewatch.android.data.Caption>,
    container: AppContainer,
    onDismiss: () -> Unit,
    onOpenTitle: (String) -> Unit = {},
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var muted by remember { mutableStateOf(player.volume == 0f) }
    val autoplay by container.settings.autoplayNext.collectAsState(initial = false)
    var versions by remember {
        mutableStateOf<List<app.archivewatch.android.data.ArchiveVersions.Version>?>(null)
    }
    var chosenVersion by remember {
        mutableStateOf(app.archivewatch.android.data.ArchiveVersions.playingKey(context, spec.id, spec.url))
    }
    var textOff by remember {
        mutableStateOf(player.trackSelectionParameters.disabledTrackTypes.contains(C.TRACK_TYPE_TEXT))
    }
    val tracks = remember(spec.id) { subtitleTracks(player) }
    var shownTrack by remember { mutableStateOf(shownSubtitle(player)) }
    LaunchedEffect(spec.id) {
        if (spec.queue.isEmpty()) {
            versions = if (app.archivewatch.android.studio.StudioRoomCopy.isActive(spec.id)) null else app.archivewatch.android.data.ArchiveVersions.list(spec.id, spec.url)
        }
    }
    val firstFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    ClaimInitialFocus(firstFocus)

    Box(Modifier.fillMaxSize().background(Color(0x99000000))) {
        Column(
            Modifier
                .align(Alignment.CenterEnd)
                .fillMaxHeight()
                .fillMaxWidth(0.42f)
                .background(Color(0xFF141414))
                .padding(horizontal = 32.dp, vertical = TvDims.OverscanV),
        ) {
            Text(
                "Player Options",
                style = MaterialTheme.typography.titleMedium,
                color = Color.White,
                modifier = Modifier.padding(bottom = 14.dp),
            )
            LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                // A channel keeps the one clock: no skipping its programs.
                val canSkip = spec.channelIndex == null && player.hasNextMediaItem()
                val canGoBack = spec.playlist && player.hasPreviousMediaItem()
                if (canSkip) {
                    item(key = "next") {
                        val label = when {
                            spec.playlist -> "Next"
                            spec.persistProgress -> "Play Next Episode"
                            else -> "Play Next"
                        }
                        TvMenuRow(label, null, firstFocus) {
                            player.skipInQueue(forward = true); onDismiss()
                        }
                    }
                }
                if (canGoBack) {
                    item(key = "previous") {
                        TvMenuRow("Previous", null, if (canSkip) null else firstFocus) {
                            player.skipInQueue(forward = false); onDismiss()
                        }
                    }
                }
                item(key = "mute") {
                    TvMenuRow(
                        if (muted) "Unmute" else "Mute",
                        null,
                        if (canSkip || canGoBack) null else firstFocus,
                    ) {
                        muted = !muted
                        player.volume = if (muted) 0f else 1f
                    }
                }
                // An EPHEMERAL lineup (Party Play, a channel) is a wall of films
                // the viewer did not choose, so it raises "what IS this?" and
                // "keep this" — TV-DESIGN §4.10. Open Title leaves the lineup for
                // the film's Detail (playlist, favorite, read about it).
                // Remember writes the history record now, without the 60 s gate.
                if (!spec.persistProgress) {
                    item(key = "open") {
                        val title = player.currentMediaItem?.mediaMetadata?.title?.toString() ?: spec.title
                        TvMenuRow("Open title", title.take(28), null) {
                            onOpenTitle(player.currentMediaItem?.mediaId ?: spec.id)
                        }
                    }
                    item(key = "remember") {
                        TvMenuRow("Remember this film", "Adds it to your watch history", null) {
                            val id = player.currentMediaItem?.mediaId ?: spec.id
                            scope.launch {
                                container.userState.recordHistory(id, player.duration.coerceAtLeast(0L))
                            }
                            onDismiss()
                        }
                    }
                }
                if (spec.queue.isEmpty() && spec.persistProgress && spec.channelIndex == null) {
                    item(key = "autoplay") {
                        TvMenuRow("Autoplay next", if (autoplay) "On" else "Off", null) {
                            scope.launch { container.settings.setAutoplayNext(!autoplay) }
                        }
                    }
                }
                if (tracks.isNotEmpty()) {
                    item(key = "subs-head") {
                        Text("Subtitles", style = MaterialTheme.typography.labelLarge,
                            color = Color(0xFF9A9A9A), modifier = Modifier.padding(top = 10.dp))
                    }
                    item(key = "subs-off") {
                        TvMenuRow("Off", if (textOff) "✓" else null, null) {
                            player.trackSelectionParameters = player.trackSelectionParameters
                                .buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
                            textOff = true
                        }
                    }
                    items(tracks.size, key = { "sub" + it }) { i ->
                        val t = tracks[i]
                        TvMenuRow(t.label.orEmpty(), if (!textOff && shownTrack == t.label) "✓" else null, null) {
                            chooseSubtitle(player, t)
                            textOff = false
                            shownTrack = t.label
                        }
                    }
                }
                versions?.takeIf { it.isNotEmpty() }?.let { v ->
                    item(key = "ver-head") {
                        Text("Versions", style = MaterialTheme.typography.labelLarge,
                            color = Color(0xFF9A9A9A), modifier = Modifier.padding(top = 10.dp))
                    }
                    val copies = v.uniqueBy { it.choiceKey }
                    items(copies.size, key = { copies[it].choiceKey }) { i ->
                        val ver = copies[i]
                        TvMenuRow(ver.label, if (chosenVersion == ver.choiceKey) "✓" else null, null) {
                            app.archivewatch.android.data.ArchiveVersions.choose(context, spec.id, ver)
                            chosenVersion = ver.choiceKey
                            // Swap mid-film, keeping the seat: buildUpon keeps
                            // metadata + subtitle configs; only the uri moves.
                            val pos = player.currentPosition
                            player.currentMediaItem?.buildUpon()?.setUri(ver.url)?.build()?.let {
                                player.setMediaItem(it, pos)
                                player.prepare()
                                player.play()
                            }
                            onDismiss()
                        }
                    }
                }
                item(key = "sync-head") {
                    Text("Audio Sync", style = MaterialTheme.typography.labelLarge,
                        color = Color(0xFF9A9A9A), modifier = Modifier.padding(top = 10.dp))
                }
                item(key = "sync") {
                    var syncMs by remember { androidx.compose.runtime.mutableIntStateOf(audioSync.offsetMs) }
                    // Bottom room for the focused pill's ring, which the list clipped.
                    Row(
                        Modifier.padding(bottom = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        app.archivewatch.android.ui.tv.TvActionPill("Earlier", {
                            audioSync.nudge(-1); syncMs = audioSync.offsetMs
                        })
                        Text(
                            app.archivewatch.android.player.AudioSyncOffset.label(syncMs),
                            style = MaterialTheme.typography.bodyMedium, color = Color.White,
                            modifier = Modifier.widthIn(min = 56.dp),
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                        )
                        app.archivewatch.android.ui.tv.TvActionPill("Later", {
                            audioSync.nudge(1); syncMs = audioSync.offsetMs
                        })
                    }
                }
            }
        }
    }
}

@Composable
private fun TvMenuRow(
    label: String,
    trailing: String?,
    focusRequester: androidx.compose.ui.focus.FocusRequester?,
    onClick: () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .tvFocusable(
                onClick = onClick,
                focusRequester = focusRequester,
                shape = RoundedCornerShape(10.dp),
                scaleWhenFocused = 1.02f,
            )
            .background(Color(0xFF1F1F1F), RoundedCornerShape(10.dp))
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // No line cap: a copy's label beside its check mark ran to three
        // lines and was cut ("Archive deri…"); the panel scrolls.
        Text(label, style = MaterialTheme.typography.bodyMedium, color = Color.White,
            modifier = Modifier.weight(1f))
        trailing?.let {
            Text(it, style = MaterialTheme.typography.bodyMedium, color = Color.White.copy(alpha = 0.75f),
                modifier = Modifier.padding(start = 10.dp))
        }
    }
}

/** A title that failed leaves the player idle, where a seek alone plays
 *  nothing: Next is how a viewer gets past it. */
private fun Player.skipInQueue(forward: Boolean) {
    if (forward) seekToNextMediaItem() else seekToPreviousMediaItem()
    if (playbackState == Player.STATE_IDLE) {
        prepare()
        play()
    }
}

/** The first More Like This film the viewer has not finished, playable. */
private suspend fun nextFilm(container: AppContainer, id: String): app.archivewatch.android.data.CatalogItem? {
    val db = container.catalog.awaitDb()
    val current = db.item(id) ?: return null
    val done = container.userState.completedIDs()
    for (candidate in db.related(current, 20)) {
        if (candidate.archiveID == id || candidate.archiveID in done) continue
        val full = db.item(candidate.archiveID) ?: continue
        if (full.downloadURL != null) return full
    }
    return null
}

/** Up next, with a countdown that can be stopped (the web's end card). */
@Composable
private fun UpNextCard(
    title: String,
    isTv: Boolean,
    onPlay: () -> Unit,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var seconds by remember(title) { androidx.compose.runtime.mutableIntStateOf(8) }
    LaunchedEffect(title) {
        while (seconds > 0) { delay(1_000); seconds -= 1 }
        onPlay()
    }
    val playFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    Column(
        modifier
            .zIndex(20f)
            .windowInsetsPadding(WindowInsets.systemBars)
            .padding(if (isTv) TvDims.OverscanH else 16.dp)
            .background(Color(0xE6141414), androidx.compose.foundation.shape.RoundedCornerShape(16.dp))
            .padding(20.dp)
            .widthIn(max = 420.dp),
    ) {
        Text("Up next · $seconds s", style = MaterialTheme.typography.labelLarge, color = Color.White.copy(alpha = 0.8f))
        Text(title, style = MaterialTheme.typography.titleMedium, color = Color.White,
             maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp, bottom = 12.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            if (isTv) {
                app.archivewatch.android.ui.tv.TvActionPill("Play Now", onPlay, focusRequester = playFocus, primary = true)
                app.archivewatch.android.ui.tv.TvActionPill("Cancel", onCancel)
            } else {
                androidx.compose.material3.Button(onClick = onPlay) { Text("Play now") }
                androidx.compose.material3.TextButton(onClick = onCancel) { Text("Cancel", color = Color.White) }
            }
        }
    }
    if (isTv) LaunchedEffect(Unit) { runCatching { playFocus.requestFocus() } }
}

/** The subtitle tracks this copy really has: the published ones and the file the
 *  viewer fetched, which the menus had never listed. */
private fun subtitleTracks(player: Player): List<MediaItem.SubtitleConfiguration> =
    player.currentMediaItem?.localConfiguration?.subtitleConfigurations.orEmpty()

/** The label of the track on screen. By label, not language: a film can carry two
 *  English ones. */
private fun shownSubtitle(player: Player): String? =
    player.currentTracks.groups.firstOrNull { it.type == C.TRACK_TYPE_TEXT && it.isSelected }?.let { g ->
        (0 until g.length).firstOrNull { g.isTrackSelected(it) }?.let { g.getTrackFormat(it).label }
    }

private fun chooseSubtitle(player: Player, track: MediaItem.SubtitleConfiguration) {
    val params = player.trackSelectionParameters.buildUpon()
        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
        .setPreferredTextLanguage(track.language)
    for (g in player.currentTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }) {
        val i = (0 until g.length).firstOrNull { g.getTrackFormat(it).label == track.label } ?: continue
        params.setOverrideForType(androidx.media3.common.TrackSelectionOverride(g.mediaTrackGroup, i))
        break
    }
    player.trackSelectionParameters = params.build()
}

/**
 * The published tracks (Decision 039), plus the OpenSubtitles file the viewer
 * fetched with Get Subtitles, which lives in the cache as a VTT and was never
 * handed to the player. English defaults on; a fetched file defaults on only
 * when nothing published does.
 */
internal fun subtitleConfigurations(
    context: android.content.Context,
    archiveID: String,
    captions: List<app.archivewatch.android.data.Caption>,
): List<MediaItem.SubtitleConfiguration> {
    val published = captions.map { c ->
        MediaItem.SubtitleConfiguration.Builder(c.url.toUri())
            .setMimeType(if (c.format == "vtt") MimeTypes.TEXT_VTT else MimeTypes.APPLICATION_SUBRIP)
            .setLanguage(c.lang)
            .setLabel(c.displayLabel)
            .setSelectionFlags(if (c.lang == "en") C.SELECTION_FLAG_DEFAULT else 0)
            .build()
    }
    val fetched = app.archivewatch.android.data.OpenSubtitlesClient.cachedVTT(context, archiveID)
        ?: return published
    return published + MediaItem.SubtitleConfiguration.Builder(android.net.Uri.fromFile(fetched))
        .setMimeType(MimeTypes.TEXT_VTT)
        .setLanguage("en")
        .setLabel("English (OpenSubtitles)")
        .setSelectionFlags(if (captions.none { it.lang == "en" }) C.SELECTION_FLAG_DEFAULT else 0)
        .build()
}

/** Decision 077: a film that has shown nothing in 25 seconds is answered too, not only
 *  one that reports an error. */
private fun armStart(
    player: Player, scope: kotlinx.coroutines.CoroutineScope,
    current: () -> kotlinx.coroutines.Job?, set: (kotlinx.coroutines.Job) -> Unit,
    began: () -> Boolean, late: () -> Unit,
) {
    current()?.cancel()
    set(scope.launch {
        kotlinx.coroutines.delay(25_000)
        if (!began() && player.playWhenReady) late()
    })
}

private fun firstCopy(context: android.content.Context, id: String, url: String): String =
    if (app.archivewatch.android.ui.DeepLinks.failCopies > 0) "https://archive.org/download/aw-no-such-item/none.mp4"
    else app.archivewatch.android.data.ArchiveVersions.preferredURL(context, id, url)
