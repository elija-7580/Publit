package io.github.elija7580.publit.ui

import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.ui.platform.testTag
import androidx.compose.runtime.getValue
import androidx.compose.runtime.collectAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.DirectionsBoat
import androidx.compose.material.icons.filled.DirectionsBus
import androidx.compose.material.icons.automirrored.filled.DirectionsBike
import androidx.compose.material.icons.filled.DirectionsCar
import androidx.compose.material.icons.filled.DirectionsTransit
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.DirectionsRailway
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material.icons.filled.Train
import androidx.compose.material.icons.filled.Terrain
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.CalendarToday
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.LineColors
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.ModeStyle
import io.github.elija7580.publit.data.ModeSymbol
import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.Reach
import java.time.Instant

fun hexColor(hex: String): Color = Color(("FF" + hex).toLong(16).toInt())

/** Icon per mode (not per filter group: walking showed a train, a flight a mountain). */
fun modeIcon(mode: String): ImageVector = symbolIcon(ModeStyle.symbol(mode))

fun symbolIcon(symbol: ModeSymbol): ImageVector = when (symbol) {
    ModeSymbol.WALK -> Icons.AutoMirrored.Filled.DirectionsWalk
    ModeSymbol.BIKE -> Icons.AutoMirrored.Filled.DirectionsBike
    ModeSymbol.CAR -> Icons.Filled.DirectionsCar
    ModeSymbol.BUS -> Icons.Filled.DirectionsBus
    ModeSymbol.TRAM -> Icons.Filled.Tram
    ModeSymbol.SUBWAY -> SubwayTunnel
    ModeSymbol.SUBURBAN -> Icons.Filled.DirectionsRailway
    ModeSymbol.FERRY -> Icons.Filled.DirectionsBoat
    ModeSymbol.AIRPLANE -> Icons.Filled.Flight
    ModeSymbol.CABLE_CAR -> Icons.Filled.Terrain
    ModeSymbol.TRAIN -> Icons.Filled.Train
    ModeSymbol.OTHER -> Icons.Filled.DirectionsTransit
}

