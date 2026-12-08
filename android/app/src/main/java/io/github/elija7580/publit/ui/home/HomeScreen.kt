// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.home

import android.Manifest
import android.content.Intent
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Work
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.Alerts
import io.github.elija7580.publit.data.CalendarAppointment
import io.github.elija7580.publit.data.CalendarTrips
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.PlaceRole
import io.github.elija7580.publit.data.SavedConnection
import io.github.elija7580.publit.data.SavedLine
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.Alert
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.data.StopNoticeGroup
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.data.TripStatus
import io.github.elija7580.publit.data.TripStore
import io.github.elija7580.publit.location.CalendarSuggestions
import io.github.elija7580.publit.location.LocationAccess
import io.github.elija7580.publit.sherlane.JourneyDto
import io.github.elija7580.publit.sherlane.SherlaneJourneys
import io.github.elija7580.publit.sherlane.UsualLine
import io.github.elija7580.publit.sherlane.UsualRouteChecks
import io.github.elija7580.publit.sherlane.UsualRouteText
import io.github.elija7580.publit.sherlane.scheduleText
import io.github.elija7580.publit.tickets.PassGroup
import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.ui.DepartureRow
import io.github.elija7580.publit.ui.EmptyState
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.KeyRow
import io.github.elija7580.publit.ui.LineBadge
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.NearbyState
import io.github.elija7580.publit.ui.NearbyStopSearch
import io.github.elija7580.publit.ui.NearbyViewModel
import io.github.elija7580.publit.ui.PassCard
import io.github.elija7580.publit.ui.PlaceText
import io.github.elija7580.publit.ui.RemovableRow
import io.github.elija7580.publit.ui.ShortcutSymbol
import io.github.elija7580.publit.ui.StationHeader
import io.github.elija7580.publit.ui.TourTarget
import io.github.elija7580.publit.ui.WhereToRow
import io.github.elija7580.publit.ui.moveActions
import io.github.elija7580.publit.ui.tourTarget
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap

/**
 * What Home's rows open. PublitApp routes each one (its screens, and the Map and Trips tabs).
 */
class HomeActions(
    val onWhereTo: () -> Unit,
    val onAboard: () -> Unit,
    val onOpenMap: () -> Unit,
    /** A route from here to a place, now (a shortcut, a saved place, a stop's arrow). */
    val onRoute: (name: String, at: LatLon) -> Unit,
    val onOpenStop: (id: String, name: String, exact: Boolean) -> Unit,
    val onOpenDeparture: (StopTime, StopGroup) -> Unit,
    val onOpenTrip: (String) -> Unit,
    val onOpenPass: (String) -> Unit,
    val onOpenLine: (SavedLine) -> Unit,
    val onConnection: (SavedConnection) -> Unit,
    val onAppointment: (CalendarAppointment) -> Unit,
    /** The place search that picks a place for a row (Home or Work, a shortcut), then calls [done] with it. */
    val onSearch: (title: String, done: (SavedPlace) -> Unit) -> Unit,
    val onOpenUsual: () -> Unit,
)

/** A stop's departures and alerts as its card shows them. */
private data class StopBoard(
    val departures: List<StopTime> = emptyList(),
    val alerts: List<Alert> = emptyList(),
    val error: String? = null,
    val loaded: Boolean = false,
)

