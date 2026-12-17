// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import androidx.compose.foundation.background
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

/** Smart Commute (#444, iOS `CommuteSheet`): weekdays, arrival time and notifications for one saved connection. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommuteSheet(connection: SavedConnection, current: Commute?, proposed: Commute?, onSave: (Commute?) -> Unit, onClose: () -> Unit) {
    val ink = LocalInk.current
    val start = current ?: proposed ?: Commute(Commute.WORKDAYS, 8 * 60 + 30)
    var days by remember { mutableStateOf(start.weekdays) }
    var minutes by remember { mutableStateOf(start.arriveBy) }
    var alerts by remember { mutableStateOf(start.alerts) }
    var pickTime by remember { mutableStateOf(false) }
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
            SoftButton(L10n.t("Arrive by") + ": " + Fmt.time(CommuteSchedule.arrival(Commute(days, minutes), LocalDate.now())),
                Modifier.fillMaxWidth().testTag("commuteTime")) { pickTime = true }
            SwitchRow(Icons.Filled.Notifications, L10n.t("Notifications"), alerts) { alerts = it }
            Text(L10n.t("Up to two hours before, Publit looks for the connection: “Leave at …” ten minutes before you have to go, and a notification when it is late or cancelled. Stays on your device."),
                color = ink.muted, fontSize = 13.sp)
            InkButton(L10n.t("Save"), Modifier.fillMaxWidth().testTag("commuteSave"), enabled = days.isNotEmpty()) {
                onSave(Commute(days, minutes, alerts))
            }
            if (current != null) SoftButton(L10n.t("Remove commute"), Modifier.fillMaxWidth().testTag("commuteRemove")) { onSave(null) }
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
