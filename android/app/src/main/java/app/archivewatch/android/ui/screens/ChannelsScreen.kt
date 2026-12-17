package app.archivewatch.android.ui.screens

import app.archivewatch.android.ui.uniqueBy
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.focus.focusRequester
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Brush
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.Mood
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Newspaper
import androidx.compose.material.icons.filled.Nightlight
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Science
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.TheaterComedy
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.guide
import app.archivewatch.android.data.ChannelArrangement
import app.archivewatch.android.data.ChannelScheduler
import app.archivewatch.android.data.GuideChannel
import app.archivewatch.android.data.CatalogFacet
import app.archivewatch.android.data.CatalogFacets
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.FacetOption
import kotlinx.coroutines.flow.first
import app.archivewatch.android.data.ChannelSurf
import app.archivewatch.android.data.ScheduledProgram
import app.archivewatch.android.ui.EmptyState
import app.archivewatch.android.ui.LoadingBox
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.tv.TvPageHeader
import app.archivewatch.android.ui.tv.TvActionPill
import app.archivewatch.android.ui.tv.LocalIsTelevision
import androidx.compose.foundation.verticalScroll
import app.archivewatch.android.ui.tv.TvRefineChip
import app.archivewatch.android.ui.tv.TvConfirm
import androidx.compose.foundation.layout.offset
import androidx.compose.ui.draw.drawBehind
import app.archivewatch.android.ui.theme.BrandSurfaceHigh
import app.archivewatch.android.ui.theme.BrandSelected
import app.archivewatch.android.ui.tv.TvType
import app.archivewatch.android.ui.tv.TvDims
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.foundation.focusGroup
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.onFocusChanged
import app.archivewatch.android.ui.tv.ClaimInitialFocus
import app.archivewatch.android.ui.tv.tvFocusable
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.theme.colorFromHex
import kotlinx.coroutines.launch
import java.util.Date

