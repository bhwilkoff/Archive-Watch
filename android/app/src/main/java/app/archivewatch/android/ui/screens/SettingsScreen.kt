package app.archivewatch.android.ui.screens

import android.content.Intent
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.selection.toggleable
import androidx.core.net.toUri
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.TextButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import android.net.Uri
import app.archivewatch.android.BuildConfig
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.ui.tv.tvReadable
import app.archivewatch.android.ui.tv.tvTextFieldEscape
import app.archivewatch.android.ui.Nav
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import app.archivewatch.android.ui.tv.tvFocusable
import app.archivewatch.android.ui.tv.LocalIsTelevision
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

private const val DONATE_URL = "https://archive.org/donate"

private const val TMDB_NOTICE =
    "This product uses the TMDB API but is not endorsed or certified by TMDB."

private const val SOURCES =
    "Films and video stream directly from the Internet Archive (archive.org). " +
        "Posters, cast, and synopses are enriched from The Movie Database (TMDb), " +
        "TheTVDB, TVmaze, Wikidata, Wikimedia Commons, and the Library of Congress."

/** Settings — mature filter (Decision 012), attribution (007), donate (010). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(container: AppContainer, nav: Nav) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val hideAdult by container.settings.hideAdultContent.collectAsState(initial = true)
    val hiddenCategories by container.settings.hiddenCategories.collectAsState(initial = emptySet())
    val autoplay by container.settings.autoplayNext.collectAsState(initial = false)
    val hideWatched by container.settings.hideWatchedOnHome.collectAsState(initial = false)
    val commercialBreaks by container.settings.channelCommercialBreaks.collectAsState(initial = true)
    val isTv = LocalIsTelevision.current

    // WHY THIS SCREEN IS NOT A SEPARATE TvSettingsScreen, when Surprise,
    // Collections and Cartoons all are: there, the phone PAGE was wrong. Here
    // the content and its TV-specific ORDER are already right — the account
    // form is deliberately withheld on TV because a Compose TextField opens
    // the on-screen keyboard and swallows the d-pad (see below), and that
    // reasoning would have to be duplicated and kept in step. Settings churn,
    // so a second copy is a second place to miss the next one. What was wrong
    // was purely LAYOUT, and layout is what this branch fixes.
    //
    // Measured on a Google TV before: 10 of 10 text nodes outside the
    // overscan-safe band — every label at x=32, the title at y=36, and the
    // FOCUSED switch itself at x=1784..1888, past the 1824 edge. Worse than
    // the cut: a full-bleed row puts a label at one end of 1920 and its toggle
    // at the other, ~1300px apart, which cannot be read as a pair at ten feet.
    Scaffold(
        topBar = {
            if (!isTv) {
                TopAppBar(
                    title = { Text("Settings", fontWeight = androidx.compose.ui.text.font.FontWeight.Bold) },
                    navigationIcon = {
                        IconButton(onClick = { nav.pop() }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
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
        Column(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(
                    start = if (isTv) 48.dp else 16.dp,
                    end = if (isTv) 48.dp else 16.dp,
                    top = if (isTv) 27.dp else 0.dp,
                    bottom = if (isTv) 27.dp else 0.dp,
                ),
        ) {
            if (isTv) {
                // Not TvPageHeader: its eyebrow repeated the title
                // ("SETTINGS" / "Settings") and its own overscan inset doubled
                // this column's, setting the title 48 dp in from its sections.
                Text(
                    "Settings",
                    fontSize = 32.sp,
                    fontWeight = FontWeight.Bold,
                    color = Color.White,
                    modifier = Modifier.padding(bottom = 16.dp),
                )
            }
            SectionLabel("Content")
            ToggleRow(
                title = "Show mature collections",
                subtitle = null,
                checked = !hideAdult,
                onCheckedChange = { show ->
                    scope.launch {
                        container.settings.setHideAdultContent(!show)
                        container.catalog.applyFilters(
                            !show,
                            container.settings.hiddenCategories.first(),
                        )
                    }
                },
            )
            // tvOS parity: per-category visibility. Hiding a category removes
            // it from every surface (the filter is applied at the DB layer).
            SectionLabel("Show categories")
            // The category tiles' own names and order (featured.json), as on Apple.
            listOf(
                "Feature Films" to "feature-film",
                "Classic TV" to "tv-series",
                "Silent Era" to "silent-film",
                "Animation" to "animation",
                "Newsreels & Footage" to "newsreel",
                "Documentary" to "documentary",
                "Ephemeral & Educational" to "ephemeral",
                "Short Films" to "short-film",
                "Vintage Commercials" to "commercial",
            ).forEach { (label, type) ->
                ToggleRow(
                    title = label,
                    subtitle = null,
                    checked = type !in hiddenCategories,
                    onCheckedChange = { show ->
                        scope.launch {
                            container.settings.setCategoryHidden(type, !show)
                            container.catalog.applyFilters(
                                container.settings.hideAdultContent.first(),
                                container.settings.hiddenCategories.first(),
                            )
                        }
                    },
                )
            }

            SectionLabel("Watching")
            ToggleRow(
                title = "Hide watched on Home",
                subtitle = null,
                checked = hideWatched,
                onCheckedChange = { scope.launch { container.settings.setHideWatchedOnHome(it) } },
            )
            ToggleRow(
                title = "Autoplay next",
                subtitle = null,
                checked = autoplay,
                onCheckedChange = { value ->
                    scope.launch { container.settings.setAutoplayNext(value) }
                },
            )
            ToggleRow(
                title = "Commercial breaks",
                subtitle = null,
                checked = commercialBreaks,
                onCheckedChange = { value ->
                    scope.launch { container.settings.setChannelCommercialBreaks(value) }
                },
            )

            HorizontalDivider(Modifier.padding(vertical = 16.dp))

            SectionLabel("Subtitles")
            // A Compose TextField opens the on-screen keyboard as soon as it
            // takes focus on a TV, and the keyboard then swallows the d-pad —
            // so an inline account form does not merely trap focus, it hides
            // everything BELOW it. On the Google TV that meant the whole Sync
            // section, the TMDb attribution notice, the donate address and the
            // version were unreachable, and Decision 007 makes that notice a
            // compliance surface. On TV the account form is rendered LAST, and
            // only after the copy that has to be reachable.
            if (!isTv) OpenSubtitlesSection(container)

            // Android's prong is discoverability, not engineering. There is no
            // public API to transcribe a FILE — createOnDeviceSpeechRecognizer
            // is a microphone pipeline — but the system's Live Caption already
            // captions whatever this app plays, on-device, with Google's model,
            // for any film we have no subtitle track for. Most people have never
            // been told it exists, so the app says so and opens the settings
            // page. ACTION_CAPTIONING_SETTINGS is the public, stable entry
            // point; Live Caption itself has no documented deep link, and it is
            // toggled from the volume rocker, so that is spelled out.
            // Not on a television: its remote has no volume rocker to press.
            if (!isTv) {
                Text(
                    "Android's Live Caption captions any film, offline: press a volume key " +
                        "while a film plays and tap the Live Caption button.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.height(8.dp))
            }
            Text(
                "Open caption settings",
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable {
                        // Fall back to Accessibility if a device (or a TV build)
                        // ships no captioning activity — an unresolved intent
                        // would otherwise crash rather than degrade.
                        runCatching {
                            context.startActivity(
                                Intent(android.provider.Settings.ACTION_CAPTIONING_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                        }.onFailure {
                            runCatching {
                                context.startActivity(
                                    Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                                )
                            }
                        }
                    }
                    .padding(vertical = 12.dp),
            )

            HorizontalDivider(Modifier.padding(vertical = 16.dp))

            // Cross-device sync (Decision 028): user's own Google Drive
            // appDataFolder, sharing awsync.json with the web viewer. HIDDEN
            // until the OAuth client is configured (BuildConfig field —
            // docs/google-oauth-setup.md); absent entirely on the amazon
            // flavor (DriveSync twin, same pattern as CastSupport).
            if (app.archivewatch.android.sync.DriveSync.IS_SUPPORTED &&
                app.archivewatch.android.sync.DriveSync.isConfigured
            ) {
                SyncSection()
                HorizontalDivider(Modifier.padding(vertical = 16.dp))
            }

            SectionLabel("About")
            Text(
                TMDB_NOTICE,
                modifier = Modifier.tvReadable(),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(12.dp))
            Text(
                SOURCES,
                modifier = Modifier.tvReadable(),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            HorizontalDivider(Modifier.padding(vertical = 16.dp))

            // Donate (Decision 010). The link is REACHABLE on TV — verified on
            // the emulator that D-pad focus lands on it, since Modifier
            // .clickable carries focusability. The problem is what happens
            // next: Android TV ships no browser, so ACTION_VIEW resolves to
            // `frameworkpackagestubs.Stubs$BrowserStub` (verified with
            // `pm resolve-activity`) — a stub whose whole job is to tell the
            // user nothing can open this. And card details cannot be typed with
            // a remote regardless.
            //
            // So TV shows the address to read and type on a phone, matching the
            // tvOS app; only touch devices get a live link.
            if (isTv) {
                Text(
                    "Support the Internet Archive",
                    style = MaterialTheme.typography.bodyLarge,
                    modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
                )
                Text(
                    DONATE_URL,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 12.dp)
                        .tvReadable(),
                )
            } else {
                Text(
                    "Donate to the Internet Archive",
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            // Most phones resolve this fine, but a device with
                            // no handler at all throws ActivityNotFound — a
                            // donate link must never take the app down.
                            runCatching {
                                context.startActivity(
                                    Intent(Intent.ACTION_VIEW, DONATE_URL.toUri()),
                                )
                            }
                        }
                        .padding(vertical = 12.dp),
                )
            }

            HorizontalDivider(Modifier.padding(vertical = 16.dp))

            Row(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
                Text("Version", style = MaterialTheme.typography.bodyMedium)
                Spacer(Modifier.weight(1f))
                Text(
                    BuildConfig.VERSION_NAME,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            // LAST on a TV, deliberately. A Compose TextField opens the
            // on-screen keyboard the moment it takes focus, and the keyboard
            // then swallows the d-pad — so this form does not merely trap
            // focus, it hides everything BELOW it. Placed at the end, the
            // things that must be reachable (the Sync section, the TMDb notice
            // Decision 007 makes a compliance surface, the donate address and
            // the version) all come first, and the trap costs the viewer only
            // a Back press.
            if (isTv) {
                HorizontalDivider(Modifier.padding(vertical = 16.dp))
                SectionLabel("Subtitle account")
                OpenSubtitlesSection(container)
            }
            Spacer(Modifier.height(32.dp))
        }
    }
}

@Composable
private fun SectionLabel(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.labelLarge,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(vertical = 8.dp),
    )
}

@Composable
private fun ToggleRow(
    title: String,
    subtitle: String?,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    val isTv = LocalIsTelevision.current
    if (isTv) {
        // THE WHOLE ROW is the control on a television. Before this, the only
        // focusable thing was the bare Material3 Switch, whose focus
        // indication is a ripple — invisible across a room, so a viewer could
        // not tell which row they were on. A remote lands on a whole element
        // and cannot aim at part of one.
        //
        // Bounded rather than fillMaxWidth: a full-bleed row puts a label at
        // one end of the screen and its toggle at the other, and the eye has
        // to cross the whole panel to pair them. The focus ring already binds
        // them — it outlines the ROW — so this is tightening, not the fix.
        //
        // 620dp, and the number matters: this television reports density 2, so
        // 1920x1080 PX is 960x540 DP. A first attempt capped at 1100dp, which
        // is wider than the entire screen and therefore constrained nothing —
        // it looked like tvFocusable was forcing full width and it was not.
        // Every dp in this file is half a pixel here; TvDims.OverscanH = 48.dp
        // is the 96px overscan edge for the same reason.
        Box(
            Modifier
                .widthIn(max = 620.dp)
                .padding(vertical = 6.dp)
                // Spoken as one switch with its title and state, as on the phone.
                .semantics(mergeDescendants = true) {
                    role = Role.Switch
                    toggleableState = androidx.compose.ui.state.ToggleableState(checked)
                }
                .tvFocusable(
                    onClick = { onCheckedChange(!checked) },
                    shape = RoundedCornerShape(12.dp),
                    // NO SCALE. tvFocusable grows a focused element about its
                    // CENTRE, which is right for a poster in the middle of a
                    // grid and wrong for a wide row anchored at the overscan
                    // edge: measured, focusing this row moved its label from
                    // x=96 to x=78, i.e. the act of focusing it pushed it into
                    // the 5% a panel cuts. A row does not need to grow — the
                    // ring already says where focus is.
                    scaleWhenFocused = 1f,
                ),
        ) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(title, fontSize = 24.sp, color = Color.White)
                    subtitle?.let {
                        Text(it, fontSize = 18.sp, color = Color(0xFFB9B9B9))
                    }
                }
                // Not focusable itself — the ROW owns the press, or the d-pad
                // would have two stops for one setting.
                Switch(checked = checked, onCheckedChange = null, enabled = true)
            }
        }
        return
    }
    // The whole row is ONE switch, named by its title: a bare Switch beside
    // separate text was read by TalkBack as "Switch, off" with no name (found
    // by dumping the Pixel's accessibility tree, 2026-09-29).
    Row(
        Modifier
            .fillMaxWidth()
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange)
            .padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            subtitle?.let {
                Text(
                    it,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Switch(checked = checked, onCheckedChange = null)
    }
}

/**
 * The viewer's OpenSubtitles account (iOS SubtitleAccountSection parity).
 * Username + password only — the API key ships in the build, and the
 * download allowance follows THEIR account, so the number shown is the
 * API's own answer, never our guess.
 */
