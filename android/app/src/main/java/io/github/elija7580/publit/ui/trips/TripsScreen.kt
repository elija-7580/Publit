// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.trips

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.data.TripStatus
import io.github.elija7580.publit.data.TripStore
import io.github.elija7580.publit.sherlane.JourneyDto
import io.github.elija7580.publit.sherlane.SherlaneJourneys
import io.github.elija7580.publit.sherlane.scheduleText
import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.ui.BevelSegmented
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.LostTimeCard
import io.github.elija7580.publit.ui.RemovableRow
import io.github.elija7580.publit.ui.SavedTripRow
import kotlinx.coroutines.CancellationException
import java.time.Instant

/** What the Trips tab opens: a trip, a usual route, the native planner (Plan a trip), or the Tickets tab (From tickets). */
class TripsActions(
    val onOpenTrip: (String) -> Unit,
    val onOpenUsual: () -> Unit,
    val onPlanTrip: () -> Unit,
    val onFromTickets: () -> Unit,
    /** A ticket of the Next trip card ("Show ticket"). */
    val onOpenPass: (String) -> Unit,
    /** A dated journey of the account with no trip saved on this phone: its prices. */
    val onOpenJourney: (JourneyDto) -> Unit,
)

/** One row of Trips: a trip saved on this phone, or a dated journey of the account that is not one of them. */
private sealed interface TripRow {
    val title: String
    val start: Instant?

    data class Phone(val trip: SavedTrip) : TripRow {
        override val title: String get() = trip.title
        override val start: Instant? get() = trip.startTime
    }

    data class Account(val journey: JourneyDto, override val start: Instant?, val end: Instant?) : TripRow {
        override val title: String get() = journey.name
    }
}

/**
 * Trips: the trips saved on this phone and the account's dated journeys under Upcoming, with the Next trip card first and the
 * usual routes under them, and Past with the lost time. "+" (round, bottom right) plans a trip or starts from the tickets.
 */
@Composable
fun TripsScreen(trips: TripStore, passes: PassStore, actions: TripsActions) {
    val ink = LocalInk.current
    val tripState by trips.state.collectAsStateWithLifecycle()
    val passList by passes.passes.collectAsStateWithLifecycle()
    val signedIn = SherlaneAuth.state.collectAsStateWithLifecycle().value is AuthState.SignedIn
    val now = remember(tripState) { Instant.now() }
    var tab by rememberSaveable { mutableStateOf(TripsTab.UPCOMING) }
    var query by rememberSaveable { mutableStateOf("") }
    var menu by remember { mutableStateOf(false) }

    // The account's journeys: dated ones and usual routes. Loaded when signed in; a failure is said, with Try again.
    var dated by remember { mutableStateOf<List<JourneyDto>>(emptyList()) }
    var usual by remember { mutableStateOf<List<JourneyDto>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var attempt by remember { mutableStateOf(0) }
    LaunchedEffect(signedIn, attempt) {
        failed = false
        dated = emptyList()
        usual = emptyList()
        if (signedIn) {
            loading = true
            try {
                dated = SherlaneJourneys.list(usual = false)
                usual = SherlaneJourneys.list(usual = true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failed = true
            } finally {
                loading = false
            }
        }
    }

    LaunchedEffect(tab) { if (tab == TripsTab.PAST) trips.recordLostTime() }

    // The Next trip card (the rule that was on Home) and the tickets it can show.
    val next = TripsRules.nextTrip(tripState.trips, { it.id }, { it.startTime }, { it.endTime }, tripState.activeId, now)
    val phoneIds = tripState.trips.map { it.id }.toSet()
    val accountRows = TripsRules.accountOnly(dated, phoneIds).map { j ->
        val (start, end) = TripsRules.window(j)
        TripRow.Account(j, start, end)
    }
    val phoneUpcoming = tripState.trips.filter { TripsRules.isUpcoming(it.endTime, now) }.map { TripRow.Phone(it) }
    val phonePast = tripState.trips.filter { !TripsRules.isUpcoming(it.endTime, now) }.map { TripRow.Phone(it) }
    val accountUpcoming = accountRows.filter { TripsRules.isUpcoming(it.end, now) }
    val accountPast = accountRows.filter { !TripsRules.isUpcoming(it.end, now) }
    val upcomingAll = TripsRules.byStart(phoneUpcoming + accountUpcoming) { it.start }
    val pastAll = TripsRules.pastFirst(phonePast + accountPast) { it.start }
    val upcomingShown = upcomingAll.filter { TripsRules.matches(query, it.title) }
    val pastShown = pastAll.filter { TripsRules.matches(query, it.title) }
    val usualShown = usual.filter { TripsRules.matches(query, it.name) }
    val nextShown = next?.takeIf { tab == TripsTab.UPCOMING && TripsRules.matches(query, it.title) }
    val validNow = passList.filter { !it.isArchived(now) && it.validity(now) is TicketPass.Validity.Valid }
    // Upcoming: the Next trip card first, then the rest of the list (the next trip is not listed twice).
    val restRows = if (tab == TripsTab.UPCOMING) TripsRules.withoutNext(upcomingShown, nextShown?.id) { (it as? TripRow.Phone)?.trip?.id } else pastShown
    val allRows = if (tab == TripsTab.UPCOMING) upcomingAll else pastAll
    val listState = TripsRules.listState(loading, failed, restRows.size + (if (nextShown != null) 1 else 0), allRows.size)

    Box(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(8.dp),
            contentPadding = PaddingValues(top = 12.dp, bottom = 96.dp)) {
            item("tabs") {
                BevelSegmented(selection = tab, options = listOf(TripsTab.UPCOMING to L10n.t("Upcoming"), TripsTab.PAST to L10n.t("Past")),
                    modifier = Modifier.padding(horizontal = 12.dp)) { tab = it }
            }
            item("search") {
                OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                    placeholder = { Text(L10n.t("Search trips")) }, singleLine = true, shape = RoundedCornerShape(14.dp))
            }
            nextShown?.let { trip ->
                item("nextTitle") { TripsSectionTitle(L10n.t("Next trip")) }
                item("next") {
                    NextTripCard(trip, now, singleTicket = validNow.singleOrNull(), onOpen = { actions.onOpenTrip(trip.id) }, onShowTicket = actions.onOpenPass)
                }
            }
            if (tab == TripsTab.PAST && query.isBlank() && tripState.lostTime.isNotEmpty()) item("lostTime") {
                LostTimeCard(tripState.lostTime, onReset = trips::resetLostTime)
            }
            when (listState) {
                TripsListState.LOADING -> item("loading") { Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { LogoLoader() } }
                TripsListState.FAILED -> item("failed") {
                    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(L10n.t("Couldn't load your trips from your account."), color = ink.muted, fontSize = 14.sp)
                        TextButton(onClick = { attempt += 1 }) { Text(L10n.t("Try again")) }
                    }
                }
                TripsListState.EMPTY -> if (nextShown == null) item("empty") {
                    Text(if (tab == TripsTab.UPCOMING) L10n.t("Save a route to see it here, add it to your calendar and get a reminder when to leave.")
                        else L10n.t("Trips that are over show here."), color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 28.dp))
                }
                TripsListState.NO_MATCH -> item("noMatch") {
                    Text(L10n.t("No trips match your search."), color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 28.dp))
                }
                TripsListState.ROWS -> if (restRows.isNotEmpty()) item("rows") {
                    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
                        Column {
                            restRows.forEachIndexed { i, row ->
                                if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                                TripRowItem(row, past = tab == TripsTab.PAST, actions = actions, trips = trips)
                            }
                        }
                    }
                }
            }
            if (tab == TripsTab.UPCOMING && usualShown.isNotEmpty()) {
                item("usualTitle") { TripsSectionTitle(L10n.t("Usual routes")) }
                item("usual") {
                    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
                        Column {
                            usualShown.forEachIndexed { i, route ->
                                if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                                Column(Modifier.fillMaxWidth().clickable(onClick = actions.onOpenUsual).padding(16.dp)) {
                                    Text(route.name, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(scheduleText(route), color = ink.muted, fontSize = 13.sp)
                                }
                            }
                        }
                    }
                }
            }
        }
        // The round "+": plan a trip, or start from the tickets (the same two actions as before).
        Box(Modifier.align(Alignment.BottomEnd).padding(16.dp)) {
            FloatingActionButton(onClick = { menu = true }, containerColor = ink.ink, contentColor = ink.onInk, shape = androidx.compose.foundation.shape.CircleShape) {
                Icon(Icons.Filled.Add, L10n.t("Add"))
            }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                DropdownMenuItem(text = { Text(L10n.t("Plan a trip")) }, onClick = { menu = false; actions.onPlanTrip() })
                DropdownMenuItem(text = { Text(L10n.t("From tickets")) }, onClick = { menu = false; actions.onFromTickets() })
            }
        }
    }
}