/**
 * Home (Nearby and Saved are folded in here): the next trip, valid tickets, saved stops with
 * their departures, usual routes, nearby stops, Where to and the shortcuts, and the saved lines, connections and places.
 * Departures refresh every 30 seconds while Home is in front; a failed board says so and offers Try again.
 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(vm: NearbyViewModel, client: TransitousClient, favorites: FavoritesStore, trips: TripStore, passes: PassStore,
               actions: HomeActions) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val state by vm.state.collectAsStateWithLifecycle()
    val fav by favorites.state.collectAsStateWithLifecycle()
    val tripState by trips.state.collectAsStateWithLifecycle()
    val passList by passes.passes.collectAsStateWithLifecycle()
    val now by produceState(Instant.now()) { while (true) { value = Instant.now(); delay(15_000) } }
    val permission = rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions()) { vm.permissionResult() }

    // Position and the nearby board run only while Home is in front.
    LifecycleResumeEffect(Unit) {
        vm.setActive(true)
        onPauseOrDispose { vm.setActive(false) }
    }

    // The next calendar event with a place, read again each time Home comes to the front (CalendarSuggestions).
    val appointments by CalendarSuggestions.appointments.collectAsStateWithLifecycle()
    val calendarOn by CalendarSuggestions.enabled.collectAsStateWithLifecycle()
    val calendarScope = rememberCoroutineScope()
    LifecycleResumeEffect(fav.items) {
        calendarScope.launch { CalendarSuggestions.refresh(context, vm.state.value.fix?.coordinate, fav.items) }
        onPauseOrDispose { }
    }
    val appointment = if (calendarOn) CalendarTrips.next(appointments, now) else null

    // The account's usual routes (signed in only); a failed read is shown as a failure, not as none.
    val signedIn = SherlaneAuth.state.collectAsStateWithLifecycle().value is AuthState.SignedIn
    var usualRoutes by remember { mutableStateOf<List<JourneyDto>>(emptyList()) }
    var usualFailed by remember { mutableStateOf(false) }
    LaunchedEffect(signedIn) {
        usualFailed = false
        usualRoutes = if (!signedIn) emptyList() else try {
            SherlaneJourneys.list(usual = true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            usualFailed = true
            emptyList()
        }
    }

    // Notices of the saved stops, one group per agency, read every two minutes while Home is in front. A stop whose read
    // fails adds nothing: the section only lists notices that were read.
    val savedStopKeys = fav.stops.map { it.stopId ?: it.id }
    var stopNotices by remember { mutableStateOf<List<StopNoticeGroup>>(emptyList()) }
    val homeLifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(savedStopKeys) {
        homeLifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                stopNotices = HomeRules.byAgency(savedStopKeys.flatMap { id ->
                    try {
                        client.stopNotices(id)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        emptyList<StopNoticeGroup>()
                    }
                })
                delay(120_000)
            }
        }
    }

    val savedStopIds = fav.stops.mapNotNull { it.stopId }.toSet()
    val nearby = HomeRules.nearbyStops(state.groups, savedStopIds)
    val next = HomeRules.nextTrip(tripState.trips, tripState.activeId, now)
    val validNow = passList.filter { !it.isArchived(now) && it.validity(now) is TicketPass.Validity.Valid }
    val facts = HomeFacts(
        needsLocation = state.access == LocationAccess.NOT_ASKED || !state.servicesOn,
        savedAlerts = stopNotices.isNotEmpty(),
        nextTrip = next != null,
        validTickets = validNow.size,
        savedStops = fav.stops.size,
        usualRoutes = usualRoutes.isNotEmpty() || usualFailed,
        savedOther = fav.lines.size + fav.connections.size + fav.places.size,
    )
    val requestLocation = { permission.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Text(L10n.t("Home"), fontWeight = FontWeight.Bold, fontSize = 32.sp, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp))
        PullToRefreshBox(isRefreshing = false, onRefresh = vm::refresh, modifier = Modifier.fillMaxSize()) {
            LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp),
                contentPadding = PaddingValues(bottom = 24.dp)) {
                HomeRules.sections(facts).forEach { section ->
                    when (section) {
                        HomeSection.LOCATION -> item("location") {
                            Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
                                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    if (state.access == LocationAccess.NOT_ASKED) {
                                        Text(L10n.t("Allow location"), fontWeight = FontWeight.SemiBold)
                                        Text(L10n.t("Allow location access in Settings to see departures near you. Trip planning works without it."), color = ink.muted, fontSize = 14.sp)
                                        InkButton(L10n.t("Allow location"), onClick = requestLocation)
                                    } else {
                                        Text(L10n.t("Location is off"), fontWeight = FontWeight.SemiBold)
                                        Text(L10n.t("Turn location on in quick settings to see departures near you."), color = ink.muted, fontSize = 14.sp)
                                        InkButton(L10n.t("Settings"), onClick = {
                                            context.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                        })
                                    }
                                }
                            }
                        }
                        HomeSection.SAVED_ALERTS -> {
                            item("alertsTitle") { SectionTitle(L10n.t("Alerts for saved stops")) }
                            items(stopNotices, key = { "alerts-${it.operatorGlobalId}" }) { group -> AgencyAlertsCard(group) }
                        }
                        HomeSection.NEXT_TRIP -> next?.let { t -> item("next") {
                            NextTripCard(t, now, singleTicket = validNow.singleOrNull(), onOpen = { actions.onOpenTrip(t.id) }, onShowTicket = actions.onOpenPass)
                        } }
                        HomeSection.TICKETS_NOW -> {
                            item("ticketsTitle") { SectionTitle(PassGroup.VALID.title) }
                            items(validNow, key = { "ticket-${it.id}" }) { p ->
                                Box(Modifier.padding(horizontal = 12.dp).clickable { actions.onOpenPass(p.id) }) {
                                    PassCard(p, compact = true, now = now, store = passes)
                                }
                            }
                        }
                        HomeSection.SAVED_STOPS -> {
                            item("savedTitle") { SectionTitle(L10n.t("Saved stops")) }
                            items(fav.stops, key = { "saved-${it.id}" }) { p ->
                                SavedStopCard(client, p, favorites, now, actions)
                            }
                        }
                        HomeSection.USUAL_ROUTES -> {
                            item("usualTitle") { SectionTitle(L10n.t("Usual routes")) }
                            if (usualFailed) item("usualFailed") {
                                Text(L10n.t("Couldn't load your usual routes."), color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 28.dp))
                            }
                            items(usualRoutes, key = { "usual-${it.id}" }) { route -> UsualRouteCard(route, actions.onOpenUsual) }
                        }
                        HomeSection.NEARBY -> {
                            item("nearbyTitle") { SectionTitle(L10n.t("Nearby")) }
                            nearbyItems(this, vm, state, nearby, now, actions, noSavedStops = fav.stops.isEmpty())
                        }
                        HomeSection.WHERE_TO -> item("whereTo") {
                            WhereToCard(appointment, fav, favorites, actions)
                        }
                        HomeSection.SAVED_OTHER -> item("savedOther") {
                            SavedOtherCard(fav, favorites, actions)
                        }
                        HomeSection.STOP_SEARCH -> item("stopSearch") {
                            NearbyStopSearch(vm, onOpenStop = { g -> actions.onOpenStop(g.id, g.name, g.isPole) })
                        }
                    }
                }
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
                    Text(L10n.f("Next trip: %@", trip.toName), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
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

/**
 * The last check of each usual route on Home, kept while the app runs. A card on screen re-checks its route when the
 * check is older than [UsualRouteChecks.MAX_AGE_SECONDS] (or was never made); the list itself is not checked as a whole.
 */
