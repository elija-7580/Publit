// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.ExitToApp
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.NotificationsNone
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.CityPrefix
import io.github.elija7580.publit.data.ExitAdvice
import io.github.elija7580.publit.data.ExitAdviceCorrections
import io.github.elija7580.publit.data.GuideDetails
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.StationExits
import io.github.elija7580.publit.notify.GetOffAlerts
import io.github.elija7580.publit.notify.TripNotifications
import java.time.Instant

/** A correction here is shared with the itinerary, the map and the on-board hint. */
@Composable
internal fun WaitStageDetails(it: Itinerary, legIndex: Int, now: Instant) {
    val leg = it.legs[legIndex]
    BoardingHint(it.legs, legIndex)
    GuideDetails.exitWalk(it.legs, legIndex)?.let { walk -> StationExitRow(walk) }
    GuideAction(Icons.AutoMirrored.Filled.ArrowForward, GuideDetails.summary(leg, CityPrefix.common(it)))
    GuideGetOff(leg, now)
}

@Composable
internal fun RideStageDetails(it: Itinerary, legIndex: Int, now: Instant, onOpenTrip: (TripTarget) -> Unit) {
    val leg = it.legs[legIndex]
    val exits by StationExits.version.collectAsState()
    val corrections by ExitAdviceCorrections.version.collectAsState()
    val advice = remember(it.legs, legIndex, exits, corrections) { ExitAdvice.forRide(legIndex, it.legs) }
    advice?.short?.let { text ->
        Row(Modifier.semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val part = advice.part
            if (part != null) TrainPartGlyph(part) else Icon(Icons.Filled.ExitToApp, null)
            Text(text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
    GuideDetails.departure(leg)?.let { departure ->
        GuideAction(Icons.Filled.Map, L10n.f("Line %@: all stops and map", leg.lineName)) {
            onOpenTrip(TripTarget(departure, leg.from.name, leg.from.stationId, leg.from.coordinate, exit = leg.to))
        }
    }
    GuideGetOff(leg, now)
}

/** The same clock reminder is adjustable before and after boarding. */
@Composable
private fun GuideGetOff(leg: Leg, now: Instant) {
    val ctx = LocalContext.current
    val key = TripNotifications.getOffKey(leg)
    var scheduled by remember(key, now) { mutableStateOf(TripNotifications.isGetOffSet(ctx, leg)) }
    var note by remember(key) { mutableStateOf<String?>(null) }
    fun schedule() {
        if (!TripNotifications.allowed(ctx)) {
            note = L10n.t("Allow notifications for Publit in Settings.")
            return
        }
        val fire = GuideDetails.reminderTime(leg, Instant.now(), GetOffAlerts.wasDelivered(ctx, key))
            ?.let { TripNotifications.scheduleGetOff(ctx, leg) }
        scheduled = fire != null
        note = if (fire == null) L10n.t("This stop is less than two minutes away.")
            else L10n.f("We'll notify you at %@.", Fmt.time(fire, leg.to.tz))
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { schedule() }
    GuideAction(if (scheduled) Icons.Filled.Notifications else Icons.Filled.NotificationsNone,
        L10n.t(if (scheduled) "Reminder set" else "Remind me to get off")) {
        if (scheduled) {
            TripNotifications.cancelGetOff(ctx, leg)
            scheduled = false
            note = L10n.t("Reminder removed")
        } else if (Build.VERSION.SDK_INT >= 33 && !TripNotifications.allowed(ctx)) {
            permission.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else schedule()
    }
    note?.let { text ->
        Text(text, Modifier.padding(start = 44.dp).semantics { liveRegion = LiveRegionMode.Polite },
            fontSize = 13.sp, color = LocalInk.current.muted)
    }
}

@Composable
private fun GuideAction(icon: ImageVector, text: String, onClick: (() -> Unit)? = null) {
    val ink = LocalInk.current
    HorizontalDivider(Modifier.padding(start = 44.dp), color = ink.hairline)
    val action = if (onClick == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick).heightIn(min = 48.dp)
    Row(Modifier.fillMaxWidth().then(action), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(icon, null, Modifier.size(36.dp).padding(8.dp))
        Text(text, color = if (onClick == null) ink.muted else ink.ink, fontSize = 15.sp,
            fontWeight = if (onClick == null) FontWeight.Normal else FontWeight.SemiBold)
    }
}
