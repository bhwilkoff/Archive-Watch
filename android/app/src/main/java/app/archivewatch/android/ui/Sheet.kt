package app.archivewatch.android.ui

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import app.archivewatch.android.ui.tv.LocalIsTelevision

/**
 * The app's bottom sheet. Its own `surface` is the sheet's: a Material ListItem fills
 * itself with `surface`, which is the page's near-black here, and the rows of Choose
 * Version and Player Options stood in a black box on the gray sheet.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AppSheet(
    onDismissRequest: () -> Unit,
    // Back closes it: with a half-way stop, Back shrank the sheet instead.
    sheetState: SheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = MaterialTheme.colorScheme
    MaterialTheme(colorScheme = c.copy(surface = c.surfaceContainerLow)) {
        ModalBottomSheet(
            onDismissRequest = onDismissRequest,
            sheetState = sheetState,
            // A remote cannot drag, and on a TV the handle took focus as an empty gray box.
            dragHandle = if (LocalIsTelevision.current) null else { { BottomSheetDefaults.DragHandle() } },
            content = content,
        )
    }
}