private object UsualRouteMemory {
    private val checks = ConcurrentHashMap<Int, Pair<Instant, List<UsualLine>>>()

    fun checkedAt(id: Int): Instant? = checks[id]?.first

    fun lines(id: Int): List<UsualLine>? = checks[id]?.second

    fun put(id: Int, at: Instant, lines: List<UsualLine>) {
        checks[id] = at to lines
    }
}

/**
 * A usual route on Home: its name, schedule, and what the map says about its legs now (the usual-status read). The card
 * checks its own route only when it is on screen and the last check is stale. A failed check says so, with Try again;
 * it never shows an old answer as a new one.
 */
@Composable
private fun UsualRouteCard(route: JourneyDto, onOpen: () -> Unit) {
    val ink = LocalInk.current
    var lines by remember(route.id) { mutableStateOf(UsualRouteMemory.lines(route.id)) }
    var failed by remember(route.id) { mutableStateOf(false) }
    var attempt by remember(route.id) { mutableStateOf(0) }
    LaunchedEffect(route.id, attempt) {
        // Try again always checks; a card that is composed again checks only a stale route.
        if (attempt == 0 && !UsualRouteChecks.isStale(UsualRouteMemory.checkedAt(route.id), Instant.now())) return@LaunchedEffect
        failed = false
        try {
            val now = Instant.now()
            val status = UsualRouteChecks.status(route, now)
            val checked = status?.let { UsualRouteText.lines(it, emptyList()) } ?: emptyList()
            UsualRouteMemory.put(route.id, now, checked)
            lines = checked
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failed = true
        }
    }
    Surface(onClick = onOpen, modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(route.name, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(scheduleText(route), color = ink.muted, fontSize = 13.sp)
            val shown = lines
            when {
                failed -> Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(L10n.t("Couldn't check this route just now"), color = ink.muted, fontSize = 14.sp, modifier = Modifier.weight(1f))
                    TextButton(onClick = { attempt += 1 }) { Text(L10n.t("Try again")) }
                }
                shown == null -> Text(L10n.t("Checking the route…"), color = ink.muted, fontSize = 14.sp)
                shown.isEmpty() -> Text(L10n.t("No status yet."), color = ink.muted, fontSize = 14.sp)
                else -> shown.forEach { line ->
                    Text(line.text, color = if (line.warning) ink.danger else ink.muted, fontSize = 14.sp)
                }
            }
        }
    }
}

