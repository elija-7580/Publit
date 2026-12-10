// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Alert
import io.github.elija7580.publit.data.Alerts
import io.github.elija7580.publit.data.NoticeGroup
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import java.time.Instant

/** What Home knows about one saved (flagged) stop: its next departures and its alerts and notices (UI rework, owner 10.12.2026). */
class FlaggedStop(
    val place: SavedPlace,
    val departures: List<StopTime>,
    val alerts: List<Alert>,
    val notices: List<NoticeGroup>,
    /** Set when the board could not be read: said on the card, never shown as "no departures". */
    val boardError: String?,
    /** Set when the notices could not be read: said in the alerts card. */
    val noticesError: String?,
) {
    val stopId: String get() = place.stopId ?: place.id
    /** The stop as the rest of Home knows a stop (to open a trip from one of its departures). */
    val group: StopGroup get() = StopGroup(stopId, place.name, place.coordinate, listOf(stopId), departures, null)
}

/**
 * Loads the saved stops' boards and notices while the screen is in front (every minute, as the board's refresh). A stop that fails
 * keeps its error, not an older answer. Stops removed from Saved leave the list at once.
 */
@Composable
fun rememberFlaggedStops(client: TransitousClient, stops: List<SavedPlace>): List<FlaggedStop> {
    var loaded by remember { mutableStateOf(emptyList<FlaggedStop>()) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val key = stops.map { it.id + "|" + (it.stopId ?: "") + "|" + (it.exact == true) }
    LaunchedEffect(key) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                loaded = stops.map { p ->
                    val id = p.stopId ?: p.id
                    var departures = emptyList<StopTime>()
                    var alerts = emptyList<Alert>()
                    var boardError: String? = null
                    try {
                        val res = client.departures(id, 8, if (p.exact == true) null else 150)
                        departures = StopTime.upcoming(res.stopTimes)
                        alerts = Alerts.relevant(res.place?.alertsList.orEmpty() + res.stopTimes.flatMap { it.place.alertsList })
                    } catch (e: CancellationException) { throw e } catch (e: Exception) { boardError = e.message ?: e.javaClass.simpleName }
                    var notices = emptyList<NoticeGroup>()
                    var noticesError: String? = null
                    try { notices = client.stopNotices(id) } catch (e: CancellationException) { throw e } catch (e: Exception) {
                        noticesError = e.message ?: L10n.t("Couldn't load the notices for this stop.")
                    }
                    FlaggedStop(p, departures, alerts, notices, boardError, noticesError)
                }
                delay(60_000)
            }
        }
    }
    return loaded.filter { f -> stops.any { it.id == f.place.id } }
}

/** Home, first block: the alerts and notices of the saved stops, one card per stop that has any. Nothing when there are none. */
@Composable
fun FlaggedAlerts(flagged: List<FlaggedStop>) {
    val ink = LocalInk.current
    val withNews = flagged.filter { it.alerts.isNotEmpty() || it.notices.isNotEmpty() || it.noticesError != null }
    if (withNews.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        withNews.forEach { f ->
            Text(f.place.name, color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 28.dp, top = 4.dp))
            // Reload is the screen's own refresh (every minute); the card's Try again has nothing more to ask here.
            StopNoticesCard(f.alerts, f.notices, emptyList(), f.noticesError) { }
        }
    }
}

/** Home, second block: the saved stops with their next departures. [onRemove] takes the stop out of Saved. */
@Composable
fun FlaggedBoards(flagged: List<FlaggedStop>, now: Instant, onOpenStop: (SavedPlace) -> Unit,
                  onOpenTrip: (StopTime, StopGroup) -> Unit, onRemove: (SavedPlace) -> Unit) {
    if (flagged.isEmpty()) return
    val ink = LocalInk.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        flagged.forEach { f ->
            InkCard {
                var menu by remember { mutableStateOf(false) }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f).clickable { onOpenStop(f.place) }) { StationHeader(f.group, nearest = false) }
                    Box {
                        IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, L10n.t("More")) }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(text = { Text(L10n.t("Remove"), color = ink.danger) }, onClick = { menu = false; onRemove(f.place) })
                        }
                    }
                }
                when {
                    f.boardError != null && f.departures.isEmpty() -> Text(f.boardError, color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
                    f.departures.isEmpty() -> Text(L10n.t("No departures soon"), color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
                }
                f.departures.take(3).forEach { st ->
                    HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                    DepartureRow(st, now) { onOpenTrip(st, f.group) }
                }
                HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                Text(L10n.t("All departures"), fontWeight = FontWeight.Medium, fontSize = 15.sp,
                    modifier = Modifier.fillMaxWidth().clickable { onOpenStop(f.place) }.padding(16.dp))
            }
        }
    }
}
