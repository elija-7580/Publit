// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Repeat
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.ui.BevelSegmented
import io.github.elija7580.publit.ui.EmptyState
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.SoftButton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.Instant
import java.time.format.TextStyle

// Usual routes on this phone (owner, 2026-12-09): the list with edit and delete, "Save as usual route" from a planned or saved trip,
// and the cards on Nearby. Each change is copied to the account when signed in (AccountSync); signed out, everything works the same.

private fun usualStore(context: Context): UsualRouteStore = (context.applicationContext as PublitApplication).usualRoutes

private fun dayName(day: DayOfWeek): String = day.getDisplayName(TextStyle.SHORT, L10n.locale)

/** "Weekdays at 07:30, warns 1 h before", or "No schedule". */
internal fun scheduleText(route: UsualRoute): String {
    val s = route.schedule ?: return L10n.t("No schedule")
    val text = UsualRouteRules.scheduleSummary(s.days, s.leaveAt, s.leadMinutes, L10n::t, ::dayName)
    return if (s.notify) text else text + " · " + L10n.t("no notifications")
}

/** The list of the phone's usual routes: each with Edit and Delete, a new one from a saved trip, and the limit of ten. */
@Composable
fun UsualRoutesScreen(savedTrips: List<SavedTrip>, onBack: () -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val store = remember { usualStore(context) }
    val routes by store.routes.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var editing by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf<UsualRoute?>(null) }
    var fromTrip by remember { mutableStateOf<SavedTrip?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }

    editing?.let { id ->
        val route = routes.firstOrNull { it.id == id }
        if (route == null) editing = null else {
            UsualRouteEditor(route, onCancel = { editing = null }) { changed ->
                store.update(changed.id) { changed }
                UsualRouteAlarms.sync(context, changed)
                editing = null
                scope.launch { problem = AccountSync.usualRouteChanged(changed) }
            }
            return
        }
    }
    fromTrip?.let { trip ->
        SaveUsualRouteDialog(trip.itinerary, trip.title, onDone = { fromTrip = null })
    }
    deleting?.let { route ->
        AlertDialog(onDismissRequest = { deleting = null },
            title = { Text(L10n.t("Delete usual route?")) },
            text = { Text(L10n.f("“%@” is deleted from this phone, and from your account when you are signed in.", route.name)) },
            confirmButton = {
                TextButton({
                    deleting = null
                    store.remove(route.id)
                    UsualRouteAlarms.cancel(context, route.id)
                    scope.launch { problem = AccountSync.usualRouteRemoved(route.accountId) }
                }) { Text(L10n.t("Delete"), color = ink.danger) }
            },
            dismissButton = { TextButton({ deleting = null }) { Text(L10n.t("Cancel")) } })
    }

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item("top") {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
                Text(L10n.t("Usual routes"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            }
        }
        item("about") {
            Text(L10n.t("Publit checks a usual route on Home, and with notifications on before you leave and at 8 pm the evening before."),
                color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 24.dp))
        }
        if (routes.any { it.schedule?.notify == true } && !UsualRouteAlarms.notificationsAllowed(context)) item("notifyOff") {
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(L10n.t("Notifications are off for Publit, so usual routes are checked only when you open Nearby."), color = ink.delay, fontSize = 14.sp)
                    SoftButton(L10n.t("Open settings"), Modifier.fillMaxWidth()) {
                        runCatching {
                            context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        }
                    }
                }
            }
        }
        if (routes.isEmpty()) item("empty") {
            EmptyState(L10n.t("No usual routes yet"), Icons.Filled.Repeat,
                L10n.t("Save a planned or saved trip as a usual route, and Publit checks it for changes before you leave."))
        }
        items(routes, key = { it.id }) { route ->
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(route.name, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                    if (route.summary.isNotBlank()) Text(route.summary, color = ink.muted, fontSize = 14.sp)
                    Text(scheduleText(route), color = ink.muted, fontSize = 14.sp)
                    if (route.schedule?.notify == true && route.zone == null) {
                        Text(L10n.t("This route's time zone is unknown, so it is not checked in the background."), color = ink.delay, fontSize = 13.sp)
                    }
                    Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SoftButton(L10n.t("Edit"), Modifier.weight(1f)) { editing = route.id }
                        SoftButton(L10n.t("Delete"), Modifier.weight(1f)) { deleting = route }
                    }
                }
            }
        }
        item("count") {
            Text(L10n.f("%lld of %lld usual routes", routes.size, UsualRouteRules.MAX_ROUTES), color = ink.muted, fontSize = 13.sp,
                modifier = Modifier.padding(horizontal = 24.dp))
        }
        if (routes.size < UsualRouteRules.MAX_ROUTES && savedTrips.isNotEmpty()) {
            item("fromTripTitle") {
                Text(L10n.t("New from a saved trip"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(start = 28.dp, top = 8.dp))
            }
            item("fromTrip") {
                InkCard {
                    savedTrips.take(10).forEachIndexed { i, trip ->
                        if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                        Row(Modifier.fillMaxWidth().clickable { fromTrip = trip }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(trip.title, Modifier.weight(1f), maxLines = 1)
                            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
                        }
                    }
                }
            }
        } else if (routes.size >= UsualRouteRules.MAX_ROUTES) item("full") {
            Text(L10n.t("You have 10 usual routes, the most Publit keeps. Delete one to add another."), color = ink.muted, fontSize = 13.sp,
                modifier = Modifier.padding(horizontal = 24.dp))
        }
        item("battery") {
            Text(L10n.t("Background checks run when the phone allows: with battery saving on, they may come a few minutes late."),
                color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 24.dp))
        }
        problem?.let { text -> item("problem") { Text(text, color = ink.danger, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 24.dp)) } }
    }
}

