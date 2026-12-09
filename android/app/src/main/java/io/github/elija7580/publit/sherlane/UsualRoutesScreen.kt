// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.SherlaneAuth
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.Instant

/**
 * Usual routes in the account area: the list of the account's usual routes, a check on the map for each (its line, stops,
 * alerts, cancellations and the fare now), a new route from a saved trip, and the edit of a schedule. Signed out, it says
 * that an account is needed; nothing is stored on the phone for it.
 */
@Composable
fun UsualRoutesScreen(savedTrips: List<SavedTrip>, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val signedIn = SherlaneAuth.state.collectAsState().value is AuthState.SignedIn
    var routes by remember { mutableStateOf<List<JourneyDto>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<JourneyDto?>(null) }
    var creating by remember { mutableStateOf<SavedTrip?>(null) }
    var reload by remember { mutableStateOf(0) }
    var checkResults by remember { mutableStateOf<Map<Int, List<UsualLine>>>(emptyMap()) }

    LaunchedEffect(signedIn, reload) {
        if (!signedIn) {
            routes = emptyList()
            return@LaunchedEffect
        }
        try {
            routes = SherlaneJourneys.list(usual = true)
            error = null
            UsualRouteAlarms.armAll(context, routes.orEmpty())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = ApiMessages.of(e, L10n.t("Couldn't load your usual routes. Check your connection and try again."))
        }
    }

    val editor = editing
    val creator = creating
    if (editor != null || creator != null) {
        UsualEditor(
            existing = editor,
            trip = creator,
            onDone = {
                editing = null
                creating = null
                reload += 1
            },
        )
        return
    }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(L10n.t("Usual routes"), style = MaterialTheme.typography.titleLarge)
        }
        if (!signedIn) {
            Text(L10n.t("Sign in to your Sherlane account to keep usual routes and check them."))
            return@Column
        }
        if (savedTrips.isEmpty()) Text(L10n.t("No saved trips on this phone yet."))
        error?.let { Text(it) }
        val list = routes
        if (list == null) {
            CircularProgressIndicator()
        } else if (list.isEmpty()) {
            Text(L10n.t("You have no usual routes yet."))
        }
        list.orEmpty().forEach { route ->
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(route.name, style = MaterialTheme.typography.titleMedium)
                Text(scheduleText(route))
                checkResults[route.id]?.forEach { line ->
                    Text(line.text, color = if (line.warning) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = {
                        scope.launch {
                            try {
                                val now = Instant.now()
                                val status = UsualRouteChecks.status(route, now)
                                val labels = route.routeLegs.map { it.routeShortName.orEmpty() }
                                val lines = status?.let { UsualRouteText.lines(it, labels) }
                                    ?: listOf(UsualLine(L10n.t("This route has no zone, so it cannot be checked."), true))
                                checkResults = checkResults + (route.id to lines)
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                checkResults = checkResults + (route.id to listOf(UsualLine(ApiMessages.of(e, L10n.t("The check failed. Try again.")), true)))
                            }
                        }
                    }) { Text(L10n.t("Check now")) }
                    OutlinedButton(onClick = { editing = route }) { Text(L10n.t("Edit")) }
                    TextButton(onClick = {
                        scope.launch {
                            try {
                                SherlaneJourneys.delete(route.id)
                                UsualRouteAlarms.cancel(context, route.id)
                                reload += 1
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                error = ApiMessages.of(e, L10n.t("Couldn't delete this usual route. Try again."))
                            }
                        }
                    }) { Text(L10n.t("Delete")) }
                }
            }
        }
        // A saved trip picked here becomes a new usual route (the editor opens for it).
        if (savedTrips.isNotEmpty() && creator == null) {
            Text(L10n.t("Saved trips"), style = MaterialTheme.typography.titleSmall)
            savedTrips.take(10).forEach { trip ->
                TextButton(onClick = { creating = trip }) { Text(trip.title) }
            }
        }
    }
}

