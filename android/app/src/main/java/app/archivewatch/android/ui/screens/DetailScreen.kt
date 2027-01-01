package app.archivewatch.android.ui.screens

import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.foundation.layout.BoxWithConstraints
import app.archivewatch.android.data.ArchiveVersions
import androidx.core.net.toUri
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Podcasts
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.LocalContentColor
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import androidx.compose.material3.AlertDialog
import app.archivewatch.android.studio.StudioController
import app.archivewatch.android.studio.StudioRights
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.TextButton
import app.archivewatch.android.data.UserPlaylist
import androidx.compose.material.icons.filled.ContentCut
import androidx.compose.material.icons.filled.ClosedCaption
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Public
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.synopsisProvenance
import app.archivewatch.android.data.Review
import app.archivewatch.android.data.PlaySpec
import app.archivewatch.android.ui.AvatarImage
import app.archivewatch.android.ui.uniqueBy
import app.archivewatch.android.ui.BackdropImage
import app.archivewatch.android.ui.EmptyState
import app.archivewatch.android.ui.LoadingBox
import app.archivewatch.android.ui.Nav
import app.archivewatch.android.ui.Tab
import app.archivewatch.android.ui.PosterImage
import app.archivewatch.android.ui.Route
import app.archivewatch.android.ui.SectionHeader
import app.archivewatch.android.ui.ShelfRow
import app.archivewatch.android.ui.accentColor
import app.archivewatch.android.ui.theme.BrandSurface
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.fillMaxHeight
import coil3.compose.AsyncImage
import app.archivewatch.android.studio.canHostWatchTogether
import app.archivewatch.android.ui.StudioGoLiveDialog

