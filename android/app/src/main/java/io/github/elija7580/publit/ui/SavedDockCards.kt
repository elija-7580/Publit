// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.util.Log
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsBike
import androidx.compose.material.icons.filled.ElectricScooter
import androidx.compose.material.icons.filled.LocationOff
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.DockCards
import io.github.elija7580.publit.data.DockHistoryDto
import io.github.elija7580.publit.data.DockKeys
import io.github.elija7580.publit.data.DockLiveDto
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.RentalsResponse
import io.github.elija7580.publit.data.SavedDock
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant

private const val TAG = "SavedDocks"

/** What one dock card shows for its latest load. */
private sealed interface DockLoad {
    data object Loading : DockLoad
    /** The map no longer has the dock (its key is `Gone`, or its history is 404). */
    data object Gone : DockLoad
    data class Failed(val message: String) : DockLoad
    data class Loaded(val live: DockLiveDto, val history: DockHistoryDto?) : DockLoad
}

/**
 * The saved bike and scooter docks on Nearby (the MAUI app's dock cards, 10.12.2026): one card each, in the order they were
 * saved. Each card loads on its own: its live count every minute while on screen, its history once (the bars' "now" moves
 * with the clock, not with a new read).
 */
@Composable
fun SavedDockCards(client: TransitousClient, favorites: FavoritesStore) {
    val docks = favorites.state.collectAsStateWithLifecycle().value.docks
    if (docks.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        docks.forEach { dock -> androidx.compose.runtime.key(dock.key) { SavedDockCard(client, dock, onRemove = { favorites.removeDock(dock.key) }) } }
    }
}

