package app.archivewatch.android.ui

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.archivewatch.android.data.PublicDomainReminders
import app.archivewatch.android.ui.theme.BrandSurfaceHigh

/** The next class and the button, on the Public Domain Day page until January 1. */
@Composable
fun PublicDomainReminderCard(modifier: Modifier = Modifier) {
    if (!PublicDomainReminders.isOffered()) return
    val context = LocalContext.current
    var on by remember { mutableStateOf(PublicDomainReminders.isOn(context)) }
    var refused by remember { mutableStateOf(false) }
    // Back from Settings: read the grant again.
    LifecycleResumeEffect(Unit) {
        on = PublicDomainReminders.isOn(context)
        val allowed = PublicDomainReminders.areAllowed(context)
        if (allowed) refused = false else if (on) refused = true
        onPauseOrDispose { }
    }
    val turnOn = {
        if (PublicDomainReminders.areAllowed(context)) {
            PublicDomainReminders.turnOn(context)
            on = true
        } else refused = true
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { turnOn() }
    val dim = MaterialTheme.colorScheme.onSurfaceVariant

    Column(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(BrandSurfaceHigh).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column {
            Text("January 1, 2027", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text("Films from 1931", style = MaterialTheme.typography.bodyMedium, color = dim)
        }
        when {
            refused -> {
                Text("Notifications are off for Archive Watch.", style = MaterialTheme.typography.bodyMedium)
                FilledTonalButton(onClick = {
                    context.startActivity(
                        if (Build.VERSION.SDK_INT >= 26) Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                        else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            android.net.Uri.fromParts("package", context.packageName, null)))
                }) { Text("Open Settings") }
            }
            on -> {
                Text("You're all set. See you on January 1st!", style = MaterialTheme.typography.bodyMedium)
                FilledTonalButton(onClick = { PublicDomainReminders.turnOff(context); on = false }) { Text("Turn Off") }
            }
            else -> {
                Button(onClick = {
                    if (Build.VERSION.SDK_INT >= 33 && !PublicDomainReminders.areAllowed(context))
                        ask.launch(Manifest.permission.POST_NOTIFICATIONS)
                    else turnOn()
                }) { Text("Remind Me") }
                Text(PublicDomainReminders.promise(), style = MaterialTheme.typography.bodySmall, color = dim)
            }
        }
    }
}