@Composable
fun DetailScreen(container: AppContainer, nav: Nav, archiveID: String) {
    val dbVersion by container.catalog.dbVersion.collectAsState()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    val item by produceState<CatalogItem?>(null, archiveID, dbVersion) {
        value = container.catalog.db?.item(archiveID)
    }
    val related by produceState<List<CatalogItem>>(emptyList(), item) {
        value = item?.let { container.catalog.db?.related(it) } ?: emptyList()
    }
    var favorite by remember { mutableStateOf(false) }
    var watched by remember { mutableStateOf(false) }
    var showVersions by remember { mutableStateOf(false) }
    var showOverflow by remember { mutableStateOf(false) }
    var showGetSubs by remember { mutableStateOf(false) }
    var showPlaylists by remember { mutableStateOf(false) }
    var showGoLive by remember { mutableStateOf(false) }
    var aliases by remember(archiveID) { mutableStateOf(setOf(archiveID)) }
    LaunchedEffect(archiveID, dbVersion) {
        aliases = app.archivewatch.android.ui.storedAliases(container, archiveID)
        favorite = app.archivewatch.android.ui.isFavoriteStored(container, aliases)
        watched = container.userState.isWatched(archiveID)
    }

    val current = item
    if (current == null) {
        // db.item() returns null both while the DB is opening AND for an id
        // that isn't in the catalog (e.g. a stale share link to an archive
        // copy the IMDb dedup dropped) — without a timeout that second case
        // spins forever. Same pattern as SeriesDetailScreen.
        val failed by produceState(false, archiveID, dbVersion) {
            kotlinx.coroutines.delay(8_000)
            value = true
        }
        if (failed) {
            // Asking again cannot bring back a title the catalog does not hold.
            EmptyState(
                "This title isn't in the catalog anymore. It may have moved.",
                actionLabel = "Search",
                onRetry = { nav.stack.clear(); nav.tab = Tab.Search },
            )
        } else LoadingBox()
        return
    }

    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState()),
    ) {
        // Backdrop header with back button. At most 55% of the window's height,
        // and 40% of a short one: 16:9 of a sideways phone's width is taller
        // than the phone, and the title and Play were below the fold
        // (ANDROID-DESIGN §4.4).
        val window = LocalWindowInfo.current.containerSize
        val tallest = with(LocalDensity.current) {
            (window.height * if (window.height.toDp() < 480.dp) 0.4f else 0.55f).toDp()
        }
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            Box(Modifier.fillMaxWidth().height(minOf(maxWidth * 9f / 16f, tallest))) {
                // 85.7% of the catalog has no landscape backdrop, and cropping a 2:3
                // poster into this 16:9 box cuts most of it away. The wash below is
                // texture; the poster itself is shown whole on top of it.
                val heroBackdrop = current.backdropURL
                val heroPoster = current.posterURL
                BackdropImage(
                    url = heroBackdrop ?: heroPoster,
                    contentDescription = null,
                    accent = current.accentColor,
                    modifier = Modifier.fillMaxSize(),
                )
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(
                            // A top scrim too: the status bar and the back arrow
                            // are white, and on a bright backdrop (The General)
                            // they were not readable.
                            Brush.verticalGradient(
                                0f to Color.Black.copy(alpha = 0.55f),
                                0.25f to Color.Transparent,
                                0.4f to Color.Transparent,
                                1f to MaterialTheme.colorScheme.background,
                            ),
                        ),
                )
                // Above the scrim on purpose: the scrim ends fully opaque, so a
                // poster drawn under it would lose its bottom third.
                if (heroBackdrop == null && heroPoster != null) {
                    AsyncImage(
                        model = heroPoster,
                        contentDescription = current.title,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier
                            .align(Alignment.Center)
                            .padding(vertical = 10.dp)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(8.dp)),
                    )
                }
                IconButton(
                    onClick = { nav.pop() },
                    modifier = Modifier.statusBarsPadding().padding(start = 4.dp),
                ) {
                    Icon(
                        Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "Back",
                        tint = Color.White,
                    )
                }
            }
        }

        Column(Modifier.padding(horizontal = 16.dp)) {
            Text(
                current.title,
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.Bold,
            )
            // "Also known as" (Decision 100). One film often reached the
            // Archive under several release titles; the uploader's is what we
            // show, so a correct match could read as a mismatched description.
            current.alsoKnownAs?.let { aka ->
                Text(
                    "Also known as $aka",
                    style = MaterialTheme.typography.bodyMedium,
                    fontStyle = FontStyle.Italic,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            val meta = listOfNotNull(
                current.year?.toString(),
                current.director,
                current.runtimeSeconds?.let { "${it / 60} min" },
                current.genres.firstOrNull(),
                current.imdbRating?.takeIf { it > 0 }?.let { "★ " + it },
            ).joinToString(" · ")
            if (meta.isNotEmpty()) {
                Text(
                    meta,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }
            // Tagline (Decision 046) — flavor line under the meta, italic.
            current.tagline?.takeIf { it.isNotBlank() }?.let {
                Text(
                    "“$it”",
                    style = MaterialTheme.typography.bodyMedium,
                    fontStyle = androidx.compose.ui.text.font.FontStyle.Italic,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 6.dp),
                )
            }

            // The rights refusal. NOT a disabled menu item: a host who
            // cannot broadcast this film is told which rule stopped them and
            // what the rule is (WATCH-TOGETHER §5) — the same wording every
            // platform uses, guarded by tools/test_studio_rights_parity.py.
            StudioController.refusal?.let { why ->
                AlertDialog(
                    onDismissRequest = { StudioController.refusal = null },
                    title = { Text("This film cannot be streamed") },
                    text = { Text(why + "\n\n" + StudioRights.policy) },
                    confirmButton = {
                        TextButton(onClick = { StudioController.refusal = null }) { Text("OK") }
                    },
                )
            }

            if (showGoLive) {
                StudioGoLiveDialog(
                    filmTitle = current.title,
                    onDismiss = { showGoLive = false },
                    onGoLive = {
                        showGoLive = false
                        if (StudioController.arm(current)) {
                            nav.push(
                                Route.Player(
                                    PlaySpec(
                                        id = current.archiveID,
                                        title = current.title,
                                        description = current.synopsis,
                                        url = current.downloadURL!!,
                                        captions = current.captions ?: emptyList(),
                                        runtimeSeconds = current.runtimeSeconds,
                                    ),
                                ),
                            )
                        }
                        // A refusal set by `arm` is drawn by the dialog above;
                        // deliberately no fallback to ordinary playback — a
                        // host who asked to broadcast has not asked to watch
                        // alone.
                    },
                )
            }

            if (showPlaylists) {
                AddToPlaylistDialog(container, current.archiveID) { showPlaylists = false }
            }
            if (showVersions) {
                VersionSheet(current.archiveID, current.downloadURL) { showVersions = false }
            }
            if (showGetSubs) {
                GetSubtitlesSheet(container, current) { showGetSubs = false }
            }
            // Decision 134 on a phone: the actions that fit the width stay as
            // icons, in priority order, and the rest move to the top of More
            // with their words. The row used to SCROLL, which left Share and
            // More off the screen behind a half-drawn icon (Pixel 8a).
            val actions = buildList {
                add(DetailAction(
                    "Favorite",
                    if (favorite) Icons.Default.Favorite else Icons.Default.FavoriteBorder,
                    if (favorite) MaterialTheme.colorScheme.primary else null,
                ) { scope.launch { favorite = app.archivewatch.android.ui.toggleFavoriteStored(container, current.archiveID, aliases) } })
                add(DetailAction("Add to playlist", Icons.AutoMirrored.Filled.PlaylistAdd) { showPlaylists = true })
                // Create (Clip Studio) — rights-gated (CREATE-STUDIO-PLAN §2).
                // Hidden, not disabled, when the item isn't clippable.
                if (current.isClippable) {
                    add(DetailAction("Create a clip", Icons.Default.ContentCut) {
                        nav.push(Route.ClipStudio(current.archiveID))
                    })
                }
                add(DetailAction("Share", Icons.Default.Share) {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT,
                            "${current.title} — https://archivewatch.org/item/${current.archiveID}")
                    }
                    context.startActivity(Intent.createChooser(send, null))
                })
                // tvOS Detail parity: mark watched without playing.
                add(DetailAction(
                    if (watched) "Mark as Not Watched" else "Mark as Watched",
                    Icons.Default.Visibility,
                    if (watched) MaterialTheme.colorScheme.primary else null,
                ) {
                    scope.launch {
                        container.userState.setWatched(current.archiveID, !watched)
                        watched = !watched
                    }
                })
                // tvOS Detail parity: every playable copy, viewer-choosable.
                add(DetailAction("Choose Version", Icons.Default.Tune) { showVersions = true })
                // iOS parity: per-film OpenSubtitles search (BYO account) for
                // films that ship no subtitle track. IMDb-id matched, never
                // title (Decision 026's failure class).
                if (current.captions.isNullOrEmpty() && current.imdbID != null &&
                    current.downloadURL != null &&
                    app.archivewatch.android.data.OpenSubtitlesClient.isAvailable
                ) {
                    add(DetailAction("Subtitles", Icons.Default.ClosedCaption) { showGetSubs = true })
                }
            }
            androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
                // Play's width is its words; each icon is 48 dp and a 4 dp gap.
                val changed by container.userState.changes.collectAsState()
                val started by produceState<app.archivewatch.android.data.WatchProgress?>(
                    null, current.archiveID, changed) { value = container.userState.progressFor(current.archiveID) }
                val playWidth = if (current.downloadURL == null) 174.dp else if (started?.resumeLabel != null) 196.dp else 120.dp
                val room = ((maxWidth - playWidth - 52.dp) / 52.dp).toInt().coerceAtLeast(0)
                val inRow = actions.take(room)
                val inMenu = actions.drop(room)
            Row(
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Button(
                    onClick = {
                        current.downloadURL?.let { url ->
                            scope.launch {
                                // Episode binge queue (same seam as the TV
                                // Detail; see EditorialRepository).
                                val binge = if (current.isEpisode && current.seriesID != null) {
                                    container.editorial.episodeBingeQueue(current.seriesID, current.archiveID)
                                } else null
                                nav.push(
                                    Route.Player(
                                        PlaySpec(
                                            id = current.archiveID,
                                            title = current.title,
                                            description = current.synopsis,
                                            url = url,
                                            captions = current.captions ?: emptyList(),
                                            runtimeSeconds = current.runtimeSeconds,
                                            queue = binge?.first ?: emptyList(),
                                            queueIndex = binge?.second ?: 0,
                                        ),
                                    ),
                                )
                            }
                        }
                    },
                    enabled = current.downloadURL != null,
                ) {
                    app.archivewatch.android.ui.IconLabel(Icons.Default.PlayArrow,
                        if (current.downloadURL != null) started?.resumeLabel ?: "Play" else "Not playable")
                }
                inRow.forEach { a ->
                    IconButton(onClick = a.onClick) {
                        Icon(a.icon, contentDescription = a.label, tint = a.tint ?: LocalContentColor.current)
                    }
                }
                // iOS parity: the More menu's "View on archive.org" — the
                // provenance door (every film links back to its source item).
                Box {
                    IconButton(onClick = { showOverflow = true }) {
                        Icon(Icons.Default.MoreVert, contentDescription = "More")
                    }
                    DropdownMenu(expanded = showOverflow, onDismissRequest = { showOverflow = false }) {
                        inMenu.forEach { a ->
                            DropdownMenuItem(
                                text = { Text(a.label) },
                                leadingIcon = { Icon(a.icon, contentDescription = null) },
                                onClick = { showOverflow = false; a.onClick() },
                            )
                        }
                        // ONE item, not Apple's submenu (ANDROID-DESIGN §9.2):
                        // there is no GroupActivities equivalent here, so
                        // "Watch Together" means the WORLD half only, and half
                        // a verb is not a verb.
                        // The same predicate as the television surface, and
                        // the reason the two now differ: a phone HAS a camera
                        // and a microphone, so it keeps the entry while a box
                        // loses it (owner 2026-09-20).
                        if (current.downloadURL != null && context.canHostWatchTogether()) {
                            DropdownMenuItem(
                                text = { Text("Watch Together…") },
                                leadingIcon = {
                                    Icon(Icons.Default.Podcasts, contentDescription = null)
                                },
                                onClick = {
                                    showOverflow = false
                                    // §9.11: the CONFIRMATION comes first. This
                                    // used to arm and push straight to the
                                    // player, so a host reached a production
                                    // mode having seen no sign-in, no
                                    // destination and no §3.4a warning — the
                                    // shape tvOS carried before Rule 8.8a.
                                    showGoLive = true
                                },
                            )
                        }
                        DropdownMenuItem(
                            text = { Text("View on archive.org") },
                            leadingIcon = { Icon(Icons.Default.Public, contentDescription = null) },
                            onClick = {
                                showOverflow = false
                                context.startActivity(
                                    Intent(
                                        Intent.ACTION_VIEW,
                                        current.sourceDetailsURL.toUri(),
                                    ),
                                )
                            },
                        )
                        if (current.contentType != "tv-series") {
                            DropdownMenuItem(
                                text = { Text("Something Wrong with This Film?") },
                                leadingIcon = { Icon(Icons.Default.Feedback, contentDescription = null) },
                                onClick = {
                                    showOverflow = false
                                    context.startActivity(
                                        Intent(
                                            Intent.ACTION_VIEW,
                                            app.archivewatch.android.data.FilmProblem.url(current.archiveID, television = false).toUri(),
                                        ),
                                    )
                                },
                            )
                        }
                    }
                }
            }
            }

            current.synopsis?.takeIf { it.isNotBlank() }?.let {
                Text(
                    it,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.9f),
                )
                current.synopsisProvenance?.let { prov ->
                    Text(
                        prov,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }

            // Rich metadata (Decision 046) — each row shown only when present.
            MetaDetailRows(current)

            // Episode item (Decision 045): jump to the full series.
            if (current.isEpisode && current.seriesID != null) {
                TextButton(onClick = { nav.push(Route.Series(current.seriesID)) }) {
                    Icon(Icons.Default.Tv, contentDescription = null)
                    Spacer(Modifier.width(8.dp))
                    Text("Part of ${current.seriesTitle ?: "the series"}")
                }
            }
        }

        // Cast row (TMDb w185 profile URLs per contract §7)
        if (current.cast.isNotEmpty()) {
            SectionHeader("Cast")
            LazyRow(
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                items(current.cast.sortedBy { it.order }.uniqueBy { it.name }.take(15), key = { it.name }) { member ->
                    // Tap → person filmography (parity with the apps' PersonChip).
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier.width(72.dp)
                            .clickable {
                                nav.push(Route.Person(member.name, member.tmdbPersonID))
                            },
                    ) {
                        AvatarImage(
                            url = member.profileURL,
                            name = member.name,
                            modifier = Modifier.size(64.dp).clip(CircleShape),
                        )
                        Text(
                            member.name,
                            style = MaterialTheme.typography.labelSmall,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.padding(top = 4.dp),
                        )
                    }
                }
            }
        }

        CommunityDetailSection(current)

        // Scenes (§4.2b): a frame plays the film from its second.
        val context = androidx.compose.ui.platform.LocalContext.current
        val scenes by produceState(emptyList<ArchiveVersions.Scene>(), current.archiveID, current.downloadURL) {
            value = current.downloadURL?.let { ArchiveVersions.scenes(context, current.archiveID, it) } ?: emptyList()
        }
        if (scenes.isNotEmpty()) {
            Spacer(Modifier.height(8.dp))
            Text("Scenes", style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
            LazyRow(
                contentPadding = PaddingValues(horizontal = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                items(scenes.uniqueBy { it.seconds }, key = { it.seconds }) { scene ->
                    Column(
                        Modifier
                            .width(160.dp)
                            .clickable {
                                nav.push(Route.Player(PlaySpec(
                                    id = current.archiveID, title = current.title,
                                    description = current.synopsis, url = current.downloadURL ?: "",
                                    captions = current.captions ?: emptyList(),
                                    runtimeSeconds = current.runtimeSeconds,
                                    startPositionMs = scene.seconds * 1000L,
                                )))
                            }
                            .semantics { contentDescription = "Play from ${clock(scene.seconds)}" },
                    ) {
                        AsyncImage(
                            model = scene.imageURL, contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxWidth().aspectRatio(4f / 3f)
                                .clip(RoundedCornerShape(10.dp)),
                        )
                        Text(clock(scene.seconds), style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(top = 4.dp))
                    }
                }
            }
        }

        if (related.isNotEmpty()) {
            Spacer(Modifier.height(8.dp))
            ShelfRow("More Like This", related, onItem = {
                nav.openItem(it.archiveID, it.seriesID, it.contentType)
            })
        }
        Spacer(Modifier.height(32.dp))
    }
}