// Channels (PARITY §5, ANDROID-DESIGN §4.6): the proportional EPG guide in the
// Material idiom. Same anatomy as tvOS/iOS: a sticky half-hour ruler, a fixed
// channel rail, program blocks sized to runtime on a shared time window —
// vertical scrolling only, with the window shifted by chevrons (±90 min,
// clamped to the broadcast day) and a NOW snap-back. Tap a block to tune in
// joined-in-progress: the lineup rides the existing Media3 queue with vintage
// commercials woven between programs; channel playback never persists resume
// progress (same rule as the Apple apps).

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun ChannelsScreen(container: AppContainer, nav: Nav) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    val userChanges by container.userState.changes.collectAsState()
    var windowStartMs by remember { mutableStateOf<Long?>(null) }   // null = live
    var showCreate by remember { mutableStateOf(false) }
    var retry by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    // The first slot the published schedule carries: the guide cannot shift
    // earlier than the timeline it has. Null = no schedule, so the preset
    // rows are replaced by a Retry row.
    var scheduleFloorMs by remember { mutableStateOf<Long?>(null) }
    var scheduleMissing by remember { mutableStateOf(false) }
    // The guide's clock, on the minute: read once at composition, the now line
    // and the live window froze for as long as the screen stayed open.
    var clockMs by remember { androidx.compose.runtime.mutableLongStateOf(System.currentTimeMillis()) }
    androidx.compose.runtime.LaunchedEffect(Unit) {
        while (true) {
            kotlinx.coroutines.delay(60_000L - System.currentTimeMillis() % 60_000L)
            clockMs = System.currentTimeMillis()
        }
    }

    val guide by produceState<List<GuideChannel>?>(null, dbVersion, userChanges, retry) {
        val db = container.catalog.awaitDb()
        val nowMs = System.currentTimeMillis()
        // User channels lead the guide (same as the Apple apps).
        val playlists = container.userState.playlists().associateBy { it.id }
        // One with nothing to play (its playlist deleted or emptied) stays, so
        // it can be deleted: it was saved and shown nowhere.
        val user = container.userState.userChannels().map { uc ->
            uc.playlistID?.let { pid ->
                val ids = playlists[pid]?.archiveIDs.orEmpty().take(300)
                val programs = ChannelScheduler.playlistPrograms(db.itemsByIDs(ids))
                return@map GuideChannel("user-${uc.id}", uc.name, "#0047FF",
                    if (programs.isEmpty()) emptyList() else ChannelScheduler.loop(programs, nowMs))
            }
            // full = true: the lite list row carries no downloadURL, so this
            // filter emptied every pool and the guide rendered ZERO rows
            // (measured on the Google TV 2026-09-03 — the fourth surface the
            // lite row silently broke, after the hero, Party Play and the
            // marathon).
            val pool = db.browse(
                contentType = uc.contentType, genre = uc.genre,
                decade = uc.decade, limit = 150, full = true, recommendOnly = true,
            ).filter { it.downloadURL != null }
            val slots = ChannelScheduler.schedule("user-${uc.id}", pool, nowMs)
            GuideChannel("user-${uc.id}", uc.name, "#0047FF", slots)
        }
        // Presets play the ONE published timeline (ANDROID-DESIGN §4.6):
        // the same program at the same instant for every viewer anywhere.
        val schedule = container.editorial.channelSchedule(nowMs)
        val fromMs = ChannelScheduler.dayAnchorMs(nowMs)
        val untilMs = nowMs + 26 * 3600_000L
        val presets = if (schedule == null) emptyList() else {
            val ids = schedule.channels.flatMap { ch ->
                ch.slots.filter { it.endMs > fromMs && it.startMs < untilMs }.map { it.id }
            }.distinct()
            val known = db.itemsByIDs(ids).associateBy { it.archiveID }
            schedule.guide(fromMs, untilMs, known)
        }
        scheduleMissing = schedule == null
        scheduleFloorMs = schedule?.firstStartMs
        value = ChannelArrangement.arranged(user + presets,
                                            container.userState.channelOrder()?.ids.orEmpty())
    }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var showArrange by remember { mutableStateOf(false) }
    var showMenu by remember { mutableStateOf(false) }
    var channelMenuFor by remember { mutableStateOf<GuideChannel?>(null) }
    // The channel a remote just moved, and how many moves so far: focus
    // follows it to its new row instead of landing on the first.
    var movedFocus by remember { mutableStateOf<Pair<String, Int>?>(null) }
    // The program focused last, named over the ruler on a television.
    // A channel just made joins the end of an arranged guide, off the page, so
    // the guide goes to it.
    var createdID by remember { mutableStateOf<String?>(null) }
    val guideList = androidx.compose.foundation.lazy.rememberLazyListState()
    val headerFocus = remember { FocusRequester() }
    var focusedProgram by remember { mutableStateOf<Pair<GuideChannel, ScheduledProgram?>?>(null) }

    // The GUIDE below has been TV-aware for a long time (row heights, the
    // initial focus claim, the proportional blocks). Its CHROME was not: a
    // sweep on 2026-09-13 measured the "Channels" title at y=36, above the 54
    // safe top, with Create Channel as an unlabelled 24dp "+" beside it. The
    // same split Settings had — the surface knew it was on a television and
    // its header did not.
    val tvChrome = LocalIsTelevision.current
    Scaffold(
        topBar = {
            if (!tvChrome) {
                TopAppBar(
                    title = { Text("Channels", fontWeight = FontWeight.Bold) },
                    actions = {
                        IconButton(onClick = { showCreate = true }) {
                            Icon(Icons.Default.Add, contentDescription = "Create channel")
                        }
                        Box {
                            IconButton(onClick = { showMenu = true }) {
                                Icon(Icons.Default.MoreVert, contentDescription = "More")
                            }
                            androidx.compose.material3.DropdownMenu(
                                expanded = showMenu, onDismissRequest = { showMenu = false },
                            ) {
                                androidx.compose.material3.DropdownMenuItem(
                                    text = { Text("Arrange channels") },
                                    enabled = !guide.isNullOrEmpty(),
                                    onClick = { showMenu = false; showArrange = true },
                                )
                            }
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.background,
                    ),
                )
            }
        },
        containerColor = MaterialTheme.colorScheme.background,
    ) { padding ->
        val channels = guide
        if (channels == null) { LoadingBox(Modifier.padding(padding)); return@Scaffold }
        if (channels.isEmpty() && scheduleMissing) {
            EmptyState(
                "The channel guide could not be loaded.",
                Modifier.padding(padding),
                onRetry = { retry += 1 },
            )
            return@Scaffold
        }
        val fmt = rememberTimeFormat()
        androidx.compose.runtime.LaunchedEffect(channels, createdID, showCreate) {
            val i = channels.indexOfFirst { it.id == createdID }
            if (i < 0 || showCreate) return@LaunchedEffect
            movedFocus = channels[i].id to ((movedFocus?.second ?: 0) + 1)
            guideList.scrollToItem(i + 1)   // the ruler is item 0
            createdID = null
        }

        val nowMs = clockMs
        val isCompact = with(androidx.compose.ui.platform.LocalDensity.current) {
            androidx.compose.ui.platform.LocalWindowInfo.current.containerSize.width.toDp()
        } < 600.dp
        val windowMinutes = if (isCompact) 120 else 180
        val start = windowStartMs ?: nowMs
        val endMs = start + windowMinutes * 60_000L

        // The deleted row held the focus, which fell to the side menu.
        fun focusNeighbor(ch: GuideChannel) {
            val i = channels.indexOfFirst { it.id == ch.id }
            (channels.getOrNull(i + 1) ?: channels.getOrNull(i - 1))?.let {
                movedFocus = it.id to ((movedFocus?.second ?: 0) + 1)
            }
            focusedProgram = null
        }
        if (showCreate && tvChrome) {
            TvCreateChannel(container) { id -> showCreate = false; id?.let { createdID = "user-$it" } }
            return@Scaffold
        }
        if (showCreate) {
            CreateChannelDialog(container) { id -> showCreate = false; id?.let { createdID = "user-$it" } }
        }
        if (showArrange) {
            ArrangeChannelsDialog(
                channels = channels,
                onDone = { ids ->
                    showArrange = false
                    if (ids != null) scope.launch { container.userState.saveChannelOrder(ids) }
                },
                onDelete = { ch ->
                    scope.launch { container.userState.deleteUserChannel(ch.id.removePrefix("user-")) }
                },
            )
        }
        channelMenuFor?.let { ch ->
            ChannelMenuDialog(
                channel = ch,
                index = channels.indexOfFirst { it.id == ch.id },
                count = channels.size,
                onMove = { step ->
                    channelMenuFor = null
                    ChannelArrangement.moved(channels.map { it.id }, ch.id, step)?.let { ids ->
                        movedFocus = ch.id to ((movedFocus?.second ?: 0) + 1)
                        scope.launch { container.userState.saveChannelOrder(ids) }
                    }
                },
                onDelete = if (ch.id.startsWith("user-")) ({
                    channelMenuFor = null
                    focusNeighbor(ch)
                    scope.launch { container.userState.deleteUserChannel(ch.id.removePrefix("user-")) }
                }) else null,
                onDismiss = { channelMenuFor = null },
            )
        }
        Column(Modifier.fillMaxSize().padding(padding)) {
            if (tvChrome) {
                TvPageHeader(
                    eyebrow = "LIVE",
                    title = "Channels",
                    meta = null,
                    compact = true,
                ) {
                    TvActionPill(label = "Earlier", focusRequester = headerFocus, onClick = {
                        windowStartMs = shift(windowStartMs, -90, nowMs, scheduleFloorMs)
                    })
                    if (windowStartMs != null) {
                        TvActionPill(label = "Now", onClick = { windowStartMs = null })
                    }
                    TvActionPill(label = "Later", onClick = {
                        windowStartMs = shift(windowStartMs, 90, nowMs, scheduleFloorMs)
                    })
                    TvActionPill(label = "Create channel", onClick = { showCreate = true })
                }
            }
            // A television says what is focused here (TV-DESIGN §4.6h); its
            // Earlier, Later and Now are in the header.
            if (tvChrome) {
                val first = channels.firstOrNull()
                FocusLine(
                    // Earlier and Later can leave it off the page.
                    focusedProgram?.takeIf { (_, slot) -> slot == null || (slot.endMs > start && slot.startMs < endMs) }
                        ?: first?.let { ch -> ch to ch.slots.firstOrNull { it.endMs > start } },
                    fmt,
                )
            } else Row(
                Modifier.fillMaxWidth().padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = {
                    windowStartMs = shift(windowStartMs, -90, nowMs, scheduleFloorMs)
                }) {
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, contentDescription = "Earlier")
                }
                Text(
                    "${timeLabel(start, fmt)} – ${timeLabel(endMs, fmt)}",
                    style = MaterialTheme.typography.labelLarge,
                    modifier = Modifier.weight(1f),
                    fontWeight = FontWeight.SemiBold,
                )
                IconButton(onClick = {
                    windowStartMs = shift(windowStartMs, 90, nowMs, scheduleFloorMs)
                }) {
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = "Later")
                }
                if (windowStartMs != null) {
                    Button(onClick = { windowStartMs = null }) { Text("Now") }
                }
            }

            val railW = if (tvChrome) 104.dp else 76.dp
            LazyColumn(Modifier.fillMaxSize(), state = guideList) {
                stickyHeader(key = "ruler") {
                    Ruler(startMs = start, windowMinutes = windowMinutes,
                          railW = railW, isLive = windowStartMs == null)
                }
                items(channels.size, key = { channels[it].id }) { idx ->
                    val ch = channels[idx]
                    ChannelGuideRow(
                        onFocused = { slot -> focusedProgram = ch to slot },
                        exitUpTo = if (tvChrome && idx == 0) headerFocus else null,
                        channel = ch, startMs = start, endMs = endMs,
                        windowMinutes = windowMinutes, railW = railW, nowMs = nowMs,
                        // §3.3 — content, not chrome. Only the FIRST row claims,
                        // and only what is airing NOW: focusing the guide is the
                        // point, and "what's on right now" is what a viewer
                        // opening a TV guide is looking at.
                        claimInitialFocus = LocalIsTelevision.current &&
                            (movedFocus?.let { it.first == ch.id } ?: (idx == 0)),
                        claimKey = movedFocus?.takeIf { it.first == ch.id }?.second,
                        onTune = { slot -> tune(container, nav, channels, idx, slot) },
                        onDelete = if (ch.id.startsWith("user-")) ({
                            focusNeighbor(ch)
                            container.userState.deleteUserChannel(ch.id.removePrefix("user-"))
                        }) else null,
                        onMenu = if (tvChrome) ({ channelMenuFor = ch }) else null,
                    )
                }
                if (scheduleMissing) {
                    item(key = "schedule-missing") {
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                "The channel guide could not be loaded.",
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.weight(1f),
                            )
                            androidx.compose.material3.TextButton(onClick = { retry += 1 }) {
                                Text("Try again")
                            }
                        }
                    }
                }
                item(key = "footer") { Spacer(Modifier.height(24.dp)) }
            }
        }
    }
}

