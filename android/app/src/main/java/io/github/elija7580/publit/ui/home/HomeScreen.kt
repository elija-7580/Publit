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
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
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
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.Alert
import io.github.elija7580.publit.data.Alerts
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.StopNoticeGroup
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.location.LocationAccess
import io.github.elija7580.publit.ui.DepartureRow
import io.github.elija7580.publit.ui.EmptyState
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.NearbyState
import io.github.elija7580.publit.ui.NearbyViewModel
import io.github.elija7580.publit.ui.StationHeader
import io.github.elija7580.publit.ui.TourTarget
import io.github.elija7580.publit.ui.tourTarget
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import java.time.Instant

/**
 * What Home's rows open. PublitApp routes each one (its screens, and the Map and Trips tabs).
 */
class HomeActions(
    val onOpenMap: () -> Unit,
    /** A route from here to a place, now (a stop's arrow). */
    val onRoute: (name: String, at: LatLon) -> Unit,
    val onOpenStop: (id: String, name: String, exact: Boolean) -> Unit,
    val onOpenDeparture: (StopTime, StopGroup) -> Unit,
)

/** A stop's departures and alerts as its card shows them. */
private data class StopBoard(
    val departures: List<StopTime> = emptyList(),
    val alerts: List<Alert> = emptyList(),
    val error: String? = null,
    val loaded: Boolean = false,
)

/**
 * Home: Alerts for saved stops, the saved stops (one page each, with their departures, the dots below them), and Nearby
 * (the stops within 500 m, or the location prompt). Departures refresh every 30 seconds while Home is in front; a failed
 * board says so and offers Try again.
 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(vm: NearbyViewModel, client: TransitousClient, favorites: FavoritesStore, actions: HomeActions) {
    val state by vm.state.collectAsStateWithLifecycle()
    val fav by favorites.state.collectAsStateWithLifecycle()
    val now by produceState(Instant.now()) { while (true) { value = Instant.now(); delay(15_000) } }
    val permission = rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions()) { vm.permissionResult() }

    // Position and the nearby board run only while Home is in front.
    LifecycleResumeEffect(Unit) {
        vm.setActive(true)
        onPauseOrDispose { vm.setActive(false) }
    }

    // A signed-in rider's favourite stops (the map's star) join the phone's list, so Home shows them too.
    LaunchedEffect(Unit) {
        if (io.github.elija7580.publit.data.SherlaneAuth.state.value is io.github.elija7580.publit.data.AuthState.SignedIn) {
            try {
                io.github.elija7580.publit.sherlane.GuestFavourites.addFromAccount(favorites,
                    io.github.elija7580.publit.sherlane.SherlaneFavourites.list())
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                android.util.Log.w("HomeScreen", "account favourites not read: ${e.javaClass.simpleName}")
            }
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
    val facts = HomeFacts(savedAlerts = stopNotices.isNotEmpty(), savedStops = fav.stops.size)
    val savedPager = rememberPagerState(pageCount = { fav.stops.size })
    val requestLocation = { permission.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        PullToRefreshBox(isRefreshing = false, onRefresh = vm::refresh, modifier = Modifier.fillMaxSize()) {
            LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp),
                contentPadding = PaddingValues(bottom = 24.dp)) {
                HomeRules.sections(facts).forEach { section ->
                    when (section) {
                        HomeSection.SAVED_ALERTS -> {
                            item("alertsTitle") { SectionTitle(L10n.t("Alerts")) }
                            items(stopNotices, key = { "alerts-${it.operatorGlobalId}" }) { group -> AgencyAlertsCard(group) }
                        }
                        HomeSection.SAVED_STOPS -> {
                            item("savedTitle") { SectionTitle(L10n.t("Saved stops")) }
                            item("savedPager") {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    HorizontalPager(state = savedPager, modifier = Modifier.fillMaxWidth(),
                                        key = { page -> fav.stops.getOrNull(page)?.id ?: page }) { page ->
                                        fav.stops.getOrNull(page)?.let { p -> SavedStopCard(client, p, favorites, now, actions) }
                                    }
                                    PageDots(count = fav.stops.size, current = savedPager.currentPage)
                                }
                            }
                        }
                        HomeSection.NEARBY -> {
                            item("nearbyTitle") { SectionTitle(L10n.t("Nearby")) }
                            nearbyItems(this, vm, state, nearby, now, actions, noSavedStops = fav.stops.isEmpty(), requestLocation = requestLocation)
                        }
                    }
                }
            }
        }
    }
}

/** The dots under the saved stops: one per stop, the one in front in ink. Nothing for a single stop. */
@Composable
private fun PageDots(count: Int, current: Int) {
    if (count < 2) return
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
        repeat(count) { i ->
            Box(Modifier.padding(horizontal = 3.dp).size(7.dp).background(if (i == current) ink.ink else ink.muted, CircleShape))
        }
    }
}

/**
 * A saved stop with its own departures, refreshed every 30 seconds while Home is in front. A card that is not in front
 * stops refreshing (the page's lifecycle).
 */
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
                        // The board's alerts travel on each departure's place (as on the stop screen).
                        alerts = Alerts.relevant(reply.place?.alertsList.orEmpty() + reply.stopTimes.flatMap { it.place.alertsList }, at),
                        loaded = true,
                    )
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    board.copy(error = ApiMessages.of(e), loaded = true)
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

/**
 * Nearby: the location prompt while location is not on, then the stops within 500 m (at most three, not the saved ones),
 * or the state that says why there are none.
 */
private fun nearbyItems(scope: LazyListScope, vm: NearbyViewModel, state: NearbyState, nearby: List<StopGroup>, now: Instant,
                        actions: HomeActions, noSavedStops: Boolean, requestLocation: () -> Unit) {
    with(scope) {
        if (state.access == LocationAccess.NOT_ASKED || !state.servicesOn) item("nearbyLocation") {
            LocationPrompt(state, requestLocation)
        }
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

/** The location card of Nearby: asks for location, or says it is off and opens the settings. */
@Composable
private fun LocationPrompt(state: NearbyState, requestLocation: () -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (state.access == LocationAccess.NOT_ASKED) {
                Text(L10n.t("Turn on location to see stops near you."), color = ink.muted, fontSize = 14.sp)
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

/** One agency's notices at the saved stops: a collapsible card, open by default, each notice with its words and its AI note. */
@Composable
private fun AgencyAlertsCard(group: StopNoticeGroup) {
    val ink = LocalInk.current
    // Closed it is one line (the agency and how many notices); open, each notice's title, and its text on a touch.
    var open by remember(group.operatorGlobalId) { mutableStateOf(false) }
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column {
            Row(Modifier.fillMaxWidth().clickable { open = !open }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Warning, null, Modifier.size(20.dp), tint = ink.delay)
                Spacer(Modifier.width(10.dp))
                Text(group.operatorName + " · " + group.notices.size, fontWeight = FontWeight.SemiBold,
                    maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, Modifier.size(20.dp), tint = ink.muted)
            }
            if (open) group.notices.forEach { notice ->
                var text by remember(notice) { mutableStateOf(false) }
                HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                Column(Modifier.fillMaxWidth().clickable(enabled = notice.description.isNotEmpty()) { text = !text }
                    .padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(notice.header.ifEmpty { notice.description }, color = ink.delay, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                        maxLines = if (text) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis)
                    if (text && notice.header.isNotEmpty() && notice.description.isNotEmpty()) Text(notice.description, color = ink.muted, fontSize = 13.sp)
                    if (notice.ai) Text(L10n.t("Read by AI, may be wrong."), color = ink.muted, fontSize = 12.sp)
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
