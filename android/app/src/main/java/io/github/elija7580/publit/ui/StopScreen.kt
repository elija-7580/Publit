package io.github.elija7580.publit.ui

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
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.material.icons.filled.Share
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Alerts
import io.github.elija7580.publit.data.LineAtStop
import io.github.elija7580.publit.data.LineGrouping
import io.github.elija7580.publit.data.ModeFilter
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.PlatformChoice
import io.github.elija7580.publit.data.PlatformGroup
import io.github.elija7580.publit.data.PlatformGrouping
import io.github.elija7580.publit.data.PlatformGrouping.Mode
import io.github.elija7580.publit.data.PlatformWord
import io.github.elija7580.publit.data.StopGrouping
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import java.time.Instant

/** A station's departures, as StopDeparturesView on iOS: refreshed every 30 s while visible. */
@Composable
fun StopScreen(client: TransitousClient, favorites: io.github.elija7580.publit.data.FavoritesStore, stopId: String, name: String, exact: Boolean, onBack: () -> Unit,
               onRoute: (Endpoint.At, Boolean) -> Unit, onOpenTrip: (StopTime) -> Unit = {}, onOpenLine: ((io.github.elija7580.publit.data.SavedLine) -> Unit)? = null) {
    val ink = LocalInk.current
    var departures by remember { mutableStateOf<List<StopTime>>(emptyList()) }
    var alerts by remember { mutableStateOf(emptyList<io.github.elija7580.publit.data.Alert>()) }
    var error by remember { mutableStateOf<String?>(null) }
    var loaded by remember { mutableStateOf(false) }
    var at by remember { mutableStateOf<io.github.elija7580.publit.core.LatLon?>(null) }
    var filter by remember { mutableStateOf(ModeFilter()) }
    var available by remember { mutableStateOf(emptyList<ModeGroup>()) }
    var showPlan by rememberSaveable { mutableStateOf(false) }
    val now by produceState(Instant.now()) { while (true) { value = Instant.now(); delay(15_000) } }
    val lifecycle = LocalLifecycleOwner.current.lifecycle

    LaunchedEffect(stopId, filter) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                try {
                    val res = client.departures(stopId, 60, if (exact) null else 150, filter.apiValue, overlay = false)
                    // A street stop already has an exact query. A station may have neighbours in its radius.
                    val own = if (exact) res.stopTimes else StopGrouping.sameStation(res.stopTimes, stopId, name)
                    // Shown at once, then once more when slow extra live sources answered.
                    io.github.elija7580.publit.live.LiveOverlay.applyStopTimesInStages(own) { list ->
                        departures = StopTime.upcoming(list)
                        if (at == null) at = (res.place ?: list.firstOrNull()?.place)?.coordinate
                        if (!filter.isActive) available = ModeGroup.present(list.map { it.mode })
                        alerts = Alerts.relevant(res.place?.alertsList.orEmpty() + list.flatMap { it.place.alertsList })
                        error = null
                        loaded = true
                    }
                } catch (e: CancellationException) { throw e } catch (e: Exception) {
                    error = e.message ?: e.javaClass.simpleName
                }
                loaded = true
                delay(30_000)
            }
        }
    }

    val shown = departures.filter { filter.allows(it.mode) }
    // One platform or bay at a time (wish #57, Publit#348; iOS PlatformChipsSection): not for a single street stop.
    val groups = remember(shown, exact) { if (exact) emptyList() else PlatformGrouping.groups(shown) }
    val appContext = androidx.compose.ui.platform.LocalContext.current.applicationContext
    val prefs = remember(appContext) { appContext.getSharedPreferences("publit", android.content.Context.MODE_PRIVATE) }
    val choice = remember(prefs) { PlatformChoice(prefs) }
    val platformMap = prefs.getBoolean(PlatformGrouping.MAP_KEY, true)
    val byPlatform = prefs.getBoolean(PlatformGrouping.BY_PLATFORM_KEY, false)
    var mode by rememberSaveable(stopId, exact) { mutableStateOf(PlatformGrouping.initial(byPlatform, exact)) }
    LaunchedEffect(byPlatform) { if (!byPlatform && mode == Mode.PLATFORMS) mode = Mode.DEPARTURES }
    var platform by remember(stopId, exact) { mutableStateOf(if (exact) null else choice.get(stopId)) }
    // A remembered platform with nothing leaving now means "All" until it runs again.
    val current = groups.firstOrNull { it.id == platform }
    fun select(id: String?) {
        val next = id?.takeUnless { it == current?.id }
        platform = next
        choice.set(next, stopId)
    }
    val listed = remember(shown, current?.id, mode) { PlatformGrouping.forBoard(shown, current?.id, mode) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 4.dp)) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(name, fontWeight = FontWeight.Bold, fontSize = 22.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            val ctx = androidx.compose.ui.platform.LocalContext.current
            if (listed.isNotEmpty()) IconButton(onClick = {
                val title = current?.takeUnless { mode == Mode.LINES }?.let { "$name · ${it.title}" } ?: name
                val text = title + "\n" + listed.take(8).joinToString("\n") { d -> Fmt.time(shownClockTime(d), d.place.tz) + "  " + d.lineName + (d.shownDirection?.let { " → $it" } ?: "") +
                    (if (d.delayMinutes > 0) "  +${d.delayMinutes}" else "") } +
                    (at?.let { c -> "\n" + io.github.elija7580.publit.data.ShareLinks.stop(stopId, name, c) } ?: "")
                ctx.startActivity(android.content.Intent.createChooser(android.content.Intent(android.content.Intent.ACTION_SEND).setType("text/plain").putExtra(android.content.Intent.EXTRA_TEXT, text), L10n.t("Share departures")))
            }) { Icon(Icons.Filled.Share, L10n.t("Share departures")) }
            val saved by favorites.state.collectAsStateWithLifecycle()
            at?.let { c ->
                val place = io.github.elija7580.publit.data.SavedPlace(stopId, name, null, c.lat, c.lon, stopId, exact = if (exact) true else null)
                val isSaved = saved.contains(place)
                IconButton(onClick = { favorites.toggle(place) }) {
                    ConfirmIcon(isSaved, Icons.Filled.Star, Icons.Filled.StarBorder, L10n.t("Save"))
                }
            }
        }
        LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(10.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
            // The map at the top, as on Nearby, a trip, a line and a route (iOS StopDeparturesView + MapHero).
            at?.let { c -> item("map") {
                // A station with several platforms: each as a named key ("A", "3"), the chosen one bigger.
                val pins = platformMap && groups.size > 1
                val content = remember(c, ink.dark, groups, current?.id, pins) {
                    MapContent(dots = if (pins) groups.map { g ->
                        val on = g.id == current?.id
                        val stroke = g.lines.firstOrNull()?.let { lineStroke(it, ink.dark) } ?: ink.ink
                        MapContent.Dot(g.coordinate, if (on) Signature else ink.surface, stroke, if (on) 18f else 13f, 3f, id = g.id,
                            label = g.pinText, labelSize = if (on) 13f else 11f, labelBold = true)
                    } else listOf(MapContent.Dot(c, ink.ink, Color.White, 9f, 2f, label = name)))
                }
                val camera = if (pins && current != null) MapCamera.Around(current.coordinate, 400.0)
                    else MapCamera.Around(c, if (pins) maxOf(400.0, groups.maxOf { c.distanceTo(it.coordinate) } * 2.4) else 600.0)
                MapHero(L10n.t("Map"), name) { m, _ ->
                    PublitMap(content, camera, m, name, onTap = if (pins) { id -> if (id != null) select(id) } else null)
                }
            } }
            at?.let { coordinate -> item("route") {
                val place = Endpoint.At(name, coordinate, stopId.takeIf { it.isNotBlank() })
                FlowRow(Modifier.fillMaxWidth().padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SoftButton(L10n.t("Route here")) { onRoute(place, true) }
                    SoftButton(L10n.t("Route from here")) { onRoute(place, false) }
                }
            } }
            item("offline") { OfflineNote(client) }
            io.github.elija7580.publit.data.CoverageGuide.notice(at)?.let { n -> item("coverage") { CoverageBanner(listOf(n)) } }
            if (alerts.isNotEmpty()) item("alerts") { AlertsCard(alerts) }
            item("mode") {
                val options = Mode.entries.filter { it != Mode.PLATFORMS || byPlatform }.map { it to L10n.t(it.label) }
                BevelSegmented(mode, options, Modifier.padding(horizontal = 12.dp)) { mode = it }
            }
            if (available.size > 1 || filter.isActive) item("chips") {
                ModeChips(available, filter.included, filter.isActive) { filter = filter.toggleOnly(it) }
            }
            // "All · A · B · 1 · 2": the board narrowed to one platform, remembered for this stop (not over the line summary).
            if (mode != Mode.LINES && groups.size > 1) item("platforms") {
                val choices = listOf(Choice<String?>(null, L10n.t("All"))) + groups.map { Choice<String?>(it.id, it.pinText, it.title) }
                TextChips(choices, current?.id) { select(it) }
                if (current != null) PlatformHeader(current, summary = true)
            }
            if (shown.isEmpty()) item("status") {
                Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    when {
                        error != null -> Text(error!!, color = ink.muted)
                        !loaded -> LogoLoader()
                        filter.isActive -> Text(L10n.t("No departures for these modes"), color = ink.muted)
                        else -> Text(L10n.t("No upcoming departures."), color = ink.muted)
                    }
                }
            }
            if (shown.isNotEmpty()) item("list") {
                Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
                    Column {
                        if (error != null) Text(L10n.t("Couldn't refresh. Times may be out of date."), color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(16.dp))
                        if (mode == Mode.PLATFORMS) {
                            val blocks = if (exact) PlatformGrouping.groups(shown) else PlatformGrouping.visible(groups, current?.id)
                            for (group in blocks) {
                                PlatformHeader(group)
                                group.departures.forEachIndexed { i, st ->
                                    if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                                    DepartureRow(st, now) { onOpenTrip(st) }
                                }
                            }
                        } else if (mode == Mode.LINES) {
                            LineGrouping.lines(shown).forEachIndexed { i, line ->
                                if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                                Box(Modifier.clickable { at?.let { c -> onOpenLine?.invoke(io.github.elija7580.publit.data.SavedLine.of(line.first, stopId, name, c)) } }) { LineRow(line, now) }
                            }
                        } else {
                            MovingRows(listed, { it.id }) { i, st ->
                                if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                                DepartureRow(st, now) { onOpenTrip(st) }
                            }
                        }
                    }
                }
            }
            // #443: platforms, lifts, escalators and stairs by floor, and the way between two platforms.
            if (!exact && at != null) item("stationPlan") { StationPlanRow { showPlan = true } }
            // Wish #60: something wrong at this stop (platforms, stairs)? Fix it in OpenStreetMap with your own account.
            at?.let { c -> item("osm") {
                val ctx = androidx.compose.ui.platform.LocalContext.current
                Column(Modifier.fillMaxWidth().padding(horizontal = 28.dp, vertical = 6.dp)) {
                    Text(L10n.t("Edit in OpenStreetMap"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp,
                        modifier = Modifier.clickable {
                            runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW,
                                android.net.Uri.parse(io.github.elija7580.publit.data.ShareLinks.osmEdit(c))).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)) }
                        }.padding(vertical = 6.dp))
                    Text(L10n.t("Wrong platforms, stairs or entrances? Fix them with your own OpenStreetMap account. It helps every map, Publit too."),
                        color = ink.muted, fontSize = 13.sp)
                }
            } }
        }
    }
    val planAt = at
    if (showPlan && planAt != null) StationPlanSheet(name, planAt) { showPlan = false }
}

