// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FlightTakeoff
import androidx.compose.material.icons.filled.Luggage
import androidx.compose.material.icons.filled.Train
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Airport
import io.github.elija7580.publit.data.CalendarTrips
import io.github.elija7580.publit.data.FlightInfo
import io.github.elija7580.publit.data.FlightPlan
import io.github.elija7580.publit.data.Itinerary
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * "To my flight" above the routes when the destination is an airport (#381, iOS `FlightBanner`): before a flight is
 * entered one row that opens [FlightSheet]; afterwards the flight, when to be at the airport, when to leave, a neutral
 * flight search and, between cities close enough, the train to compare.
 */
@Composable
fun FlightBanner(airport: Airport, flight: FlightInfo?, routes: List<Itinerary>, edit: () -> Unit, compareTrain: (Airport) -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    if (flight == null) {
        Row(Modifier.fillMaxWidth().clickable(onClick = edit).padding(horizontal = 16.dp, vertical = 4.dp).testTag("toMyFlight"),
            verticalAlignment = Alignment.CenterVertically) {
            FlightBadge(); Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(L10n.t("To my flight"), fontWeight = FontWeight.SemiBold, color = ink.ink)
                Text(L10n.f("Enter your flight from %@ and arrive in good time.", airport.name), color = ink.muted, fontSize = 15.sp)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
        }
        return
    }
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.Top) {
            FlightBadge(); Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(listOfNotNull(flight.from.iata, flight.to?.iata).joinToString(" → ") + " · " + Fmt.time(flight.departure),
                    fontWeight = FontWeight.SemiBold)
                Text(L10n.f("Be at the airport by %@ (%lld min before)", Fmt.time(flight.arriveBy), flight.leadMinutes), color = ink.muted, fontSize = 15.sp)
                val best = CalendarTrips.latestOnTime(routes, flight.arriveBy)
                if (best != null) {
                    Text(L10n.f("Leave by %@", Fmt.time(best.startTime, best.legs.firstOrNull()?.from?.tz)), color = ink.ink,
                        fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.testTag("flightLeaveBy"))
                } else if (routes.isNotEmpty()) {
                    Text(L10n.f("No connection arrives before %@", Fmt.time(flight.arriveBy)), color = ink.delay, fontSize = 15.sp)
                }
            }
            TextButton(onClick = edit, modifier = Modifier.testTag("flightEdit")) { Text(L10n.t("Change"), fontWeight = FontWeight.SemiBold) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SoftButton(L10n.t("Search flights"), icon = Icons.Filled.FlightTakeoff) {
                runCatching {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(FlightPlan.searchUrl(flight.from, flight.to, flight.departure)))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }
            }
            val to = flight.to
            if (to != null && FlightPlan.compareTrain(flight.from, to)) {
                SoftButton(L10n.f("Train to %@", to.city), Modifier.testTag("flightCompareTrain"), icon = Icons.Filled.Train) { compareTrain(to) }
            }
        }
    }
}

@Composable
private fun FlightBadge() {
    val ink = LocalInk.current
    Box(Modifier.size(34.dp).background(ink.fill, CircleShape), contentAlignment = Alignment.Center) {
        Icon(Icons.Filled.FlightTakeoff, null, Modifier.size(18.dp), tint = ink.ink)
    }
}

/** When the flight leaves, where to, and hand luggage only (iOS `FlightSheet`). Save plans to arrive early enough. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FlightSheet(airport: Airport, current: FlightInfo?, onSave: (FlightInfo) -> Unit, onClose: () -> Unit) {
    val ink = LocalInk.current
    val zone = ZoneId.systemDefault()
    var departure by remember { mutableStateOf(current?.departure ?: Instant.now().plusSeconds(4 * 3600)) }
    var to by remember { mutableStateOf(current?.to) }
    var text by remember { mutableStateOf("") }
    var hand by remember { mutableStateOf(current?.handLuggageOnly ?: false) }
    var pickDay by remember { mutableStateOf(false) }
    var pickTime by remember { mutableStateOf(false) }
    val info = FlightInfo(departure, airport, to, hand)
    val shown = departure.atZone(zone)
    ModalBottomSheet(onDismissRequest = onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = ink.surface) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(L10n.t("To my flight"), fontWeight = FontWeight.Bold, fontSize = 22.sp)
            Column {
                Text(L10n.t("From"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Text("${airport.name} (${airport.iata})", fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            }
            Text(L10n.t("Departure"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SoftButton(dayLabel(shown.toLocalDate(), java.time.LocalDate.now(zone)), Modifier.weight(1f)) { pickDay = true }
                SoftButton(Fmt.time(departure), Modifier.weight(1f).testTag("flightDeparture")) { pickTime = true }
            }
            Text(L10n.t("Flying to (optional)"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            val picked = to
            if (picked != null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("${picked.city} · ${picked.name} (${picked.iata})", Modifier.weight(1f))
                    IconButton(onClick = { to = null }) { Icon(Icons.Filled.Close, L10n.t("Remove"), tint = ink.muted) }
                }
            } else {
                OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().testTag("flightTo"),
                    placeholder = { Text(L10n.t("City or airport code")) }, singleLine = true)
                FlightPlan.search(text).filter { it.iata != airport.iata }.forEach { a ->
                    Column(Modifier.fillMaxWidth().clickable { to = a; text = "" }.padding(vertical = 6.dp)) {
                        Text("${a.city} (${a.iata})", color = ink.ink)
                        Text(a.name, color = ink.muted, fontSize = 13.sp)
                    }
                }
            }
            SwitchRow(Icons.Filled.Luggage, L10n.t("Hand luggage only"), hand) { hand = it }
            Text(L10n.f("Arrive by %@, %lld min before departure: 2 hours within the Schengen area, 3 hours outside it, 30 minutes less with hand luggage only. Your airline's advice comes first.",
                Fmt.time(info.arriveBy), info.leadMinutes), color = ink.muted, fontSize = 13.sp)
            InkButton(L10n.t("Save"), Modifier.fillMaxWidth().testTag("flightSave")) { onSave(info) }
            Box(Modifier.size(8.dp))
        }
    }
    if (pickDay) {
        val ds = rememberDatePickerState(initialSelectedDateMillis = shown.toLocalDate().atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(onDismissRequest = { pickDay = false },
            confirmButton = { TextButton(onClick = {
                ds.selectedDateMillis?.let { ms ->
                    val day = Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate()
                    departure = day.atTime(shown.toLocalTime()).atZone(zone).toInstant()
                }
                pickDay = false
            }) { Text(L10n.t("OK")) } },
            dismissButton = { TextButton(onClick = { pickDay = false }) { Text(L10n.t("Cancel")) } }) { DatePicker(ds) }
    }
    if (pickTime) {
        val tp = rememberTimePickerState(shown.hour, shown.minute, is24Hour = Fmt.timePattern.startsWith("H"))
        AlertDialog(onDismissRequest = { pickTime = false },
            confirmButton = { TextButton(onClick = {
                departure = shown.toLocalDate().atTime(LocalTime.of(tp.hour, tp.minute)).atZone(zone).toInstant(); pickTime = false
            }) { Text(L10n.t("OK")) } },
            dismissButton = { TextButton(onClick = { pickTime = false }) { Text(L10n.t("Cancel")) } },
            text = { TimePicker(tp) })
    }
}