// Rich metadata surfaces (Decision 046 / docs/METADATA-EXPANSION.md): writer,
// composer, cinematographer, studios, franchise, awards — each rendered as a
// "Label  value" row only when the field is present. Detail-only blob fields, so
// they cost nothing on browse/sort. Renders nothing when none are present.
@Composable
private fun MetaDetailRows(item: CatalogItem) {
    val studios = item.studios.takeIf { it.isNotEmpty() }?.joinToString(", ")
    val rows = listOfNotNull(
        item.writer?.takeIf { it.isNotBlank() }?.let { "Writer" to it },
        item.composer?.takeIf { it.isNotBlank() }?.let { "Music" to it },
        item.cinematographer?.takeIf { it.isNotBlank() }?.let { "Cinematography" to it },
        studios?.let { "Studio" to it },
        item.franchise?.takeIf { it.isNotBlank() }?.let { "Series" to it },
        item.awards?.takeIf { it.isNotBlank() }?.let { "Awards" to it },
    )
    if (rows.isEmpty()) return
    Column(
        modifier = Modifier.padding(top = 12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        rows.forEach { (label, value) ->
            Row {
                Text(
                    label,
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.width(112.dp),
                )
                Text(
                    value,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

// archive.org community stats + genuine reviews (pre-filtered in the pipeline,
// comment_fit.py). Parity with the Apple CommunityDetailSection. Renders nothing
// when there's no data.
@Composable
private fun CommunityDetailSection(item: CatalogItem) {
    val reviews = item.displayReviews
    val hasStats = item.avgRatingDisplay != null || item.viewsDisplay != null || item.favoritesDisplay != null
    if (!hasStats && reviews.isEmpty()) return

    if (hasStats) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(24.dp),
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
        ) {
            item.avgRatingDisplay?.let { CommunityStat(Icons.Default.Star, it, "rating") }
            item.viewsDisplay?.let { CommunityStat(Icons.Default.PlayArrow, it, "views") }
            item.favoritesDisplay?.let { CommunityStat(Icons.Default.Favorite, it, "favorites") }
        }
    }
    if (reviews.isNotEmpty()) {
        SectionHeader("From archive.org viewers")
        Column(
            modifier = Modifier.padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            reviews.take(6).forEach { ReviewCard(it) }
        }
    }
}

@Composable
private fun CommunityStat(icon: androidx.compose.ui.graphics.vector.ImageVector, value: String, caption: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        // Drawn, not typed: "♥" comes out as a red emoji.
        Icon(icon, contentDescription = null, tint = Color.Gray, modifier = Modifier.padding(end = 8.dp).size(18.dp))
        Column {
            Text(value, style = MaterialTheme.typography.titleSmall)
            Text(caption, style = MaterialTheme.typography.labelSmall, color = Color.Gray)
        }
    }
}

@Composable
private fun ReviewCard(review: Review) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(BrandSurface)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        val header = buildString {
            review.stars?.takeIf { it > 0 }?.let { append("★".repeat(it)).append("  ") }
            review.title?.takeIf { it.isNotBlank() }?.let { append(it) }
        }.trim()
        if (header.isNotEmpty()) {
            Text(header, style = MaterialTheme.typography.titleSmall, maxLines = 1,
                overflow = TextOverflow.Ellipsis)
        }
        review.body?.takeIf { it.isNotBlank() }?.let {
            Text(it, style = MaterialTheme.typography.bodySmall, color = Color.LightGray,
                maxLines = 6, overflow = TextOverflow.Ellipsis)
        }
        Text(review.displayName + (review.date?.let { " · $it" } ?: ""),
            style = MaterialTheme.typography.labelSmall, color = Color.Gray)
    }
}


/** Add-to-playlist: toggle membership per playlist, create inline. */
@Composable
private fun AddToPlaylistDialog(
    container: AppContainer,
    archiveID: String,
    onDone: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val userChanges by container.userState.changes.collectAsState()
    val playlists by produceState<List<UserPlaylist>>(emptyList(), userChanges) {
        value = container.userState.playlists()
    }
    val aliases by produceState(setOf(archiveID), archiveID) {
        value = app.archivewatch.android.ui.storedAliases(container, archiveID)
    }
    var newName by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDone,
        confirmButton = { TextButton(onClick = onDone) { Text("Done") } },
        title = { Text("Add to playlist") },
        text = {
            Column {
                playlists.forEach { pl ->
                    val inList = app.archivewatch.android.ui.storedInPlaylist(pl, aliases).isNotEmpty()
                    TextButton(onClick = {
                        scope.launch { app.archivewatch.android.ui.togglePlaylistStored(container, pl, archiveID, aliases) }
                    }) {
                        Text("${if (inList) "✓ " else ""}${pl.name} (${pl.archiveIDs.size})")
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = newName,
                        onValueChange = { newName = it },
                        label = { Text("New playlist") },
                        modifier = Modifier.weight(1f),
                        singleLine = true,
                    )
                    TextButton(
                        onClick = {
                            val name = newName.trim()
                            if (name.isNotEmpty()) {
                                scope.launch {
                                    container.userState.createPlaylist(name, archiveID)
                                    newName = ""
                                }
                            }
                        },
                    ) { Text("Add") }
                }
            }
        },
    )
}