/** The days, leave time and reminder of a usual route, as its card and Home and Trips show them. */
internal fun scheduleText(route: JourneyDto): String {
    val s = route.usualSchedule ?: return L10n.t("No schedule")
    val days = DayOfWeek.values().filter { UsualRouteRules.runsOn(s.days, it) }
        .joinToString(", ") { it.name.lowercase().replaceFirstChar { c -> c.uppercase() }.take(3) }
    return L10n.f("%s at %s, reminder %d min before", days, s.leaveAt, s.leadMinutes) +
        if (s.notify) "" else " (" + L10n.t("off") + ")"
}

/** The schedule editor: days, leave time, lead and the notify switch. Saves a new route or the edited schedule. */
@Composable
private fun UsualEditor(existing: JourneyDto?, trip: SavedTrip?, onDone: () -> Unit) {
    val context: Context = LocalContext.current
    val scope = rememberCoroutineScope()
    val initial = existing?.usualSchedule
    var days by remember { mutableStateOf(initial?.days ?: UsualRouteRules.WEEKDAYS) }
    var leave by remember { mutableStateOf(initial?.leaveAt ?: "07:30") }
    var lead by remember { mutableStateOf(initial?.leadMinutes ?: UsualRouteRules.DEFAULT_LEAD_MINUTES) }
    var notify by remember { mutableStateOf(initial?.notify ?: true) }
    var saving by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            existing?.name ?: trip?.title ?: L10n.t("Usual route"),
            style = MaterialTheme.typography.titleLarge,
        )
        Text(L10n.t("Days"))
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            DayOfWeek.values().forEach { day ->
                val on = UsualRouteRules.runsOn(days, day)
                TextButton(onClick = { days = days xor UsualRouteRules.dayBit(day) }) {
                    Text((if (on) "• " else "") + day.name.take(2).lowercase().replaceFirstChar { it.uppercase() })
                }
            }
        }
        OutlinedTextField(
            value = leave,
            onValueChange = { leave = it.take(5) },
            label = { Text(L10n.t("Leave at (HH:mm)")) },
            modifier = Modifier.fillMaxWidth(),
        )
        Text(L10n.t("Remind me before"))
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            UsualRouteRules.LEAD_MINUTES.forEach { minutes ->
                TextButton(onClick = { lead = minutes }) { Text((if (lead == minutes) "• " else "") + L10n.f("%d min", minutes)) }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(checked = notify, onCheckedChange = { notify = it })
            Text(L10n.t("Send me reminders for this route"))
        }
        message?.let { Text(it) }
        Button(
            enabled = !saving,
            onClick = {
                if (!UsualRouteRules.isValidSchedule(days, leave, lead)) {
                    message = L10n.t("Pick at least one day, a leave time as HH:mm, and a reminder of 30, 60 or 120 minutes.")
                    return@Button
                }
                val schedule = UsualSchedule(days = days, leaveAt = leave, leadMinutes = lead, notify = notify)
                saving = true
                scope.launch {
                    try {
                        if (existing != null) {
                            val updated = SherlaneJourneys.update(existing.id, UpdateJourney(schedule = schedule))
                            UsualRouteAlarms.arm(context, updated)
                        } else if (trip != null) {
                            val created = SherlaneJourneys.create(
                                CreateJourney(
                                    name = trip.title,
                                    routeLegs = RouteLegs.fromLegs(trip.itinerary.legs),
                                    kind = JourneyKind.USUAL,
                                    schedule = schedule,
                                ),
                            )
                            UsualRouteAlarms.arm(context, created)
                        }
                        onDone()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        message = ApiMessages.of(e, L10n.t("Couldn't save this usual route. Try again."))
                    } finally {
                        saving = false
                    }
                }
            },
        ) { Text(L10n.t("Save")) }
        if (saving) CircularProgressIndicator()
        OutlinedButton(onClick = onDone) { Text(L10n.t("Cancel")) }
    }
}