/** The schedule fields shared by the editor and the save dialog: days, leave time, warning lead and notifications. */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun ScheduleFields(days: Int, onDays: (Int) -> Unit, leave: String, onLeave: (String) -> Unit,
                           lead: Int, onLead: (Int) -> Unit, notify: Boolean, onNotify: (Boolean) -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(L10n.t("Days"), fontWeight = FontWeight.SemiBold)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            UsualRouteRules.WEEK_ORDER.forEach { day ->
                val on = UsualRouteRules.runsOn(days, day)
                FilterChip(selected = on, onClick = { onDays(days xor UsualRouteRules.dayBit(day)) }, label = { Text(dayName(day)) },
                    colors = FilterChipDefaults.filterChipColors(selectedContainerColor = ink.ink, selectedLabelColor = ink.onInk))
            }
        }
        OutlinedTextField(leave, { onLeave(it.take(5)) }, singleLine = true, modifier = Modifier.fillMaxWidth(),
            label = { Text(L10n.t("Leave at (HH:mm)")) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number))
        Text(L10n.t("Warn me before"), fontWeight = FontWeight.SemiBold)
        BevelSegmented(lead, UsualRouteRules.LEAD_MINUTES.map { m -> m to (if (m == 30) L10n.t("30 min") else if (m == 60) L10n.t("1 h") else L10n.t("2 h")) }) { onLead(it) }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(L10n.t("Notify me of changes"))
                Text(L10n.t("Checked before you leave and at 8 pm the evening before."), color = ink.muted, fontSize = 13.sp)
            }
            Switch(notify, { on ->
                onNotify(on)
                if (on && android.os.Build.VERSION.SDK_INT >= 33 && !UsualRouteAlarms.notificationsAllowed(context)) {
                    ask.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                }
            })
        }
    }
}

private const val SCHEDULE_PROBLEM = "Pick at least one day, a leave time as HH:mm, and a warning 30 min, 1 h or 2 h before."

/** Editing a usual route: its name and schedule. "No schedule" keeps it on Nearby only. */
@Composable
private fun UsualRouteEditor(route: UsualRoute, onCancel: () -> Unit, onSave: (UsualRoute) -> Unit) {
    val ink = LocalInk.current
    val s = route.schedule
    var name by remember { mutableStateOf(route.name) }
    var scheduled by remember { mutableStateOf(s != null) }
    var days by remember { mutableStateOf(s?.days ?: UsualRouteRules.WEEKDAYS) }
    var leave by remember { mutableStateOf(s?.leaveAt ?: defaultLeave(route)) }
    var lead by remember { mutableStateOf(s?.leadMinutes ?: UsualRouteRules.DEFAULT_LEAD_MINUTES) }
    var notify by remember { mutableStateOf(s?.notify ?: true) }
    var problem by remember { mutableStateOf<String?>(null) }
    androidx.activity.compose.BackHandler(onBack = onCancel)
    Column(Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onCancel) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
            Text(L10n.t("Edit usual route"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
        InkCard {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(name, { name = it.take(100) }, singleLine = true, modifier = Modifier.fillMaxWidth(), label = { Text(L10n.t("Name")) })
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(L10n.t("Repeat on a schedule"), Modifier.weight(1f))
                    Switch(scheduled, { scheduled = it })
                }
                if (scheduled) ScheduleFields(days, { days = it }, leave, { leave = it }, lead, { lead = it }, notify, { notify = it })
                else Text(L10n.t("Without a schedule the route is checked only on Nearby."), color = ink.muted, fontSize = 13.sp)
            }
        }
        problem?.let { Text(it, color = ink.danger, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 24.dp)) }
        Row(Modifier.padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SoftButton(L10n.t("Cancel"), Modifier.weight(1f), onClick = onCancel)
            InkButton(L10n.t("Save"), Modifier.weight(1f)) {
                when {
                    name.isBlank() -> problem = L10n.t("Give the route a name.")
                    scheduled && !UsualRouteRules.isValidSchedule(days, leave, lead) -> problem = L10n.t(SCHEDULE_PROBLEM)
                    else -> onSave(route.copy(name = name.trim(),
                        schedule = if (scheduled) UsualSchedule(days, leave, lead, notify) else null))
                }
            }
        }
        Spacer(Modifier.padding(bottom = 24.dp))
    }
}