/** PlatformHeaderRow and the line badges on the selected platform (PlatformSummaryRow). */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun PlatformHeader(group: PlatformGroup, summary: Boolean = false) {
    val ink = LocalInk.current
    Column(Modifier.fillMaxWidth().padding(horizontal = if (summary) 28.dp else 16.dp, vertical = 10.dp)
        .testTag(if (summary) "platformSummary" else "platformHeader")
        .semantics(mergeDescendants = true) { if (!summary) heading() },
        verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Text(group.title, fontWeight = FontWeight.Bold, fontSize = if (summary) 15.sp else 17.sp)
        if (summary) FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            for (line in group.lines.take(8)) LineBadge(line, compact = true)
            if (group.lines.size > 8) Text("+${group.lines.size - 8}", color = ink.muted, fontSize = 13.sp)
        }
        for (way in group.ways) Text(L10n.f("Next: %@", way.joinToString(" → ")), color = ink.muted, fontSize = 13.sp)
    }
}

/** One line: badge, then the next departures per direction ("now · 8 min · 14:35"). */
@Composable
private fun LineRow(line: LineAtStop, now: Instant) {
    val ink = LocalInk.current
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            LineBadge(line.first)
            line.first.serviceDetail?.let { Spacer(Modifier.width(8.dp)); Text(it, color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold) }
        }
        line.byDirection(3).take(3).forEach { (direction, deps) ->
            Row {
                Column(Modifier.weight(1f)) {
                    Text("→ " + (direction ?: L10n.t("Direction unavailable")), fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    deps.firstNotNullOfOrNull { it.nextStopName }?.let { next ->
                        val first = deps.first()
                        val track = first.place.track?.takeIf { it.isNotBlank() }?.let { PlatformWord.long(it, first.mode) }
                        Text(listOfNotNull(L10n.f("Next: %@", next), track).joinToString(" · "),
                            color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                Spacer(Modifier.width(8.dp))
                Text(times(deps, now), color = ink.muted, fontSize = 15.sp, maxLines = 1)
            }
        }
    }
}

private fun times(departures: List<StopTime>, now: Instant): String =
    departures.filter { !it.isCancelled }.joinToString(" · ") {
        val m = Math.ceil((it.departureTime.epochSecond - now.epochSecond) / 60.0).toInt()
        when {
            m <= 0 -> L10n.t("now")
            m < 60 -> L10n.f("%lld min", m)
            else -> Fmt.time(it.departureTime, it.place.tz)
        }
    }