@Composable
private fun OpenSubtitlesSection(container: AppContainer) {
    val scope = rememberCoroutineScope()
    var connected by remember { mutableStateOf(container.subtitleAccount.isConnected) }
    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var working by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    if (!app.archivewatch.android.data.OpenSubtitlesClient.isAvailable) return

    if (connected) {
        Text(
            "OpenSubtitles: " + (container.subtitleAccount.username ?: ""),
            style = MaterialTheme.typography.bodyLarge,
        )
        val allowed = container.subtitleAccount.quotaAllowed
        if (allowed > 0) {
            Text(
                "Downloads today: " +
                    (allowed - container.subtitleAccount.quotaRemaining) + " of " + allowed + " used",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        TextButton(onClick = {
            container.subtitleAccount.disconnect(); connected = false
        }) { Text("Disconnect OpenSubtitles") }
    } else {
        Text(
            "Connect a free OpenSubtitles account to find subtitles for films " +
                "that don't have them. Your daily allowance is your own.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        OutlinedTextField(
            value = username, onValueChange = { username = it },
            label = { Text("OpenSubtitles username (not your email)") },
            singleLine = true,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 8.dp)
                .tvTextFieldEscape(),
        )
        OutlinedTextField(
            value = password, onValueChange = { password = it },
            label = { Text("Password") },
            singleLine = true,
            visualTransformation = androidx.compose.ui.text.input.PasswordVisualTransformation(),
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 8.dp)
                .tvTextFieldEscape(),
        )
        Row(verticalAlignment = Alignment.CenterVertically) {
            TextButton(
                enabled = username.isNotBlank() && password.isNotBlank() && !working,
                onClick = {
                    working = true; error = null
                    scope.launch {
                        try {
                            container.subtitleAccount.connect(username, password)
                            connected = true; password = ""
                        } catch (e: Exception) {
                            error = e.message
                        }
                        working = false
                    }
                },
            ) { Text(if (working) "Connecting…" else "Connect") }
        }
        error?.let {
            Text(it, style = MaterialTheme.typography.bodySmall,
                 color = MaterialTheme.colorScheme.error)
        }
    }
    HorizontalDivider(Modifier.padding(vertical = 12.dp))
}
/**
 * Sign in with Google → Drive App Data sync (Decision 028; the
 * per-ecosystem-sync-islands rules: sign-in gates ONLY sync, and status is
 * never silent — account, last sync, last error and a Sync now button).
 * Shared by phone and TV: on Google TV the same Play-services consent UI
 * appears, TV-styled.
 */