private fun shift(current: Long?, minutes: Long, nowMs: Long, scheduleFloorMs: Long?): Long? {
    val proposed = (current ?: nowMs) + minutes * 60_000L
    // The local broadcast day bounds how far back the guide goes, and never
    // past the first program the published schedule carries.
    val floor = maxOf(ChannelScheduler.dayAnchorMs(nowMs), scheduleFloorMs ?: Long.MIN_VALUE)
    val ceiling = nowMs + 20 * 3600_000L
    val clamped = proposed.coerceIn(floor, ceiling)
    return if (kotlin.math.abs(clamped - nowMs) < 300_000L) null else clamped
}

/** The device's own 12/24-hour setting, in the viewer's zone. */
@Composable
private fun rememberTimeFormat(): java.text.DateFormat {
    val context = LocalContext.current
    return remember(context) { android.text.format.DateFormat.getTimeFormat(context) }
}

private fun timeLabel(ms: Long, fmt: java.text.DateFormat): String = fmt.format(Date(ms))

private suspend fun tune(container: AppContainer, nav: Nav,
                         guide: List<GuideChannel>, index: Int, slot: ScheduledProgram) {
    ChannelSurf.spec(guide, index, slot, channelAds(container))?.let { nav.push(Route.Player(it)) }
}

/** Vintage commercials between programs (#89), same as the Apple apps. */
internal suspend fun channelAds(container: AppContainer): List<CatalogItem> =
    if (!container.settings.channelCommercialBreaks.first()) emptyList()
    else container.catalog.db?.breakCommercials().orEmpty()