/**
 * Every playable copy of the film on its archive.org item (the tvOS
 * VersionPicker; ArchiveVersions is the shared engine). A Material bottom
 * sheet — the phone idiom for a single choice among peers.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun VersionSheet(archiveID: String, ownURL: String?, onDone: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var versions by remember {
        mutableStateOf<List<app.archivewatch.android.data.ArchiveVersions.Version>?>(null)
    }
    var chosen by remember {
        mutableStateOf(app.archivewatch.android.data.ArchiveVersions.chosenName(context, archiveID))
    }
    // In a Watch Together room the HOST chooses the copy.
    val inRoom = app.archivewatch.android.studio.StudioRoomCopy.isActive(archiveID)
    LaunchedEffect(archiveID) {
        versions = if (inRoom) emptyList() else app.archivewatch.android.data.ArchiveVersions.list(archiveID, ownURL)
    }
    app.archivewatch.android.ui.AppSheet(onDismissRequest = onDone) {
        Column(Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) {
            Text("Choose Version", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(bottom = 8.dp))
            if (inRoom) Text(
                "In a Watch Together room, the host chooses the version.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 2.dp, bottom = 8.dp),
            )
            when (val v = versions) {
                null -> Text(
                    "Loading versions…",
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.padding(vertical = 16.dp),
                )
                else -> {
                    androidx.compose.material3.ListItem(
                        headlineContent = { Text("Default version") },
                        trailingContent = {
                            if (chosen == null) Icon(Icons.Default.Check, null)
                        },
                        modifier = Modifier.clickable {
                            app.archivewatch.android.data.ArchiveVersions.choose(context, archiveID, null)
                            chosen = null
                        },
                    )
                    v.forEach { ver ->
                        androidx.compose.material3.ListItem(
                            headlineContent = { Text(ver.label, style = MaterialTheme.typography.bodyMedium) },
                            trailingContent = {
                                if (chosen == ver.choiceKey) Icon(Icons.Default.Check, null)
                            },
                            modifier = Modifier.clickable {
                                app.archivewatch.android.data.ArchiveVersions.choose(context, archiveID, ver)
                                chosen = ver.choiceKey
                            },
                        )
                    }
                    if (v.isEmpty()) {
                        Text(
                            "Couldn't load this item's file list.",
                            style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.padding(vertical = 16.dp),
                        )
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

/**
 * Per-film OpenSubtitles search (the iOS GetSubtitlesView, phone-native).
 * One tap: search by IMDb id, download the crowd's best English track, and
 * it rides the next playback as a normal subtitle option.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun GetSubtitlesSheet(
    container: AppContainer,
    item: CatalogItem,
    onDone: () -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var working by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }
    var have by remember {
        mutableStateOf(app.archivewatch.android.data.OpenSubtitlesClient.cachedVTT(context, item.archiveID) != null)
    }
    app.archivewatch.android.ui.AppSheet(onDismissRequest = onDone) {
        Column(Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) {
            Text("Subtitles", style = MaterialTheme.typography.titleMedium)
            Text(
                "This film has none. The best English match on OpenSubtitles downloads to this device.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
            )
            when {
                have -> {
                    Text("Subtitles are ready — they'll appear when you play.",
                        style = MaterialTheme.typography.bodyMedium)
                    TextButton(onClick = {
                        app.archivewatch.android.data.OpenSubtitlesClient
                            .cachedVTT(context, item.archiveID)?.delete()
                        have = false
                    }) { Text("Remove downloaded subtitles") }
                }
                !container.subtitleAccount.isConnected -> {
                    Text(
                        "Connect your free OpenSubtitles account in Settings first. " +
                            "The download allowance is your own, not shared.",
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
                else -> {
                    androidx.compose.material3.Button(
                        enabled = !working,
                        onClick = {
                            working = true; status = null
                            scope.launch {
                                try {
                                    val token = container.subtitleAccount.token()
                                    app.archivewatch.android.data.OpenSubtitlesClient.fetchVTT(
                                        context, item.imdbID!!, token, item.archiveID)
                                    have = true
                                } catch (e: Exception) {
                                    status = e.message
                                }
                                working = false
                            }
                        },
                    ) { Text(if (working) "Searching…" else "Search") }
                    status?.let {
                        Text(it, style = MaterialTheme.typography.bodySmall,
                             color = MaterialTheme.colorScheme.error,
                             modifier = Modifier.padding(top = 8.dp))
                    }
                }
            }
            Spacer(Modifier.height(28.dp))
        }
    }
}

private fun clock(t: Int): String =
    if (t >= 3600) "%d:%02d:%02d".format(t / 3600, t / 60 % 60, t % 60) else "%d:%02d".format(t / 60, t % 60)

/** One Detail action, drawn as an icon in the row or as a More menu item. */
private data class DetailAction(
    val label: String,
    val icon: androidx.compose.ui.graphics.vector.ImageVector,
    val tint: androidx.compose.ui.graphics.Color? = null,
    val onClick: () -> Unit,
)