@Composable
fun LineBadge(stopTime: io.github.elija7580.publit.data.RouteStyled, compact: Boolean = false) {
    val ink = LocalInk.current
    val colors = stopTime.lineColors
    val bg = hexColor(colors.background)
    val edge = if (LineColors.blendsIn(colors.background, ink.dark)) ink.ink.copy(alpha = 0.45f) else ink.ink.copy(alpha = 0.12f)
    Row(
        Modifier.defaultMinSize(minWidth = if (compact) 0.dp else 44.dp).clip(RoundedCornerShape(6.dp)).background(bg)
            .border(BorderStroke(1.dp, edge), RoundedCornerShape(6.dp))
            .padding(horizontal = if (compact) 7.dp else 8.dp, vertical = if (compact) 3.dp else 4.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(if (compact) 3.dp else 4.dp),
    ) {
        Icon(modeIcon(stopTime.mode), null, Modifier.size(if (compact) 14.dp else 16.dp), tint = hexColor(colors.text))
        Text(stopTime.lineName, color = hexColor(colors.text), fontWeight = FontWeight.Bold, fontSize = if (compact) 13.sp else 15.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The destination of a departure, the first thing you look for: no "Towards", one line, "…" at the end (iOS `DepartureRow`). */
@Composable
fun DirectionLabel(stopTime: StopTime, modifier: Modifier = Modifier, maxLines: Int = 1) {
    val ink = LocalInk.current
    val dir = stopTime.shownDirection
    when {
        dir != null -> Text(dir, modifier, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, maxLines = maxLines, overflow = TextOverflow.Ellipsis)
        stopTime.isCircular -> Text(L10n.t("Circle line"), modifier, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, maxLines = 1)
        else -> Text(L10n.t("Direction unavailable"), modifier, color = ink.muted, fontSize = 17.sp, maxLines = 1)
    }
}

/** Clock time next to a departure: the timetable time when late (the delay is shown after it), else the live time. */
fun shownClockTime(st: StopTime): Instant =
    if (st.delayMinutes > 0 && !st.isCancelled) st.scheduledDepartureTime ?: st.departureTime else st.departureTime

/** "ICE 123 · Pl. 51 · 11:22" (service, platform, timetable time); the delay or "Cancelled" follows in colour. */
fun departureDetailText(st: StopTime): String {
    val parts = mutableListOf<String>()
    st.serviceDetail?.let { parts += it }
    st.place.track?.trim()?.takeIf { it.isNotEmpty() }?.let { parts += io.github.elija7580.publit.data.PlatformWord.short(it, st.mode) }
    parts += Fmt.time(shownClockTime(st), st.place.tz)
    st.nextStopName?.let { parts += L10n.f("Next: %@", it) }
    return parts.joinToString(" · ")
}

/**
 * The figure on the right: the minutes (orange when late), "now", or the clock time from an hour on. Live or
 * timetable is a small symbol in front of it (green waves / grey calendar), never a word on every row.
 */
@Composable
fun DepartureTime(st: StopTime, now: Instant, offline: Boolean = false) {
    val ink = LocalInk.current
    val minutes = Math.ceil((st.departureTime.epochSecond - now.epochSecond) / 60.0).toInt()
    val color = if (st.delayMinutes > 0) ink.delay else ink.ink
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        if (st.isCancelled) {
            Text(Fmt.time(st.departureTime, st.place.tz), color = ink.danger, fontWeight = FontWeight.Bold, fontSize = 20.sp, maxLines = 1,
                style = MaterialTheme.typography.titleMedium.copy(textDecoration = androidx.compose.ui.text.style.TextDecoration.LineThrough))
        } else {
            val live = st.realTime && !offline
            Icon(if (live) Icons.Filled.Sensors else Icons.Filled.CalendarToday, L10n.t(if (live) "Live" else "Timetable"),
                Modifier.size(14.dp).padding(bottom = 1.dp).align(Alignment.CenterVertically), tint = if (live) ink.live else ink.muted)
            when {
                minutes <= 0 -> Text(L10n.t("now"), fontWeight = FontWeight.Bold, fontSize = 22.sp, color = color, maxLines = 1)
                minutes < 60 -> {
                    Text(minutes.toString(), fontWeight = FontWeight.Bold, fontSize = 22.sp, color = color, maxLines = 1,
                        style = androidx.compose.ui.text.TextStyle(fontFeatureSettings = "tnum"))
                    Text(L10n.t("min"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1, modifier = Modifier.padding(bottom = 3.dp))
                }
                else -> Text(Fmt.time(st.departureTime, st.place.tz), fontWeight = FontWeight.Bold, fontSize = 20.sp, color = color, maxLines = 1)
            }
        }
    }
}

/**
 * Ink & Dot board row, two lines (iOS `DepartureRow`): line badge and destination, the minutes on the right;
 * "Pl. 51 · 11:22 · +2 min" in one grey line underneath. Notes only when there is one.
 */
@Composable
fun DepartureRow(st: StopTime, now: Instant, onClick: (() -> Unit)? = null) {
    val ink = LocalInk.current
    Row((if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                LineBadge(st)
                DirectionLabel(st, Modifier.weight(1f, fill = false))
            }
            Row {
                Text(departureDetailText(st), color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false))
                when {
                    st.isCancelled -> Text(" · " + L10n.t("Cancelled"), color = ink.danger, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, maxLines = 1)
                    st.delayMinutes > 0 -> Text(" · " + L10n.f("+%lld min", st.delayMinutes), color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, maxLines = 1)
                }
            }
            if (st.isReplacementBus) Text(L10n.t("Rail replacement bus"), color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
            st.serviceAlerts.firstOrNull()?.let {
                Row(verticalAlignment = Alignment.Top) {
                    Icon(Icons.Filled.Warning, null, Modifier.size(14.dp).padding(top = 2.dp), tint = ink.delay)
                    Text(" " + it.headerText, color = ink.delay, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        Spacer(Modifier.width(12.dp))
        DepartureTime(st, now)
    }
}

@Composable
fun StationHeader(group: StopGroup, nearest: Boolean, title: String? = null) {
    val ink = LocalInk.current
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            // The name as shown, e.g. without the town every stop around shares (wish 74).
            Text(title ?: group.name, fontWeight = FontWeight.Bold, fontSize = 20.sp, modifier = Modifier.weight(1f), maxLines = 2)
            group.distance?.let { d ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    if (nearest) Box(Modifier.size(7.dp).clip(CircleShape).background(Signature))
                    Text(Fmt.distance(d), color = ink.muted, fontWeight = FontWeight.Medium, fontSize = 15.sp)
                    if (d >= Reach.WALK_HINT_DISTANCE) {
                        Icon(Icons.AutoMirrored.Filled.DirectionsWalk, null, Modifier.size(15.dp), tint = ink.muted)
                        Text(L10n.f("%lld min", Reach.walkMinutes(d)), color = ink.muted, fontWeight = FontWeight.Medium, fontSize = 15.sp)
                    }
                }
            }
        }
        if (group.isPole && group.directions.isNotEmpty()) {
            Text("→ " + group.directions.joinToString(" · "), color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
fun ModeChips(available: List<ModeGroup>, selected: Set<ModeGroup>, active: Boolean, onMap: Boolean = false,
              soonestFirst: Boolean? = null, onSoonest: () -> Unit = {},
              withinMinutes: Int? = null, onWithin: (Int) -> Unit = {}, onToggle: (ModeGroup) -> Unit) {
    androidx.compose.foundation.lazy.LazyRow(
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 16.dp, vertical = if (onMap) 6.dp else 0.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        items(available.size) { i ->
            val g = available[i]
            InkChip(g.title, selected = active && g in selected, onMap = onMap, icon = symbolIcon(g.symbol)) { onToggle(g) }
        }
        // Nearby (#430): "Next departure first", set apart by a hairline so it does not read as one more mode.
        if (soonestFirst != null) item("soonest") {
            Row(verticalAlignment = Alignment.CenterVertically) {
                androidx.compose.foundation.layout.Box(Modifier.padding(end = 8.dp)
                    .size(width = 1.dp, height = 20.dp)
                    .background(LocalInk.current.muted.copy(alpha = 0.3f)))
                InkChip(L10n.t("Next departure first"), selected = soonestFirst, onMap = onMap,
                    icon = Icons.Filled.Schedule,
                    modifier = Modifier.testTag("nearbySoonestChip")) { onSoonest() }
            }
        }
        // Nearby: only stops with a departure by then; a tap on the chosen one switches it off.
        if (withinMinutes != null) items(io.github.elija7580.publit.data.NearbyPrefs.WITHIN_CHOICES.size) { i ->
            val minutes = io.github.elija7580.publit.data.NearbyPrefs.WITHIN_CHOICES[i]
            InkChip(L10n.f("Next %lld min", minutes), selected = withinMinutes == minutes, onMap = onMap,
                modifier = Modifier.testTag("nearbyWithinChip-$minutes")) { onWithin(minutes) }
        }
    }
}

/** A row of text choices above a list ("All · A · B · 1 · 2"), one chosen; the chip building block for anything that
 *  is not a mode (ModeChips). [Choice.description] is what TalkBack reads, e.g. "Platform A" for "A". */
@Composable
fun <T> TextChips(choices: List<Choice<T>>, selected: T, onSelect: (T) -> Unit) {
    androidx.compose.foundation.lazy.LazyRow(
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(choices.size) { i ->
            val c = choices[i]
            InkChip(c.title, selected = c.value == selected,
                modifier = c.description?.let { d -> Modifier.semantics { contentDescription = d } } ?: Modifier) { onSelect(c.value) }
        }
    }
}

data class Choice<T>(val value: T, val title: String, val description: String? = null)

/** "Offline. Showing data from 14:05." while screens show a disk copy, or that the times come from a downloaded
 *  timetable (OfflineNote on iOS). */
@Composable
fun OfflineNote(client: io.github.elija7580.publit.data.TransitousClient) {
    val from by client.offlineFrom.collectAsState()
    val area by client.offlineArea.collectAsState()
    val text = area?.let { L10n.f("Offline. Times from the downloaded timetable (%@), without delays.", it.title()) }
        ?: from?.let { L10n.f("Offline. Showing data from %@.", io.github.elija7580.publit.core.Fmt.time(Instant.ofEpochMilli(it))) } ?: return
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.WifiOff, null, Modifier.size(14.dp), tint = LocalInk.current.muted)
        Text(" $text",
            color = LocalInk.current.muted, fontSize = 13.sp)
    }
}

/** A place's name for the screen: MOTIS calls coordinate endpoints "START" and "END" (iOS `ItineraryDetailView.placeName`). */
fun shownPlaceName(name: String): String = when (name) {
    "START" -> L10n.t("Start")
    "END" -> L10n.t("Destination")
    else -> name
}