/** One agency's notices at the saved stops: a collapsible card, open by default, each notice with its words and its AI note. */
@Composable
private fun AgencyAlertsCard(group: StopNoticeGroup) {
    val ink = LocalInk.current
    var open by remember(group.operatorGlobalId) { mutableStateOf(true) }
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column {
            Row(Modifier.fillMaxWidth().clickable { open = !open }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Warning, null, Modifier.size(20.dp), tint = ink.delay)
                Spacer(Modifier.width(10.dp))
                Text(group.operatorName, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, Modifier.size(20.dp), tint = ink.muted)
            }
            if (open) group.notices.forEach { notice ->
                HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (notice.header.isNotEmpty()) Text(notice.header, color = ink.delay, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    if (notice.description.isNotEmpty()) Text(notice.description, color = ink.muted, fontSize = 13.sp)
                    if (notice.ai) Text(L10n.t("Read by AI, may be wrong."), color = ink.muted, fontSize = 12.sp)
                }
            }
        }
    }
}

/** A saved stop with its own departures, refreshed every 30 seconds while Home is in front. */
@Composable
private fun SavedStopCard(client: TransitousClient, place: SavedPlace, favorites: FavoritesStore, now: Instant, actions: HomeActions) {
    val stopId = place.stopId ?: place.id
    var board by remember(stopId) { mutableStateOf(StopBoard()) }
    var attempt by remember(stopId) { mutableStateOf(0) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(stopId, attempt) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                board = try {
                    val reply = client.departures(stopId, 100, 150)
                    val at = Instant.now()
                    StopBoard(
                        departures = StopTime.upcoming(reply.stopTimes, at).take(5),
                        alerts = Alerts.relevant(reply.place?.alertsList.orEmpty(), at),
                        loaded = true,
                    )
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    board.copy(error = e.message ?: e.javaClass.simpleName, loaded = true)
                }
                delay(30_000)
            }
        }
    }
    val group = StopGroup(id = stopId, name = place.name, coordinate = place.coordinate, stopIds = listOf(stopId),
        departures = board.departures, distance = null, isPole = place.exact == true)
    StopCard(group, board, now, tourTarget = null, extra = listOf(L10n.t("Remove") to { favorites.remove(place.id) }),
        onOpenStop = { actions.onOpenStop(stopId, place.name, place.exact == true) },
        onRoute = { actions.onRoute(place.name, place.coordinate) },
        onOpenDeparture = { st -> actions.onOpenDeparture(st, group) },
        onRetry = { attempt += 1 })
}