/** What the guide has focused: title, then channel, times and year. */
@Composable
private fun FocusLine(shown: Pair<GuideChannel, ScheduledProgram?>?, fmt: java.text.DateFormat) {
    Column(Modifier.padding(start = TvDims.OverscanH, end = TvDims.OverscanH, bottom = 8.dp)) {
        Text(shown?.let { (ch, slot) -> slot?.item?.title ?: ch.title } ?: " ", fontSize = TvType.Heading, fontWeight = FontWeight.SemiBold,
             color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(
            shown?.let { (ch, slot) ->
                if (slot == null) "Nothing to play"
                else listOfNotNull(ch.title, "${timeLabel(slot.startMs, fmt)} – ${timeLabel(slot.endMs, fmt)}",
                              slot.item.year?.toString()).joinToString(" · ")
            } ?: " ",
            fontSize = TvType.Label, color = Color(0xFFB9B9B9), maxLines = 1,
        )
    }
}

/** The window's left edge, then the clock's own :00 and :30 marks where they
 *  fall: evenly spaced labels read "10:52, 11:22". */
@Composable
private fun Ruler(startMs: Long, windowMinutes: Int, railW: androidx.compose.ui.unit.Dp,
                  isLive: Boolean) {
    val fmt = rememberTimeFormat()
    val tv = LocalIsTelevision.current
    val half = 1800_000L
    val firstMark = (startMs / half + 1) * half
    val marks = (0 until windowMinutes / 30).map { firstMark + it * half }
        .filter { it < startMs + (windowMinutes - 15) * 60_000L }
    @Composable
    fun mark(text: String, strong: Boolean, modifier: Modifier = Modifier) = Text(
        text,
        modifier = modifier,
        style = MaterialTheme.typography.labelSmall,
        fontSize = if (tv) TvType.Meta else androidx.compose.ui.unit.TextUnit.Unspecified,
        fontWeight = FontWeight.Bold,
        color = if (strong) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
        maxLines = 1,
        softWrap = false,
    )
    Row(
        Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.background)
            .padding(horizontal = guideInset())
            .padding(bottom = 4.dp),
    ) {
        Spacer(Modifier.width(railW + 4.dp))
        androidx.compose.foundation.layout.BoxWithConstraints(Modifier.weight(1f)) {
            val perMinute = maxWidth / windowMinutes
            mark(if (isLive) "NOW" else timeLabel(startMs, fmt), isLive)
            marks.forEach { t ->
                val x = perMinute * ((t - startMs) / 60_000f)
                // A mark too close to the first would print over it.
                if (x > 64.dp) mark(timeLabel(t, fmt), false, Modifier.offset(x = x))
            }
        }
    }
}

/** The guide's side margin: the overscan line on a television (TV-DESIGN §4.2). */
@Composable
private fun guideInset() = if (LocalIsTelevision.current) TvDims.OverscanH else 8.dp

