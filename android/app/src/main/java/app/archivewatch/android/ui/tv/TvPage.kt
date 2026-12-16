package app.archivewatch.android.ui.tv

import app.archivewatch.android.ui.uniqueBy
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.ui.theme.BrandSecondary
import app.archivewatch.android.ui.theme.BrandSelected
import app.archivewatch.android.ui.theme.BrandSurfaceHigh

/** The brand orange, used for a page's eyebrow and its primary action. */
val TvAccent = Color(0xFFFF5C35)

/** Six across at 1920 is what TvDims.PosterWidth and the overscan inset allow. */
const val TV_PAGE_COLUMNS = 6

/**
 * The page shape every full-screen TV surface shares.
 *
 * It exists because of a measured defect, not a tidiness urge. Eight routes in
 * TvAppRoot still render the PHONE screen, four of them nav-rail destinations,
 * and a uiautomator dump of Surprise on a Google TV put film captions at x=32
 * and out to x=1888 against an overscan-safe band of 96..1824 — both edge
 * columns inside the 5% a television cuts — under a Material3 TopAppBar whose
 * back arrow sat at roughly (20, 30), outside the band on both axes.
 *
 * Three of those four are the same shape (a titled page over a grid), so they
 * get one scaffold rather than three near-copies. What it guarantees:
 *
 *  - the overscan inset, on every edge, once
 *  - a title at TV size with an eyebrow above it, because a viewer arriving
 *    from the rail needs to know what surface they are on from the sofa
 *  - actions as REAL focusable pills, never unlabelled icon buttons: a remote
 *    lands on a whole element and cannot aim at part of one
 *  - a fixed six-column grid, so tiles are TvDims.PosterWidth rather than
 *    whatever GridCells.Adaptive(110.dp) produces at TV width
 */
/**
 * @param compact for a SHELF page. A grid page can afford a tall header
 *   because its grid starts below the fold anyway; a shelf page cannot — the
 *   full-height header pushed Cartoons' first shelf down far enough that its
 *   captions landed at y=1008..1080, below the 1026 safe bottom, and only ONE
 *   shelf was on screen. Compact puts the title, meta and actions on one line.
 */
