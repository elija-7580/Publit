// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Event
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Commute
import io.github.elija7580.publit.data.CommuteLearning
import io.github.elija7580.publit.data.CommuteSchedule
import io.github.elija7580.publit.data.SavedConnection
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.TextStyle

/** Smart Commute (#444, iOS `CommuteSheet`): weekdays, "Arrive by" or "Depart at" with its time, the line you take,
 *  notifications and the way back for one saved connection, with the connection Publit would take. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommuteSheet(connection: SavedConnection, current: Commute?, proposed: Commute?, onSave: (Commute?, Commute?) -> Unit, onClose: () -> Unit,
                 currentBack: Commute? = null) {
    val ink = LocalInk.current
    val context = androidx.compose.ui.platform.LocalContext.current
    val start = current ?: proposed ?: Commute(Commute.WORKDAYS, 8 * 60 + 30)
    var days by remember { mutableStateOf(start.weekdays) }
    var minutes by remember { mutableStateOf(start.arriveBy) }
    var alerts by remember { mutableStateOf(start.alerts) }
    var departs by remember { mutableStateOf(start.departs) }
    var line by remember { mutableStateOf(start.line) }
    // Lines the connections at that time start with, and the routes found (for the preview).
    var lines by remember { mutableStateOf(listOf<String>()) }
    var found by remember { mutableStateOf<Pair<java.time.Instant, List<io.github.elija7580.publit.data.Itinerary>>?>(null) }
    // The way back: the same days on the reversed connection, by [backMinutes] (arriving or leaving like the way there).
    var wayBack by remember { mutableStateOf(currentBack != null) }
    var backMinutes by remember { mutableStateOf(currentBack?.arriveBy ?: (17 * 60 + 30)) }
    var pickTime by remember { mutableStateOf(false) }
    var pickBack by remember { mutableStateOf(false) }
    val draft = Commute(days, minutes, alerts, departs, line)
    // One search for the next commute day with these settings, after a short pause.
    LaunchedEffect(departs, minutes, days) {
        // The last search was for other settings: nothing shown from it any more.
        found = null
        lines = emptyList()
        kotlinx.coroutines.delay(700)
        val target = CommuteSchedule.next(Commute(days, minutes, departs = departs), java.time.Instant.now()) ?: return@LaunchedEffect
        val client = (context.applicationContext as? io.github.elija7580.publit.PublitApplication)?.client ?: return@LaunchedEffect
        val routes = runCatching { client.plan(connection.from, connection.to, target, arriveBy = !departs).itineraries }.getOrNull() ?: return@LaunchedEffect
        found = target to routes
        lines = routes.mapNotNull { it.transitLegs.firstOrNull()?.lineName?.takeIf(String::isNotEmpty) }.distinct().take(8)
    }
    val preview = found?.let { (target, routes) -> CommuteSchedule.best(routes, draft, target, java.time.Instant.now()) }
    ModalBottomSheet(onDismissRequest = onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = ink.surface) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(L10n.t("Commute"), fontWeight = FontWeight.Bold, fontSize = 22.sp)
            Column {
                Text(connection.fromName, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
                Text("→ " + connection.toName, color = ink.muted, fontSize = 15.sp)
                Text(L10n.t("On these days Publit finds the connection that gets you there in time."), color = ink.muted, fontSize = 13.sp,
                    modifier = Modifier.padding(top = 6.dp))
            }
            Text(L10n.t("Days"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Row(Modifier.fillMaxWidth().testTag("commuteDays"), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                DayOfWeek.entries.forEach { d ->
                    val w = Commute.weekday(d)
                    InkChip(d.getDisplayName(TextStyle.NARROW, L10n.locale), selected = w in days, modifier = Modifier.weight(1f)) {
                        days = if (w in days) days - w else days + w
                    }
                }
            }
            Row(Modifier.fillMaxWidth().testTag("commuteMode"), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                InkChip(L10n.t("Arrive by"), selected = !departs, modifier = Modifier.weight(1f)) { departs = false }
                InkChip(L10n.t("Depart at"), selected = departs, modifier = Modifier.weight(1f)) { departs = true }
            }
            SoftButton(L10n.t(if (departs) "Depart at" else "Arrive by") + ": " + Fmt.time(CommuteSchedule.arrival(Commute(days, minutes), LocalDate.now())),
                Modifier.fillMaxWidth().testTag("commuteTime")) { pickTime = true }
            Text(L10n.t("Line"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).testTag("commuteLine"), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                InkChip(L10n.t("Any line"), selected = line == null) { line = null }
                (lines + listOfNotNull(line)).distinct().forEach { l -> InkChip(l, selected = line == l) { line = l } }
            }
            preview?.let { p ->
                Column(Modifier.testTag("commutePreview")) {
                    Text(L10n.f("Leave at %@ for %@", Fmt.time(p.startTime, p.legs.firstOrNull()?.from?.tz), connection.toName),
                        fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                    Text(io.github.elija7580.publit.notify.CommuteAlerts.rideText(p), color = ink.muted, fontSize = 13.sp)
                }
            }
            SwitchRow(Icons.Filled.Notifications, L10n.t("Notifications"), alerts) { alerts = it }
            Text(L10n.t("Up to two hours before, Publit looks for the connection: “Leave at …” ten minutes before you have to go, and a notification when it is late or cancelled. Stays on your device."),
                color = ink.muted, fontSize = 13.sp)
            SwitchRow(Icons.AutoMirrored.Filled.Undo, L10n.t("Way back"), wayBack) { wayBack = it }
            if (wayBack) SoftButton(L10n.t(if (departs) "Depart at" else "Arrive back by") + ": " + Fmt.time(CommuteSchedule.arrival(Commute(days, backMinutes), LocalDate.now())),
                Modifier.fillMaxWidth().testTag("commuteBackTime")) { pickBack = true }
            InkButton(L10n.t("Save"), Modifier.fillMaxWidth().testTag("commuteSave"), enabled = days.isNotEmpty()) {
                onSave(draft, if (wayBack) Commute(days, backMinutes, alerts, departs, currentBack?.line) else null)
            }
            if (current != null) SoftButton(L10n.t("Remove commute"), Modifier.fillMaxWidth().testTag("commuteRemove")) { onSave(null, currentBack) }
            Box(Modifier.size(8.dp))
        }
    }
    if (pickTime) {
        val tp = rememberTimePickerState(minutes / 60, minutes % 60, is24Hour = Fmt.timePattern.startsWith("H"))
        AlertDialog(onDismissRequest = { pickTime = false },
            confirmButton = { TextButton(onClick = { minutes = tp.hour * 60 + tp.minute; pickTime = false }) { Text(L10n.t("OK")) } },
            dismissButton = { TextButton(onClick = { pickTime = false }) { Text(L10n.t("Cancel")) } },
            text = { TimePicker(tp) })
    }
    if (pickBack) {
        val tp = rememberTimePickerState(backMinutes / 60, backMinutes % 60, is24Hour = Fmt.timePattern.startsWith("H"))
        AlertDialog(onDismissRequest = { pickBack = false },
            confirmButton = { TextButton(onClick = { backMinutes = tp.hour * 60 + tp.minute; pickBack = false }) { Text(L10n.t("OK")) } },
            dismissButton = { TextButton(onClick = { pickBack = false }) { Text(L10n.t("Cancel")) } },
            text = { TimePicker(tp) })
    }
}

/** A learned regular trip (iOS `CommuteSuggestionCard`): "Make this a commute?" and "Not now", which puts it away for good. */
@Composable
fun CommuteSuggestionCard(s: CommuteLearning.Suggestion, open: () -> Unit, dismiss: () -> Unit) {
    val ink = LocalInk.current
    val openSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val hideSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    InkCard(Modifier.padding(horizontal = 12.dp).testTag("commuteSuggestion")) {
        Row(Modifier.fillMaxWidth().pressFeel(openSource, 0.985f).pressClick(openSource, onClick = open).padding(14.dp),
            verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(36.dp).background(Signature, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Event, null, Modifier.size(18.dp), tint = LightInk.ink)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(L10n.t("Make this a commute?"), color = ink.ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                Text("${s.from.name} → ${s.to.name}", color = ink.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 2)
                Text(L10n.f("You took it on %lld days, usually arriving by %@. Publit can tell you when to leave and when it is late.",
                    s.trips, Fmt.time(CommuteSchedule.arrival(s.commute, LocalDate.now()))), color = ink.muted, fontSize = 13.sp)
            }
        }
        androidx.compose.material3.HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
        Box(Modifier.fillMaxWidth().pressFeel(hideSource, 0.985f).pressClick(hideSource, onClick = dismiss).padding(vertical = 12.dp)
            .testTag("commuteSuggestionHide"), contentAlignment = Alignment.Center) {
            Text(L10n.t("Not now"), color = ink.muted, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

/**
 * Smart Commute (#444) on Nearby (iOS `CommuteTodayCard`): the next planned commute (today, or tomorrow from the evening
 * before) with when to leave, its first ride and whether that ride is late or cancelled. Tapping opens the connection,
 * arriving by the commute's time. Gone once the ride has left.
 */
@Composable
fun CommuteTodayCard(connection: SavedConnection, snap: io.github.elija7580.publit.data.CommuteSnapshot, open: () -> Unit) {
    val ink = LocalInk.current
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val today = snap.target.atZone(java.time.ZoneId.systemDefault()).toLocalDate() == LocalDate.now()
    InkCard(Modifier.testTag("commuteToday")) {
        Row(Modifier.fillMaxWidth().pressFeel(source, 0.985f).pressClick(source, onClick = open).padding(14.dp),
            verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(36.dp).background(Signature, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Event, null, Modifier.size(18.dp), tint = LightInk.ink)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(L10n.t("Your commute") + " · " + L10n.t(if (today) "Today" else "Tomorrow"), color = ink.muted, fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold)
                Text(L10n.f("Leave at %@ for %@", Fmt.time(snap.leave), connection.toName), color = ink.ink, fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold)
                Text(L10n.f("%@ at %@ from %@, arrive %@.", snap.line, Fmt.time(snap.departure), snap.fromStop, Fmt.time(snap.arrival)),
                    color = ink.muted, fontSize = 13.sp)
                if (snap.toldCancelled) Text(L10n.f("%@ at %@ is cancelled", snap.line, Fmt.time(snap.scheduledDeparture)),
                    color = ink.danger, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                else if (snap.lateMinutes > 0) Text(L10n.f("%@ is %lld min late", snap.line, snap.lateMinutes),
                    color = ink.delay, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