@Composable
private fun ChannelGuideRow(channel: GuideChannel, startMs: Long, endMs: Long,
                            windowMinutes: Int, railW: androidx.compose.ui.unit.Dp,
                            nowMs: Long, onTune: suspend (ScheduledProgram) -> Unit,
                            onFocused: (ScheduledProgram?) -> Unit = {},
                            exitUpTo: FocusRequester? = null,
                            onDelete: (suspend () -> Unit)? = null,
                            onMenu: (() -> Unit)? = null,
                            claimInitialFocus: Boolean = false,
                            claimKey: Int? = null) {
    val accent = colorFromHex(channel.accentHex) ?: MaterialTheme.colorScheme.primary
    val fmt = rememberTimeFormat()
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val isTv = LocalIsTelevision.current
    var confirmDelete by remember { mutableStateOf(false) }
    if (confirmDelete && onDelete != null && isTv) {
        TvDeleteChannel(channel, { confirmDelete = false; scope.launch { onDelete() } }) { confirmDelete = false }
    } else if (confirmDelete && onDelete != null) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete “${channel.title}”?") },
            confirmButton = {
                androidx.compose.material3.TextButton(onClick = {
                    confirmDelete = false
                    scope.launch { onDelete() }
                }) { Text("Delete") }
            },
            dismissButton = {
                androidx.compose.material3.TextButton(onClick = { confirmDelete = false }) { Text("Cancel") }
            },
        )
    }
    // Claimed by the airing block below, so the guide — not the header's "+"
    // button and not the nav rail — owns focus when Channels opens.
    val nowFocus = remember { FocusRequester() }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = guideInset(), vertical = 2.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        // Rail: accent chip + name; long-press a user channel's rail to delete.
        // Tap is a no-op (no full-day schedule screen yet) — suppress the ripple
        // so a plain tap doesn't read as a broken button.
        val railInteraction = remember { MutableInteractionSource() }
        Column(
            Modifier.width(railW).height(if (isTv) 60.dp else 64.dp)
                .then(if (onDelete != null) {
                    Modifier.combinedClickable(
                        interactionSource = railInteraction,
                        indication = null,
                        onClick = {},
                        // Asks first, as a playlist and a clip do: one long
                        // press deleted the channel on every synced device.
                        onLongClick = { confirmDelete = true },
                    )
                } else Modifier),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Box(
                Modifier.size(26.dp).clip(RoundedCornerShape(6.dp)).background(accent),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    channelIcon(channel.id), contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(17.dp),
                )
            }
            Text(
                channel.title,
                style = MaterialTheme.typography.labelSmall,
                fontSize = if (isTv) TvType.Meta else androidx.compose.ui.unit.TextUnit.Unspecified,
                maxLines = 2,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (claimInitialFocus) ClaimInitialFocus(nowFocus, key = channel.id to claimKey)
        if (channel.slots.isEmpty()) {
            // Select asks whether to delete it: there is nothing to play.
            val shape = RoundedCornerShape(8.dp)
            Box(
                Modifier.weight(1f).height(if (isTv) 60.dp else 64.dp)
                    .then(
                        if (isTv) Modifier.tvFocusable(
                            onClick = { confirmDelete = true }, onLongClick = onMenu, shape = shape,
                            focusRequester = if (claimInitialFocus) nowFocus else null,
                            scaleWhenFocused = 1f, exitUpTo = exitUpTo, onFocused = { onFocused(null) }, focusTag = "empty:" + channel.title,
                        ) else Modifier.clickable { confirmDelete = true },
                    )
                    .clip(shape).background(BrandSurfaceHigh).padding(horizontal = 12.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Text("Nothing to play", color = MaterialTheme.colorScheme.onSurfaceVariant,
                     fontSize = if (isTv) TvType.Body else 14.sp)
            }
            return@Row
        }
        // Timeline strip: proportional blocks placed by minute offset.
        androidx.compose.ui.layout.Layout(
            content = {
                val visible = channel.slots.filter { it.endMs > startMs && it.startMs < endMs }
                // Initial-focus target for the guide — what a real EPG does:
                // focus what is ON NOW, unless it is nearly over, in which case
                // focus what is NEXT.
                //
                // Both halves were learned the hard way. "Always the airing
                // slot" put the ring on a 3-minute tail rendered ~24px wide — a
                // poor target. "The first slot that starts in view" then skipped
                // the airing programme entirely, because the window begins at
                // now, so the thing playing almost always started before it.
                val airingNow = visible.firstOrNull { it.contains(nowMs) }
                val focusSlot = airingNow?.takeIf { it.endMs - nowMs >= 5 * 60_000L }
                    ?: visible.firstOrNull { it.startMs >= nowMs }
                    ?: airingNow
                    ?: visible.firstOrNull()
                visible.forEach { slot ->
                    val airing = slot.contains(nowMs)
                    androidx.compose.foundation.layout.BoxWithConstraints(propagateMinConstraints = true) {
                    // A narrow block keeps its title to one line: wrapped, it
                    // broke into a letter a line. A sliver holds no word.
                    val roomForText = maxWidth >= (if (isTv) 64.dp else 44.dp)
                    val twoLines = maxWidth >= (if (isTv) 110.dp else 72.dp)
                    Column(
                        Modifier
                            .height(if (isTv) 60.dp else 64.dp)
                            // `clickable` alone gives NO D-pad focus, so on a TV
                            // the entire guide was unreachable by remote — every
                            // press fell through to the nav rail (a TV-DP
                            // failure; verified on the emulator). The EPG layout
                            // itself is already a ten-foot idiom, so TV needs
                            // focusability, not a rewrite.
                            .then(
                                if (isTv) {
                                    val takesClaim = claimInitialFocus && slot === focusSlot
                                    Modifier.tvFocusable(
                                        onClick = { scope.launch { onTune(slot) } },
                                        focusRequester = if (takesClaim) nowFocus else null,
                                        shape = RoundedCornerShape(8.dp),
                                        ringColor = Color.White,
                                        scaleWhenFocused = 1f,
                                        onFocused = { onFocused(slot) },
                                        exitUpTo = exitUpTo,
                                        focusTag = "program:" + slot.item.title.take(24),
                                        onLongClick = onMenu,
                                    )
                                } else {
                                    Modifier.clickable { scope.launch { onTune(slot) } }
                                },
                            )
                            // A block too narrow to show its title still SAYS it:
                            // TalkBack had 27 silent blocks in one guide (Pixel).
                            .then(
                                if (roomForText) Modifier
                                else Modifier.semantics {
                                    contentDescription = slot.item.title + ", " + timeLabel(slot.startMs, fmt)
                                },
                            )
                            // Painted INSIDE the focus layer, as on TvPosterTile:
                            // outside it the focused block's color sat inset
                            // under its ring.
                            .clip(RoundedCornerShape(8.dp))
                            .background(
                                if (airing) BrandSelected else BrandSurfaceHigh,
                            )
                            // The channel's color is a bar, never the fill.
                            .drawBehind {
                                if (airing) drawRect(accent, size = size.copy(width = (if (isTv) 4 else 3).dp.toPx()))
                            }
                            .padding(start = if (isTv) 12.dp else 8.dp, end = 4.dp, top = 5.dp, bottom = 5.dp),
                    ) {
                        if (roomForText) {
                        Text(
                            slot.item.title,
                            style = MaterialTheme.typography.labelMedium,
                            fontSize = if (isTv) TvType.Body else androidx.compose.ui.unit.TextUnit.Unspecified,
                            lineHeight = if (isTv) 20.sp else androidx.compose.ui.unit.TextUnit.Unspecified,
                            fontWeight = if (airing) FontWeight.Bold else FontWeight.SemiBold,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = if (twoLines) 2 else 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        // On a television the line over the ruler has the times.
                        if (!isTv && twoLines) {
                        Spacer(Modifier.weight(1f))
                        Text(
                            timeLabel(slot.startMs, fmt),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        }
                        }
                    }
                    }
                }
            },
            // The blocks' own height: two lines of the title on a
            // television, the title over its time on a phone.
            modifier = Modifier.weight(1f).height(if (isTv) 60.dp else 64.dp).clipToBounds(),
        ) { measurables, constraints ->
            val totalW = constraints.maxWidth
            val pxPerMin = totalW.toFloat() / windowMinutes
            val visible = channel.slots.filter { it.endMs > startMs && it.startMs < endMs }
            val placeables = measurables.mapIndexed { i, m ->
                val slot = visible[i]
                val visStart = maxOf(slot.startMs, startMs)
                val visEnd = minOf(slot.endMs, endMs)
                val w = (((visEnd - visStart) / 60_000f) * pxPerMin - 4)
                    .toInt().coerceAtLeast(24)
                m.measure(
                    constraints.copy(minWidth = w, maxWidth = w,
                                     minHeight = constraints.maxHeight,
                                     maxHeight = constraints.maxHeight),
                )
            }
            layout(totalW, constraints.maxHeight) {
                placeables.forEachIndexed { i, p ->
                    val slot = visible[i]
                    val visStart = maxOf(slot.startMs, startMs)
                    val x = (((visStart - startMs) / 60_000f) * pxPerMin).toInt()
                    p.placeRelative(x, 0)
                }
            }
        }
    }
}


/** Create a channel: genre / type / era filters (the Apple apps' form). */
@Composable
private fun CreateChannelDialog(container: AppContainer, onDone: (String?) -> Unit) {
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var name by remember { mutableStateOf("") }
    var facets by remember { mutableStateOf(CatalogFacets()) }
    val options by produceState(emptyMap<CatalogFacet, List<FacetOption>>(), facets) {
        value = channelOptions(container, facets)
    }
    var playlistID by remember { mutableStateOf<String?>(null) }
    val playlists by produceState(emptyList<app.archivewatch.android.data.UserPlaylist>()) {
        value = container.userState.playlists().sortedBy { it.name.lowercase() }
    }
    val autoName = channelName(facets, playlists.firstOrNull { it.id == playlistID }?.name)

    androidx.compose.material3.AlertDialog(
        onDismissRequest = { onDone(null) },
        title = { Text("Create a Channel") },
        confirmButton = {
            androidx.compose.material3.TextButton(
                onClick = {
                    scope.launch {
                        onDone(container.userState.createUserChannel(
                            name.trim().ifEmpty { autoName }, facets.genre, facets.contentType, facets.decade, playlistID))
                    }
                },
                enabled = playlistID != null || !facets.isEmpty,
            ) { Text("Create") }
        },
        dismissButton = {
            androidx.compose.material3.TextButton(onClick = { onDone(null) }) { Text("Cancel") }
        },
        text = {
            Column {
                if (playlists.isNotEmpty()) {
                    PlaysRow(playlists, playlistID) { playlistID = it }
                }
                if (playlistID == null) {
                    CHANNEL_FACETS.forEach { f ->
                        PickRow(f, options[f].orEmpty(), facets[f]) { facets = facets.with(f, it) }
                    }
                }
                androidx.compose.material3.OutlinedTextField(
                    value = name, onValueChange = { name = it },
                    label = { Text(autoName) }, singleLine = true,
                )
            }
        },
    )
}

/** What a new channel plays: titles that match the filters, or one of the
 *  viewer's playlists in its order. */
@Composable
private fun PlaysRow(playlists: List<app.archivewatch.android.data.UserPlaylist>, selected: String?,
                     onPick: (String?) -> Unit) {
    Column(Modifier.padding(vertical = 4.dp)) {
        Text("Plays", style = MaterialTheme.typography.labelMedium,
             color = MaterialTheme.colorScheme.onSurfaceVariant)
        androidx.compose.foundation.lazy.LazyRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            item(key = "match") {
                androidx.compose.material3.FilterChip(
                    selected = selected == null,
                    onClick = { onPick(null) },
                    label = { Text("Titles that match") },
                )
            }
            items(playlists.size, key = { "pl:" + playlists[it].id }) { i ->
                val p = playlists[i]
                androidx.compose.material3.FilterChip(
                    selected = selected == p.id,
                    onClick = { onPick(p.id) },
                    label = { Text(p.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                )
            }
        }
    }
}

/** Arrange channels (ANDROID-DESIGN §4.6e): every channel in the guide's
 *  order, moved a row at a time; a channel of your own can be deleted. The
 *  order is saved whole on Done. */
@Composable
private fun ArrangeChannelsDialog(channels: List<GuideChannel>,
                                  onDone: (List<String>?) -> Unit,
                                  onDelete: (GuideChannel) -> Unit) {
    var rows by remember { mutableStateOf(channels) }
    var confirm by remember { mutableStateOf<GuideChannel?>(null) }
    confirm?.let { ch ->
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text("Delete “${ch.title}”?") },
            confirmButton = {
                androidx.compose.material3.TextButton(onClick = {
                    confirm = null
                    rows = rows.filter { it.id != ch.id }
                    onDelete(ch)
                }) { Text("Delete") }
            },
            dismissButton = {
                androidx.compose.material3.TextButton(onClick = { confirm = null }) { Text("Cancel") }
            },
        )
    }
    androidx.compose.material3.AlertDialog(
        onDismissRequest = { onDone(null) },
        title = { Text("Arrange Channels") },
        confirmButton = {
            androidx.compose.material3.TextButton(onClick = { onDone(rows.map { it.id }) }) { Text("Done") }
        },
        dismissButton = {
            androidx.compose.material3.TextButton(onClick = { onDone(null) }) { Text("Cancel") }
        },
        text = {
            LazyColumn(Modifier.heightIn(max = 440.dp)) {
                items(rows.size, key = { rows[it].id }) { i ->
                    val ch = rows[i]
                    Row(
                        Modifier.fillMaxWidth().animateItem(),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            Modifier.size(26.dp).clip(RoundedCornerShape(6.dp))
                                .background(colorFromHex(ch.accentHex) ?: MaterialTheme.colorScheme.primary),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(channelIcon(ch.id), contentDescription = null, tint = Color.White,
                                 modifier = Modifier.size(17.dp))
                        }
                        Text(ch.title, modifier = Modifier.weight(1f).padding(horizontal = 10.dp),
                             maxLines = 1, overflow = TextOverflow.Ellipsis)
                        IconButton(onClick = {
                            rows = rows.toMutableList().apply { add(i - 1, removeAt(i)) }
                        }, enabled = i > 0) {
                            Icon(Icons.Default.ArrowUpward, contentDescription = "Move ${ch.title} up")
                        }
                        IconButton(onClick = {
                            rows = rows.toMutableList().apply { add(i + 1, removeAt(i)) }
                        }, enabled = i < rows.size - 1) {
                            Icon(Icons.Default.ArrowDownward, contentDescription = "Move ${ch.title} down")
                        }
                        if (ch.id.startsWith("user-")) {
                            IconButton(onClick = { confirm = ch }) {
                                Icon(Icons.Default.Delete, contentDescription = "Delete ${ch.title}")
                            }
                        } else if (rows.any { it.id.startsWith("user-") }) {
                            Spacer(Modifier.width(48.dp))
                        }
                    }
                }
            }
        },
    )
}

