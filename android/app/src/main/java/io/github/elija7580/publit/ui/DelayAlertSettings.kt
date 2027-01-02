// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.DelayWatch
import io.github.elija7580.publit.notify.DelayAlerts
import io.github.elija7580.publit.notify.TripNotifications

/**
 * Settings → Notifications: from how many minutes late a ride of a saved or started trip is told (#509, iOS
 * `DelayAlertSettingsSection`). Shows "Off" while notifications are not allowed; choosing a value then asks for them.
 */
@Composable
internal fun DelayAlertSettings() {
    val context = LocalContext.current
    val ink = LocalInk.current
    var minutes by remember { mutableIntStateOf(DelayAlerts.threshold(context)) }
    var allowed by remember { mutableStateOf(DelayAlerts.allowed(context)) }
    /** Chosen, but Android does not allow notifications for Publit. */
    var denied by remember { mutableStateOf(false) }
    fun update() {
        allowed = DelayAlerts.allowed(context)
        if (allowed) denied = false
        DelayAlerts.schedule(context)
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { update() }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { update(); denied = !allowed }
    OptionGroup(L10n.t("Delays on your trips"), L10n.t("One notification per ride of a saved or started trip that runs at least this late, from live times only. While Publit is closed, the system decides how often it may check, so it can come late.")) {
        DelayWatch.CHOICES.forEach { n ->
            Row(Modifier.fillMaxWidth().selectable(selected = n == (if (allowed) minutes else 0), role = Role.RadioButton) {
                minutes = n; denied = false
                DelayAlerts.setThreshold(context, n)
                if (n > 0 && !allowed) {
                    if (Build.VERSION.SDK_INT >= 33 && !TripNotifications.allowed(context)) ask.launch(Manifest.permission.POST_NOTIFICATIONS) else denied = true
                }
            }.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                RadioButton(selected = n == (if (allowed) minutes else 0), onClick = null,
                    colors = RadioButtonDefaults.colors(selectedColor = ink.ink), modifier = Modifier.padding(8.dp))
                Text(if (n == 0) L10n.t("Off") else L10n.f("%lld min", n))
            }
        }
        if (denied) Text(L10n.t("Allow notifications for Publit in Settings."), fontSize = 13.sp, color = ink.muted, modifier = Modifier.padding(16.dp))
    }
}