/** The route's first departure as a wall clock in its zone ("07:42"), the default leave time; "07:30" when it cannot be read. */
private fun defaultLeave(route: UsualRoute): String {
    val zone = route.zone ?: return "07:30"
    val start = route.legs.firstOrNull()?.startTime?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return "07:30"
    return UsualRouteRules.formatLeaveAt(start.atZone(zone).toLocalTime())
}

/**
 * "Save as usual route" for a planned or saved trip: a name and the schedule, then the route is kept on this phone (and on the account
 * when signed in). The price now is kept as the route's snapshot; when it cannot be read, the first price the card reads is kept instead.
 */
@Composable
fun SaveUsualRouteDialog(itinerary: Itinerary, defaultName: String, onDone: (UsualRoute?) -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val store = remember { usualStore(context) }
    val draft = remember(itinerary) { UsualRoute.from(itinerary, defaultName) }
    val scope = rememberCoroutineScope()
    if (draft == null) {
        AlertDialog(onDismissRequest = { onDone(null) }, title = { Text(L10n.t("Save as usual route")) },
            text = { Text(L10n.t("This trip has no public transport leg, so there is nothing to check.")) },
            confirmButton = { TextButton({ onDone(null) }) { Text(L10n.t("OK")) } })
        return
    }
    if (store.routes.value.size >= UsualRouteRules.MAX_ROUTES) {
        AlertDialog(onDismissRequest = { onDone(null) }, title = { Text(L10n.t("Save as usual route")) },
            text = { Text(L10n.t("You have 10 usual routes, the most Publit keeps. Delete one to add another.")) },
            confirmButton = { TextButton({ onDone(null) }) { Text(L10n.t("OK")) } })
        return
    }
    var name by remember { mutableStateOf(defaultName) }
    var days by remember { mutableStateOf(UsualRouteRules.WEEKDAYS) }
    var leave by remember { mutableStateOf(defaultLeave(draft)) }
    var lead by remember { mutableStateOf(UsualRouteRules.DEFAULT_LEAD_MINUTES) }
    var notify by remember { mutableStateOf(true) }
    var problem by remember { mutableStateOf<String?>(null) }
    AlertDialog(onDismissRequest = { onDone(null) },
        title = { Text(L10n.t("Save as usual route")) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(name, { name = it.take(100) }, singleLine = true, modifier = Modifier.fillMaxWidth(), label = { Text(L10n.t("Name")) })
                ScheduleFields(days, { days = it }, leave, { leave = it }, lead, { lead = it }, notify, { notify = it })
                problem?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
            }
        },
        confirmButton = {
            TextButton({
                when {
                    name.isBlank() -> problem = L10n.t("Give the route a name.")
                    !UsualRouteRules.isValidSchedule(days, leave, lead) -> problem = L10n.t(SCHEDULE_PROBLEM)
                    else -> {
                        val route = draft.copy(name = name.trim(), schedule = UsualSchedule(days, leave, lead, notify))
                        if (!store.add(route)) {
                            problem = L10n.t("You have 10 usual routes, the most Publit keeps. Delete one to add another.")
                            return@TextButton
                        }
                        UsualRouteAlarms.sync(context, route)
                        // The price now, kept to compare with later; then the account copy (it carries the snapshot).
                        val app = context.applicationContext
                        scope.launch(kotlinx.coroutines.Dispatchers.IO + kotlinx.coroutines.NonCancellable) {
                            val price = try { SherlanePricing.price(route.legs) } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
                            if (price != null) usualStore(app).update(route.id) { it.copy(priceSnapshot = price) }
                            usualStore(app).route(route.id)?.let { AccountSync.usualRouteAdded(it) }
                        }
                        android.widget.Toast.makeText(context, L10n.t("Saved as a usual route"), android.widget.Toast.LENGTH_SHORT).show()
                        onDone(route)
                    }
                }
            }) { Text(L10n.t("Save")) }
        },
        dismissButton = { TextButton({ onDone(null) }) { Text(L10n.t("Cancel")) } })
}