@Composable
private fun SavedDockCard(client: TransitousClient, dock: SavedDock, onRemove: () -> Unit) {
    val ink = LocalInk.current
    var load by remember { mutableStateOf<DockLoad>(DockLoad.Loading) }
    var attempt by remember { mutableIntStateOf(0) }
    var now by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(dock.key, attempt) {
        load = DockLoad.Loading
        var history: DockHistoryDto? = null
        while (true) {
            now = Instant.now()
            try {
                val live = DockCards.liveFor(client.dockLive(listOf(dock.key)), dock.key)
                if (DockCards.isGone(live) || live == null) { load = DockLoad.Gone; return@LaunchedEffect }
                if (history == null) {
                    val id = live.id ?: run { load = DockLoad.Gone; return@LaunchedEffect }
                    history = client.dockHistory(id) ?: run { load = DockLoad.Gone; return@LaunchedEffect }
                }
                load = DockLoad.Loaded(live, history)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Said on the card with Try again; the earlier count is not kept in its place.
                Log.w(TAG, "dock not loaded: ${e.javaClass.simpleName}")
                load = DockLoad.Failed(TransitousClient.message(e, L10n.t("Couldn't load this dock.")))
                return@LaunchedEffect
            }
            delay(60_000)
        }
    }
    InkCard {
        Column(Modifier.padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val formFactor = (load as? DockLoad.Loaded)?.live?.formFactor ?: dock.formFactor
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(if (DockCards.isScooter(formFactor)) Icons.Filled.ElectricScooter else Icons.AutoMirrored.Filled.DirectionsBike, null,
                    Modifier.size(20.dp), tint = ink.muted)
                Spacer(Modifier.width(10.dp))
                Text(dock.name, fontWeight = FontWeight.SemiBold, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                // The star takes the dock off Nearby, as on the map's card.
                IconButton(onClick = onRemove) { Icon(Icons.Filled.Star, L10n.t("Remove"), tint = ink.ink) }
            }
            Column(Modifier.padding(end = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                when (val l = load) {
                    DockLoad.Loading -> LogoLoader(size = 32.dp)
                    DockLoad.Gone -> EmptyState(L10n.t("This dock is no longer on the map."), Icons.Filled.LocationOff) {
                        SoftButton(L10n.t("Remove"), onClick = onRemove)
                    }
                    is DockLoad.Failed -> EmptyState(L10n.t("Couldn't load this dock."), Icons.Filled.Warning, l.message.takeIf { it != L10n.t("Couldn't load this dock.") }) {
                        SoftButton(L10n.t("Try again"), onClick = { attempt++ })
                    }
                    is DockLoad.Loaded -> DockFacts(l.live, l.history, dock, now)
                }
            }
        }
    }
}

@Composable
private fun DockFacts(live: DockLiveDto, history: DockHistoryDto?, dock: SavedDock, now: Instant) {
    val ink = LocalInk.current
    Row(verticalAlignment = Alignment.Bottom) {
        Text(DockCards.liveLine(live, dock.formFactor), fontWeight = FontWeight.Bold, fontSize = 20.sp)
        DockCards.updatedLine(live)?.let { Text("  ·  $it", color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(bottom = 3.dp)) }
    }
    if (history == null) return
    val bars = DockCards.bars(history, live.capacity, now)
    if (bars != null) {
        val title = DockCards.barsTitle(bars, history)
        Text(title, color = ink.muted, fontSize = 13.sp)
        HourBars(bars.fractions, bars.nowHour, description = title + ". " + L10n.t("Now") + ": " + bars.nowHour + "h")
        DockCards.fact(history)?.let { Text(it, fontSize = 14.sp) }
    } else {
        DockCards.note(history, live.capacity, now)?.let { Text(it, color = ink.muted, fontSize = 14.sp) }
    }
}

/**
 * The star on the station map's dock card (10.12.2026): saves the dock on this phone for its card on Nearby, or takes it
 * off. The map's box list does not carry the dock's durable key, so it is looked up when saving; a failed lookup saves
 * nothing and says so under the star.
 */
@Composable
fun DockStar(client: TransitousClient, favorites: FavoritesStore, station: RentalsResponse.Station) {
    val ink = LocalInk.current
    val docks = favorites.state.collectAsStateWithLifecycle().value.docks
    val at = LatLon(station.lat, station.lon)
    val saved = DockKeys.savedFor(docks, station.id, at)
    val scope = rememberCoroutineScope()
    var busy by remember(station.id) { mutableStateOf(false) }
    var error by remember(station.id) { mutableStateOf<String?>(null) }
    Column(horizontalAlignment = Alignment.End) {
        IconButton(enabled = !busy, onClick = {
            if (saved != null) { favorites.removeDock(saved.key); return@IconButton }
            // At most 10 saved stops, docks included (owner, 10.12.2026): the 11th says so and is not added.
            if (!favorites.canAddStop()) { error = L10n.f("You can save up to %lld stops. Remove one first.", io.github.elija7580.publit.data.FavoritesStore.MAX_SAVED_STOPS); return@IconButton }
            busy = true; error = null
            scope.launch {
                try {
                    val key = client.dockKeyAt(station.id, station.name, at)
                    if (key == null) error = L10n.t("Couldn't save this dock. Try again.")
                    else if (!favorites.containsDock(key)) {
                        if (!favorites.canAddStop()) error = L10n.f("You can save up to %lld stops. Remove one first.", io.github.elija7580.publit.data.FavoritesStore.MAX_SAVED_STOPS)
                        else favorites.toggle(SavedDock(key, station.name, station.lat, station.lon, station.formFactors?.firstOrNull()))
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "dock not saved: ${e.javaClass.simpleName}")
                    error = L10n.t("Couldn't save this dock. Try again.")
                } finally {
                    busy = false
                }
            }
        }) {
            Icon(if (saved != null) Icons.Filled.Star else Icons.Filled.StarBorder,
                L10n.t(if (saved != null) "Remove saved dock" else "Save dock"), tint = ink.ink)
        }
        error?.let { Text(it, color = ink.danger, fontSize = 12.sp) }
    }
}