/** A held Select on a guide row (television): the remote has no drag, so a
 *  channel moves to the top, up or down from here, as on tvOS. */
@Composable
private fun ChannelMenuDialog(channel: GuideChannel, index: Int, count: Int,
                              onMove: (Int) -> Unit, onDelete: (() -> Unit)?,
                              onDismiss: () -> Unit) {
    var confirming by remember { mutableStateOf(false) }
    if (confirming && onDelete != null) {
        TvDeleteChannel(channel, onDelete, onDismiss)
        return
    }
    val first = remember { FocusRequester() }
    val options = buildList<Pair<String, () -> Unit>> {
        if (index > 0) {
            add("Move to top" to { onMove(ChannelArrangement.TO_TOP) })
            add("Move up" to { onMove(-1) })
        }
        if (index in 0 until count - 1) add("Move down" to { onMove(1) })
        if (onDelete != null) add("Delete channel" to { confirming = true })
        add("Cancel" to onDismiss)
    }
    androidx.compose.ui.window.Dialog(onDismissRequest = onDismiss) {
        Column(
            Modifier.width(300.dp).clip(RoundedCornerShape(16.dp)).background(BrandSurfaceHigh).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(channel.title, fontSize = TvType.Heading, fontWeight = FontWeight.Bold, color = Color.White,
                 maxLines = 1, overflow = TextOverflow.Ellipsis)
            options.forEachIndexed { i, (label, action) ->
                TvActionPill(label = label, onClick = action, focusRequester = if (i == 0) first else null)
            }
            ClaimInitialFocus(first)
        }
    }
}