/** What a card shows of a check: the status, the price changes, when it was checked, or that it is being checked. */
private data class CardState(val status: UsualStatusCheck?, val price: UsualPriceCheck?, val at: Instant?, val checking: Boolean)

/**
 * The usual routes on Nearby (the MAUI app's Home cards): each route checked through the map's `journeys/usual-status` for the rest of
 * today and through `fares/price` against its saved snapshot, again once the facts are older than three minutes while the screen is in
 * front. A failed check says so on the card, with Try again; it is never shown as "no changes". Nothing shows without routes.
 */
@Composable
fun UsualRouteCards(onOpenList: () -> Unit, onlyChanges: Boolean = false) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val store = remember { usualStore(context) }
    val routes by store.routes.collectAsStateWithLifecycle()
    if (routes.isEmpty()) return
    val states = remember { mutableStateMapOf<String, CardState>() }
    val scope = rememberCoroutineScope()
    var resumed by remember { mutableStateOf(false) }

    suspend fun check(route: UsualRoute) {
        states[route.id] = (states[route.id] ?: CardState(null, null, null, false)).copy(checking = true)
        val now = Instant.now()
        val status = UsualRouteChecker.status(route, now, now, UsualRouteChecker.endOfToday(route, now))
        val price = UsualRouteChecker.price(route, now)
        // A route saved while the price could not be read keeps the first price read now as its snapshot (no change is claimed).
        if (price.ok && route.priceSnapshot == null && price.answer != null) store.update(route.id) { it.copy(priceSnapshot = price.answer) }
        states[route.id] = CardState(status, price, status.checkedAt ?: now, false)
    }

    LifecycleResumeEffect(Unit) {
        resumed = true
        onPauseOrDispose { resumed = false }
    }
    LaunchedEffect(resumed, routes.map { it.id to it.schedule }) {
        if (!resumed) return@LaunchedEffect
        while (true) {
            val now = Instant.now()
            for (route in store.routes.value) {
                val st = states[route.id]
                if (st?.checking == true) continue
                if (st?.status?.ok == true && !UsualRouteRules.isStale(st.at, now)) continue
                if (st != null && st.status?.ok == false) continue // a failed check waits for Try again
                try { check(route) } catch (e: CancellationException) { throw e } catch (e: Exception) { }
            }
            delay(UsualRouteRules.STALE_AFTER.toMillis())
        }
    }

    // On Home (onlyChanges): only a route a notice or a change touches (a warning line or a changed price); the checks still run for all.
    val shown = if (!onlyChanges) routes else routes.filter { r ->
        val st = states[r.id]
        st?.status?.lines?.any { it.warning } == true || st?.price?.changes?.isNotEmpty() == true
    }
    if (shown.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth().clickable(onClick = onOpenList).padding(horizontal = 28.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(L10n.t("Usual routes"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Text(L10n.t("Edit"), color = ink.muted, fontSize = 13.sp)
        }
        shown.forEach { route ->
            val st = states[route.id]
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Repeat, null, Modifier.padding(end = 8.dp), tint = ink.muted)
                        Column(Modifier.weight(1f)) {
                            Text(route.name, fontWeight = FontWeight.SemiBold, maxLines = 1)
                            if (route.summary.isNotBlank()) Text(route.summary, color = ink.muted, fontSize = 13.sp, maxLines = 1)
                        }
                    }
                    when {
                        st == null || (st.checking && st.status == null) -> LogoLoader(L10n.t("Checking…"), size = 32.dp)
                        else -> {
                            st.status?.lines?.forEach { line ->
                                Text(line.text, color = if (line.warning) ink.delay else ink.ink, fontSize = 14.sp)
                            }
                            val price = st.price
                            when {
                                price == null -> {}
                                !price.ok -> Text(L10n.t("Couldn't check the price just now."), color = ink.muted, fontSize = 13.sp)
                                else -> price.lines().forEach { Text(it, color = ink.delay, fontSize = 14.sp) }
                            }
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(st.at?.let { L10n.f("Checked %@", Fmt.time(it)) }.orEmpty(), color = ink.muted, fontSize = 12.sp, modifier = Modifier.weight(1f))
                                if (st.status?.ok == false || price?.ok == false) {
                                    TextButton({ scope.launch { try { check(route) } catch (e: CancellationException) { throw e } catch (e: Exception) { } } },
                                        enabled = !st.checking) { Text(L10n.t("Try again")) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