/** The stop card: its name, the alerts it has, up to five departures, and the menu (⋮) and the route arrow. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun StopCard(group: StopGroup, board: StopBoard, now: Instant, tourTarget: TourTarget?, extra: List<Pair<String, () -> Unit>>,
                     onOpenStop: () -> Unit, onRoute: () -> Unit, onOpenDeparture: (StopTime) -> Unit, onRetry: (() -> Unit)?) {
    val ink = LocalInk.current
    var menu by remember { mutableStateOf(false) }
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column {
            Row(Modifier.tourTarget(tourTarget), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f).combinedClickable(onClick = onOpenStop, onLongClick = { menu = true })) {
                    StationHeader(group, nearest = tourTarget != null)
                }
                Box {
                    IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, L10n.t("More")) }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        extra.forEach { (title, action) ->
                            DropdownMenuItem(text = { Text(title) }, onClick = { menu = false; action() })
                        }
                    }
                }
                IconButton(onClick = onRoute, modifier = Modifier.padding(end = 8.dp)) {
                    Icon(Icons.Filled.Directions, L10n.t("Route here"), Modifier.background(ink.fill, CircleShape).padding(8.dp))
                }
            }
            board.alerts.take(2).forEach { alert ->
                Text(alert.headerText, color = ink.delay, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp))
            }
            board.departures.forEach { st ->
                HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                DepartureRow(st, now) { onOpenDeparture(st) }
            }
            when {
                board.error != null && board.departures.isEmpty() -> Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(L10n.t("Couldn't load departures"), color = ink.muted, fontSize = 14.sp, modifier = Modifier.weight(1f))
                    if (onRetry != null) TextButton(onClick = onRetry) { Text(L10n.t("Try again")) }
                }
                !board.loaded -> Text(L10n.t("Loading…"), color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
                board.departures.isEmpty() -> Text(L10n.t("No departures soon"), color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
            }
            HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            Text(L10n.t("All departures"), fontWeight = FontWeight.Medium, fontSize = 15.sp,
                modifier = Modifier.fillMaxWidth().clickable(onClick = onOpenStop).padding(16.dp))
        }
    }
}

/** Nearby: the stops within 500 m (at most three, not the saved ones), or the state that says why there are none. */
private fun nearbyItems(scope: LazyListScope, vm: NearbyViewModel, state: NearbyState, nearby: List<StopGroup>, now: Instant,
                        actions: HomeActions, noSavedStops: Boolean) {
    with(scope) {
        when {
            state.error != null && !state.loading && state.groups.isEmpty() -> item("nearbyError") {
                EmptyState(L10n.t("Departures unavailable"), Icons.Filled.Tram, state.error)
            }
            state.fix == null && state.access != LocationAccess.NOT_ASKED && state.servicesOn -> item("nearbyLocating") {
                Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    LogoLoader()
                    Text(L10n.t("Waiting for your location…"), color = LocalInk.current.muted)
                }
            }
            nearby.isEmpty() && noSavedStops && state.groups.isEmpty() -> item("nearbyEmpty") {
                EmptyState(L10n.t("No departures nearby"), Icons.Filled.Tram,
                    L10n.t("Flag a stop on the map to see its departures here.")) {
                    InkButton(L10n.t("Open Map"), onClick = actions.onOpenMap)
                }
            }
            nearby.isEmpty() -> item("nearbyNone") {
                Text(L10n.t("No stops within 500 m."), color = LocalInk.current.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 28.dp))
            }
        }
        items(nearby, key = { "near-${it.id}" }) { group ->
            val first = nearby.first() == group
            StopCard(group, StopBoard(departures = group.departures, loaded = true), now,
                tourTarget = if (first) TourTarget.DEPARTURES else null,
                extra = listOf(L10n.t("Hide this stop") to { vm.hide(group) }),
                onOpenStop = { actions.onOpenStop(group.id, group.name, group.isPole) },
                onRoute = { actions.onRoute(group.name, group.coordinate) },
                onOpenDeparture = { st -> actions.onOpenDeparture(st, group) },
                onRetry = null)
        }
    }
}