@Composable
private fun TvDeleteChannel(channel: GuideChannel, onConfirm: () -> Unit, onCancel: () -> Unit) =
    androidx.compose.ui.window.Dialog(
        onDismissRequest = onCancel,
        properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false),
    ) {
        TvConfirm("Delete “${channel.title}”?", null, "Delete", onConfirm, onCancel)
    }

/** Create a channel with a remote (TV-DESIGN §4.6d): chosen from lists and named
 *  from the choices. A name box opened its keyboard over the form. */
@Composable
private fun TvCreateChannel(container: AppContainer, onDone: (String?) -> Unit) {
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val first = remember { FocusRequester() }
    val create = remember { FocusRequester() }
    val rail = app.archivewatch.android.ui.tv.LocalTvRailFocus.current
    var facets by remember { mutableStateOf(CatalogFacets()) }
    var playlistID by remember { mutableStateOf<String?>(null) }
    val options by produceState(emptyMap<CatalogFacet, List<FacetOption>>(), facets) {
        value = channelOptions(container, facets)
    }
    val playlists by produceState(emptyList<app.archivewatch.android.data.UserPlaylist>()) {
        value = container.userState.playlists().sortedBy { it.name.lowercase() }
    }
    val ready = playlistID != null || !facets.isEmpty
    val name = channelName(facets, playlists.firstOrNull { it.id == playlistID }?.name)
    androidx.activity.compose.BackHandler { onDone(null) }

    Column(Modifier.fillMaxSize().verticalScroll(androidx.compose.foundation.rememberScrollState())) {
        TvPageHeader(eyebrow = "CHANNELS", title = "Create a Channel", meta = null, compact = true)
        if (playlists.isNotEmpty()) {
            TvChipRow("Playlist", playlists.map { it.id to it.name }, playlistID, rail) { playlistID = it }
        }
        if (playlistID == null) {
            CHANNEL_FACETS.forEachIndexed { i, f ->
                TvChipRow(f.label, options[f].orEmpty().map { it.value to "${f.title(it.value)}  ${"%,d".format(it.count)}" },
                          facets[f], rail, if (i == 0) first else null) { facets = facets.with(f, it) }
            }
        }
        Row(
            // Down from any chip reaches Create, never Cancel by being nearer.
            Modifier.padding(start = TvDims.OverscanH, top = 12.dp, bottom = TvDims.OverscanV)
                .focusProperties { onEnter = { create.requestFocus() } }.focusGroup(),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TvActionPill(
                label = if (ready) "Create “$name”" else "Create", primary = true, enabled = ready, exitLeftTo = rail,
                focusRequester = create,
                onClick = {
                    scope.launch {
                        onDone(container.userState.createUserChannel(
                            name, facets.genre, facets.contentType, facets.decade, playlistID))
                    }
                },
            )
            TvActionPill(label = "Cancel", onClick = { onDone(null) })
            if (!ready) Text("Choose at least one filter.", fontSize = TvType.Label, color = Color(0xFFB9B9B9))
        }
    }
    ClaimInitialFocus(first, key = options.isNotEmpty())
}