/** The "Next trip" card: the trip being followed or the soonest saved one; "Show ticket" when exactly one ticket is valid now. */
@Composable
private fun NextTripCard(trip: SavedTrip, now: Instant, singleTicket: TicketPass?, onOpen: () -> Unit, onShowTicket: (String) -> Unit) {
    val ink = LocalInk.current
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column {
            Row(Modifier.fillMaxWidth().clickable(onClick = onOpen).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.DateRange, null, Modifier.width(20.dp))
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(trip.toName, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(TripStatus.at(now, trip.itinerary).headline, color = ink.muted, fontSize = 14.sp)
                }
            }
            if (singleTicket != null) {
                HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                TextButton(onClick = { onShowTicket(singleTicket.id) }, modifier = Modifier.padding(horizontal = 8.dp)) { Text(L10n.t("Show ticket")) }
            }
        }
    }
}

@Composable
private fun TripsSectionTitle(text: String) {
    Text(text, color = LocalInk.current.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(start = 28.dp, top = 8.dp, bottom = 6.dp))
}

@Composable
private fun TripRowItem(row: TripRow, past: Boolean, actions: TripsActions, trips: TripStore) {
    val ink = LocalInk.current
    when (row) {
        is TripRow.Phone -> RemovableRow(onClick = { actions.onOpenTrip(row.trip.id) }, onRemove = { trips.remove(row.trip.id) }) {
            SavedTripRow(row.trip, faded = past)
        }
        is TripRow.Account -> Column(Modifier.fillMaxWidth().clickable {
            // The trip saved on this phone opens first; a journey with none opens its prices.
            val device = TripsRules.deviceTripFor(row.journey, trips.state.value.trips)
            if (device != null) actions.onOpenTrip(device.id) else actions.onOpenJourney(row.journey)
        }.padding(horizontal = 16.dp, vertical = 12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.DateRange, null, Modifier.size(18.dp), tint = ink.muted)
                Spacer(Modifier.size(10.dp))
                Text(row.title, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Text(row.start?.let { Fmt.time(it) } ?: L10n.t("Time not given"), color = ink.muted, fontSize = 13.sp)
        }
    }
}