/** Where to, the Home and Work places and the shortcuts, and the next calendar appointment with a place. */
@Composable
private fun WhereToCard(appointment: CalendarAppointment?, fav: FavoritesStore.State, favorites: FavoritesStore, actions: HomeActions) {
    val ink = LocalInk.current
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column {
            WhereToRow(actions.onWhereTo, actions.onAboard)
            appointment?.let { a ->
                Divider()
                Row(Modifier.fillMaxWidth().clickable { actions.onAppointment(a) }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.CalendarMonth, null, Modifier.width(20.dp))
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(L10n.f("Next appointment: %@", a.displayTitle), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(CalendarTrips.nearbyDetail(Fmt.time(a.start), a.placeName), color = ink.muted, fontSize = 14.sp,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
            PlaceRole.entries.forEachIndexed { i, role ->
                Divider()
                val p = fav.place(role)
                val change = { actions.onSearch(L10n.f("Set %@", role.title)) { picked -> favorites.set(picked, role) } }
                if (p == null) Box(Modifier.tourTarget(if (i == 0) TourTarget.HOME_WORK else null)) {
                    KeyRow(Icons.Filled.Add, L10n.f("Set %@", role.title), null, onClick = change)
                } else {
                    var menu by remember { mutableStateOf(false) }
                    Box(Modifier.tourTarget(if (i == 0) TourTarget.HOME_WORK else null)) {
                        KeyRow(if (role == PlaceRole.HOME) Icons.Filled.Home else Icons.Filled.Work, role.title, p.name,
                            onClick = { actions.onRoute(p.name, p.coordinate) }, onLong = { menu = true })
                        DropdownMenu(menu, { menu = false }) {
                            DropdownMenuItem({ Text(L10n.t("Change")) }, { menu = false; change() })
                            DropdownMenuItem({ Text(L10n.t("Remove"), color = ink.danger) }, { menu = false; favorites.clear(role) })
                        }
                    }
                }
            }
            fav.shortcuts.forEachIndexed { i, p ->
                Divider()
                PinnedShortcutRow(p, i, fav.shortcuts.size, favorites, actions)
            }
            Divider()
            KeyRow(Icons.Filled.Add, L10n.t("Add shortcut"), null,
                onClick = { actions.onSearch(L10n.t("Add shortcut")) { picked -> favorites.addShortcut(picked, ShortcutSymbol.DEFAULT) } })
        }
    }
}

/** A shortcut next to Home and Work: a route from here on tap; the menu sets its symbol, moves it or removes it (Publit#22). */
@Composable
private fun PinnedShortcutRow(p: SavedPlace, index: Int, count: Int, favorites: FavoritesStore, actions: HomeActions) {
    val ink = LocalInk.current
    var menu by remember { mutableStateOf(false) }
    var symbols by remember { mutableStateOf(false) }
    Box {
        KeyRow(ShortcutSymbol.of(p), p.keyTitle, p.subtitle, onClick = { actions.onRoute(p.name, p.coordinate) }, onLong = { menu = true })
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem({ Text(L10n.t("Symbol")) }, { menu = false; symbols = true })
            moveActions(index, count) { up -> favorites.moveShortcut(index, up) }.forEach { (t, a) -> DropdownMenuItem({ Text(t) }, { menu = false; a() }) }
            DropdownMenuItem({ Text(L10n.t("Remove shortcut")) }, { menu = false; favorites.removeShortcut(p.id) })
            DropdownMenuItem({ Text(L10n.t("Remove"), color = ink.danger) }, { menu = false; favorites.remove(p.id) })
        }
        DropdownMenu(symbols, { symbols = false }) {
            ShortcutSymbol.all.forEach { (name, icon) ->
                DropdownMenuItem({ Icon(icon, name, tint = if (name == (p.symbol ?: ShortcutSymbol.DEFAULT)) ink.ink else ink.muted) },
                    { symbols = false; favorites.setSymbol(p.id, name) })
            }
        }
    }
}

/** Saved lines, connections and places, the last section of Home (what Saved held). */
@Composable
private fun SavedOtherCard(fav: FavoritesStore.State, favorites: FavoritesStore, actions: HomeActions) {
    val ink = LocalInk.current
    Column {
        SectionTitle(L10n.t("Saved"))
        Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
            Column {
                fav.connections.forEachIndexed { i, c ->
                    if (i > 0) Divider()
                    RemovableRow(onClick = { actions.onConnection(c) }, onRemove = { favorites.removeConnection(c.id) },
                        extra = listOf(L10n.t("Way back") to { actions.onConnection(c.reversed) }) +
                            moveActions(i, fav.connections.size) { up -> favorites.moveConnection(i, up) }) {
                        Icon(Icons.Filled.Route, null, Modifier.size(20.dp), tint = ink.muted)
                        Spacer(Modifier.width(12.dp))
                        Column {
                            Text(c.fromName, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("→ " + c.toName, color = ink.muted, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
                fav.lines.forEachIndexed { i, line ->
                    if (i > 0 || fav.connections.isNotEmpty()) Divider()
                    RemovableRow(onClick = { actions.onOpenLine(line) }, onRemove = { favorites.removeLine(line.id) },
                        extra = moveActions(i, fav.lines.size) { up -> favorites.moveLine(i, up) }) {
                        LineBadge(line)
                        Spacer(Modifier.width(10.dp))
                        Column {
                            Text(L10n.f("At %@", line.stopName), maxLines = 1, overflow = TextOverflow.Ellipsis)
                            line.headsign?.let { Text("→ $it", color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                        }
                    }
                }
                fav.places.forEachIndexed { i, p ->
                    if (i > 0 || fav.connections.isNotEmpty() || fav.lines.isNotEmpty()) Divider()
                    RemovableRow(onClick = { actions.onRoute(p.name, p.coordinate) }, onRemove = { favorites.remove(p.id) },
                        extra = listOf(L10n.t("Home") to { favorites.set(p, PlaceRole.HOME) }, L10n.t("Work") to { favorites.set(p, PlaceRole.WORK) },
                            L10n.t("Make a shortcut") to { favorites.addShortcut(p, ShortcutSymbol.DEFAULT) }) +
                            moveActions(i, fav.places.size) { up -> favorites.movePlace(i, up) }) {
                        PlaceText(Icons.Filled.Place, p)
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(text, color = LocalInk.current.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(start = 28.dp, top = 8.dp, bottom = 6.dp))
}

@Composable
private fun Divider() = HorizontalDivider(color = LocalInk.current.hairline, modifier = Modifier.padding(horizontal = 16.dp))