@Composable
private fun SyncSection() {
    val sync = app.archivewatch.android.sync.DriveSync
    val status by sync.status.collectAsState()
    val activity = androidx.activity.compose.LocalActivity.current
    val consent = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.StartIntentSenderForResult(),
    ) { result ->
        activity?.let { sync.onConsentResult(it, result.data) }
    }

    SectionLabel("Sync")
    Text(
        if (status.signedIn)
            "Syncing through your Google Drive" + (status.account?.let { " · $it" } ?: "")
        else "Sign in with Google to sync your favorites, playlists, channels and watch history " +
            "across your Android devices and archivewatch.org. Nothing leaves your own Google Drive.",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    if (status.signedIn) {
        val stamp = status.lastSyncAt.takeIf { it > 0 }?.let {
            java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT)
                .format(java.util.Date(it))
        }
        Text(
            when {
                status.syncing -> "Syncing…"
                status.lastError != null -> "Last sync failed: " + status.lastError
                stamp != null -> "Last synced $stamp"
                else -> "Not synced yet"
            },
            style = MaterialTheme.typography.bodySmall,
            color = if (status.lastError != null) MaterialTheme.colorScheme.error
                else MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(top = 4.dp),
        )
    } else if (status.lastError != null) {
        Text(
            status.lastError!!,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
            modifier = Modifier.padding(top = 4.dp),
        )
    }
    androidx.compose.foundation.layout.Row {
        androidx.compose.material3.TextButton(onClick = {
            val act = activity ?: return@TextButton
            if (status.signedIn) sync.signOut()
            else sync.signIn(act) { sender ->
                consent.launch(androidx.activity.result.IntentSenderRequest.Builder(sender).build())
            }
        }) {
            Text(if (status.signedIn) "Sign out" else "Sign in with Google")
        }
        if (status.signedIn) {
            androidx.compose.material3.TextButton(
                onClick = { sync.syncNow() },
                enabled = !status.syncing,
            ) { Text("Sync now") }
        }
    }
}