@Composable
fun TvPageHeader(
    eyebrow: String,
    title: String,
    meta: String?,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    actions: @Composable RowScope.() -> Unit = {},
) {
    if (compact) {
        Row(
            modifier.padding(
                start = TvDims.OverscanH,
                end = TvDims.OverscanH,
                top = TvDims.OverscanV,
                bottom = 16.dp,
            ),
            horizontalArrangement = Arrangement.spacedBy(20.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text(
                    eyebrow,
                    fontSize = TvType.Label,
                    fontWeight = FontWeight.Bold,
                    color = TvAccent,
                )
                Text(
                    title,
                    fontSize = TvType.Title,
                    fontWeight = FontWeight.Bold,
                    color = Color.White,
                )
                if (meta != null) {
                    Text(meta, fontSize = TvType.Label, color = Color(0xFFB9B9B9))
                }
            }
            actions()
        }
        return
    }
    Column(modifier) {
        Text(
            eyebrow,
            fontSize = TvType.Label,
            fontWeight = FontWeight.Bold,
            color = TvAccent,
            modifier = Modifier.padding(start = TvDims.OverscanH, top = TvDims.OverscanV),
        )
        Text(
            title,
            fontSize = TvType.Title,
            fontWeight = FontWeight.Bold,
            color = Color.White,
            modifier = Modifier.padding(start = TvDims.OverscanH, top = 4.dp),
        )
        if (meta != null) {
            Text(
                meta,
                fontSize = TvType.Label,
                color = Color(0xFFB9B9B9),
                modifier = Modifier.padding(start = TvDims.OverscanH, top = 4.dp),
            )
        }
        Row(
            Modifier.padding(start = TvDims.OverscanH, top = 16.dp, bottom = 22.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            content = actions,
        )
    }
}

/**
 * The television button (TV-DESIGN §4.5a). `primary` is the page's one orange
 * button; every other is the neutral fill. One size, one type size, with or
 * without an icon: a second copy of this once drew its secondary buttons with
 * no fill at all, and Detail filled Play with the film's category color.
 */
@Composable
fun TvActionPill(
    label: String,
    onClick: () -> Unit,
    focusRequester: FocusRequester? = null,
    primary: Boolean = false,
    exitLeftTo: FocusRequester? = null,
    enabled: Boolean = true,
    icon: (@Composable () -> Unit)? = null,
) {
    val shape = RoundedCornerShape(28.dp)
    Row(
        Modifier
            .tvFocusable(
                onClick = { if (enabled) onClick() },
                focusRequester = focusRequester,
                shape = shape,
                scaleWhenFocused = 1.05f,
                exitLeftTo = exitLeftTo,
            )
            .background(if (primary && enabled) TvAccent else BrandSecondary, shape)
            .padding(horizontal = 20.dp, vertical = 11.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        icon?.invoke()
        Text(
            label,
            fontSize = TvType.Body,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            color = if (!enabled) Color(0xFF888888) else if (primary) Color.Black else Color.White,
        )
    }
}

/** The same button with its icon, for a row of actions. */
@Composable
fun TvActionPill(
    label: String,
    icon: @Composable () -> Unit,
    focusRequester: FocusRequester? = null,
    primary: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit,
) = TvActionPill(label, onClick, focusRequester, primary, null, enabled, icon)

/** The grid every TV page uses: fixed columns, overscan-inset, rail-aware. */
@Composable
fun TvPosterGrid(
    rows: List<CatalogItem>,
    onClick: (CatalogItem) -> Unit,
    modifier: Modifier = Modifier,
    railFocus: FocusRequester? = null,
    /** Called as the last rows compose, for a grid that pages. */
    onNearEnd: (() -> Unit)? = null,
) {
    LazyVerticalGrid(
        columns = GridCells.Fixed(TV_PAGE_COLUMNS),
        contentPadding = PaddingValues(
            start = TvDims.OverscanH,
            end = TvDims.OverscanH,
            bottom = TvDims.OverscanV,
        ),
        horizontalArrangement = Arrangement.spacedBy(20.dp),
        verticalArrangement = Arrangement.spacedBy(26.dp),
        modifier = modifier.fillMaxSize(),
    ) {
        itemsIndexed(rows.uniqueBy { it.archiveID }, key = { _, it -> it.archiveID }) { index, item ->
            if (onNearEnd != null && index >= rows.size - 12) {
                androidx.compose.runtime.LaunchedEffect(rows.size) { onNearEnd() }
            }
            TvPosterTile(
                item = item,
                onClick = { onClick(item) },
                exitLeftTo = if (index % TV_PAGE_COLUMNS == 0) railFocus else null,
            )
        }
    }
}

/**
 * A refine chip — the TV answer to a dropdown.
 *
 * TvBrowseScreen has carried a private twin of this since it was built; this
 * is the shared one, so a second screen needing the same control does not get
 * a Material DropdownMenu instead. A menu on a television is the wrong shape
 * twice: it is a phone-sized target, and it opens a nested focus context a
 * remote has to escape. A row of chips is already the thing the viewer wants —
 * every option visible, one press each.
 */
@Composable
fun TvRefineChip(
    label: String, selected: Boolean,
    focusRequester: FocusRequester? = null,
    exitLeftTo: FocusRequester? = null,
    onFocused: () -> Unit = {},
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(24.dp)
    Row(
        Modifier
            .tvFocusable(
                onClick = onClick, focusRequester = focusRequester, shape = shape,
                scaleWhenFocused = 1.04f, onFocused = onFocused, exitLeftTo = exitLeftTo,
            )
            .background(if (selected) BrandSelected else BrandSurfaceHigh, shape)
            .padding(horizontal = 18.dp, vertical = 9.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (selected) Icon(Icons.Filled.Check, null, Modifier.size(16.dp), tint = Color.White)
        Text(
            label,
            fontSize = TvType.Body,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
            color = Color.White,
        )
    }
}

/**
 * An irreversible act asks first, on a television.
 *
 * The web TV layer grew this for the same reason (tvConfirm in tv.js): a
 * playlist delete there was a browser `confirm()`, and here it was an
 * UNLABELLED 24dp trash icon in a TopAppBar that destroyed the playlist on a
 * single press, with no question and no undo. A remote is easy to fumble and a
 * phone's "tap precisely on the small red thing" is not a safeguard at ten
 * feet.
 *
 * CANCEL TAKES FOCUS, never the destructive choice — the default answer to
 * "are you sure" must be no. And the destructive pill does NOT wear the brand
 * orange: that colour means "the thing you probably want" everywhere else in
 * this app, and a delete is never that. Plain at rest, red only when focused.
 */
@Composable
fun TvConfirm(
    question: String,
    detail: String?,
    confirmLabel: String,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
) {
    val cancel = remember { FocusRequester() }
    ClaimInitialFocus(cancel)
    var destructiveFocused by remember { mutableStateOf(false) }

    Box(
        Modifier
            .fillMaxSize()
            .background(Color(0xE6000000)),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier
                .widthIn(max = 520.dp)
                .background(Color(0xFF161616), RoundedCornerShape(20.dp))
                .padding(40.dp),
        ) {
            Text(question, fontSize = TvType.Title, fontWeight = FontWeight.Bold, color = Color.White)
            if (detail != null) {
                Text(
                    detail,
                    fontSize = TvType.Heading,
                    color = Color(0xFFB9B9B9),
                    modifier = Modifier.padding(top = 10.dp),
                )
            }
            Row(
                Modifier.padding(top = 28.dp),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                TvActionPill(label = "Cancel", onClick = onCancel, focusRequester = cancel)
                Box(
                    Modifier
                        .onFocusChanged { destructiveFocused = it.isFocused }
                        .tvFocusable(
                            onClick = onConfirm,
                            shape = RoundedCornerShape(28.dp),
                            ringColor = Color(0xFFFF6B6B),
                        )
                        .background(
                            if (destructiveFocused) Color(0xFFB3261E) else Color(0xFF1C1C1C),
                            RoundedCornerShape(28.dp),
                        ),
                ) {
                    Text(
                        confirmLabel,
                        fontSize = TvType.Heading,
                        fontWeight = FontWeight.Medium,
                        color = Color.White,
                        modifier = Modifier.padding(horizontal = 28.dp, vertical = 14.dp),
                    )
                }
            }
        }
    }
}