/** One row of choices; selecting the chosen one again clears it. */
@Composable
private fun TvChipRow(title: String, options: List<Pair<String, String>>, selected: String?,
                      rail: FocusRequester?, first: FocusRequester? = null, onPick: (String?) -> Unit) {
    Text(title, fontSize = TvType.Label, color = Color(0xFFB9B9B9),
         modifier = Modifier.padding(start = TvDims.OverscanH, top = 6.dp, bottom = 6.dp))
    // Another row's choice recounts and reorders this one; the chosen chip had
    // ended up off the left edge.
    val state = androidx.compose.foundation.lazy.rememberLazyListState()
    var focusedHere by remember { mutableStateOf(false) }
    androidx.compose.runtime.LaunchedEffect(options) {
        if (!focusedHere) state.scrollToItem(options.indexOfFirst { it.first == selected }.coerceAtLeast(0))
    }
    androidx.compose.foundation.lazy.LazyRow(
        state = state,
        modifier = Modifier.onFocusChanged { focusedHere = it.hasFocus },
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = TvDims.OverscanH, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        items(options.size, key = { options[it].first }) { i ->
            val (value, label) = options[i]
            TvRefineChip(label, value == selected, focusRequester = if (i == 0) first else null,
                         exitLeftTo = if (i == 0) rail else null) { onPick(if (value == selected) null else value) }
        }
    }
}

/** Browse's lists, each narrowed by the others, so a channel that matches
 *  nothing cannot be made: it was saved and then never appeared. */
private suspend fun channelOptions(container: AppContainer, facets: CatalogFacets): Map<CatalogFacet, List<FacetOption>> {
    val db = container.catalog.awaitDb()
    return CHANNEL_FACETS.associateWith { f -> db.facetOptions(f, facets).filter { it.value != "tv-series" } }
}

private fun channelName(facets: CatalogFacets, playlist: String?): String =
    playlist ?: listOf(CatalogFacet.DECADE, CatalogFacet.GENRE, CatalogFacet.TYPE)
        .mapNotNull { f -> facets[f]?.let(f::title) }.joinToString(" ").ifEmpty { "My Channel" }

/** One-line horizontal chip picker (tap again to clear). */
private val CHANNEL_FACETS = listOf(CatalogFacet.GENRE, CatalogFacet.TYPE, CatalogFacet.DECADE)

@Composable
private fun PickRow(facet: CatalogFacet, options: List<FacetOption>, selected: String?, onPick: (String?) -> Unit) {
    Column(Modifier.padding(vertical = 4.dp)) {
        Text(facet.label, style = MaterialTheme.typography.labelMedium,
             color = MaterialTheme.colorScheme.onSurfaceVariant)
        androidx.compose.foundation.lazy.LazyRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            items(options.size, key = { options[it].value }) { i ->
                val o = options[i]
                androidx.compose.material3.FilterChip(
                    selected = selected == o.value,
                    onClick = { onPick(if (selected == o.value) null else o.value) },
                    label = { Text("${facet.title(o.value)} (${"%,d".format(o.count)})") },
                )
            }
        }
    }
}

/** Per-channel rail glyph — the Material twin of the iOS preset SF Symbols
    (Models/Channels.swift); user-created channels get a star. */
private fun channelIcon(id: String): androidx.compose.ui.graphics.vector.ImageVector = when {
    id.startsWith("user-") -> Icons.Default.Star
    id == "drama" -> Icons.Default.TheaterComedy
    id == "comedy" -> Icons.Default.Mood
    id == "noir" -> Icons.Default.Search
    id == "thrill" -> Icons.Default.Bolt
    id == "horror" -> Icons.Default.Nightlight
    id == "western" -> Icons.Default.Landscape
    id == "scifi" -> Icons.Default.Science
    id == "silent" -> Icons.Default.Movie
    id == "cartoon" -> Icons.Default.Brush
    id == "news" -> Icons.Default.Newspaper
    id == "docs" -> Icons.Default.Public
    else -> Icons.Default.Tv   // tv / tv-comedy / tv-drama / tv-western
}
