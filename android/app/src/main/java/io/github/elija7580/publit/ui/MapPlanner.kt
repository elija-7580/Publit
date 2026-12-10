// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.TimeMode

/** How much of the map the route sheet covers while it rests: the map frames the routes above it. */
internal val MAP_PLAN_SHEET_PEEK = 300.dp

/** The route drawn strong on the Map tab's map: the recommended one, otherwise the first in the list's order. */
internal fun mapPlanStrongRoute(state: PlanState): Itinerary? {
    val routes = state.sorted
    val recommended = state.badges.entries.firstOrNull { SmartRouting.Badge.RECOMMENDED in it.value }?.key
    return routes.firstOrNull { it.routeKey == recommended } ?: routes.firstOrNull()
}

/**
 * The planner on the Map tab (UI rework step 4, 2026-12-10; as the web map's planner and Apple Maps): the journey card
 * (From, the stops in between, To, swap, "Add stop", "Plan in sections"), the time and the options as a panel over the top of
 * the map, the same pieces as the Plan form; once routes are found it folds to one line ("Vienna → Graz", the time) that opens
 * it again. The routes are drawn on the map behind it ([routesMapContent], in the station map) and listed in a sheet at the
 * bottom (the Plan list's own rows); a route opens its detail, where it is saved as a trip. Back leaves the planner; the search
 * stays for the next time it opens. The place search (with Home, Work and the saved places) is the planner's own page.
 */
@Composable
internal fun MapPlanPanel(state: PlanState, vm: PlanViewModel, onPickFrom: () -> Unit, onPickTo: () -> Unit, onPickVia: (Int?) -> Unit,
                          onOptions: () -> Unit, onDay: () -> Unit, onSections: () -> Unit, onClose: () -> Unit) {
    val ink = LocalInk.current
    BackHandler(onBack = onClose)
    val results = state.to != null && state.searched
    // The form folds to one line once a search ran (the map and the routes get the room); a tap opens it again.
    var editing by rememberSaveable { mutableStateOf(!results) }
    LaunchedEffect(state.searched) { if (state.searched && state.to != null) editing = false }
    var sheetUp by rememberSaveable { mutableStateOf(false) }
    val timelines = LocalContext.current.getSharedPreferences("publit", android.content.Context.MODE_PRIVATE).getBoolean("showTimelines", true)
    BoxWithConstraints(Modifier.fillMaxSize()) {
        if (results) Surface(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(if (sheetUp) maxHeight * 0.85f else MAP_PLAN_SHEET_PEEK),
            shape = RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp), color = ink.ground, shadowElevation = 8.dp) {
            Column {
                // The grab handle: a tap or a pull up shows more of the list, down shows more of the map.
                Box(Modifier.fillMaxWidth()
                    .pointerInput(Unit) { detectVerticalDragGestures { _, d -> if (d < -6) sheetUp = true else if (d > 6) sheetUp = false } }
                    .clickable(onClickLabel = if (sheetUp) L10n.t("Show less") else L10n.t("Show more")) { sheetUp = !sheetUp }
                    .padding(vertical = 10.dp), contentAlignment = Alignment.Center) {
                    Box(Modifier.width(36.dp).height(4.dp).background(ink.muted.copy(alpha = 0.4f), RoundedCornerShape(50)))
                }
                LazyColumn(Modifier.fillMaxWidth().weight(1f), verticalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
                    if (state.appointment != null) item("appointment") { AppointmentBanner(state) }
                    routeResults(state, vm, ink, timelines, onOptions, onMap = null, onDay = onDay, modeTiles = true)
                }
            }
        }
        Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(bottomStart = 16.dp, bottomEnd = 16.dp), color = ink.ground, shadowElevation = 4.dp) {
            Column(Modifier.statusBarsPadding().padding(top = 4.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (editing || state.to == null) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
                        Text(L10n.t("Plan"), fontWeight = FontWeight.Bold, fontSize = 20.sp, modifier = Modifier.weight(1f))
                        if (results) TextButton(onClick = { editing = false }, modifier = Modifier.padding(end = 4.dp)) {
                            Text(L10n.t("Done"), color = ink.ink, fontWeight = FontWeight.SemiBold)
                        }
                    }
                    // The Plan card as in the Plan form (JourneyRail: ring, small rings, dot), on the planner's own pieces.
                    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp).tourTarget(TourTarget.PLAN_ENDPOINTS), shape = RoundedCornerShape(14.dp), color = ink.surface) {
                        Column {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    JourneyRailRow(RailMark.START) { EndpointRow(L10n.t("From"), state.from.title, onClick = onPickFrom) }
                                    JourneyRailRow(RailMark.LINE) { HorizontalDivider(color = ink.hairline) }
                                    state.vias.forEachIndexed { i, via ->
                                        JourneyRailRow(RailMark.VIA) { ViaStopRow(state, vm, i, via) { onPickVia(i) } }
                                        JourneyRailRow(RailMark.LINE) { HorizontalDivider(color = ink.hairline) }
                                    }
                                    JourneyRailRow(RailMark.END) { EndpointRow(L10n.t("To"), state.to?.title ?: L10n.t("Where to?"), placeholder = state.to == null, onClick = onPickTo) }
                                }
                                IconButton(onClick = vm::swap) { Icon(Icons.Filled.SwapVert, contentDescription = L10n.t("Swap")) }
                            }
                            AddStopRow(state, vm, onAdd = { onPickVia(null) }, onSections = onSections)
                        }
                    }
                    PlanWhen(state, vm)
                    PlanOptionsRow(state, vm)
                    if (state.to != null) Button(onClick = { vm.plan(); editing = false }, enabled = !state.loading,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp).height(52.dp), shape = RoundedCornerShape(14.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = ink.ink, contentColor = ink.onInk)) {
                        Icon(Icons.Filled.Search, null, Modifier.size(20.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(L10n.t("Search routes"), fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                    }
                } else {
                    // Folded: where from and to and when, in one line; a tap opens the form again.
                    Row(Modifier.fillMaxWidth().clickable(onClickLabel = L10n.t("Plan")) { editing = true }.padding(end = 16.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        IconButton(onClick = onClose) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
                        Column(Modifier.weight(1f)) {
                            Text(state.from.title + " → " + (state.to?.title ?: ""), fontWeight = FontWeight.SemiBold, fontSize = 16.sp,
                                maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(whenLine(state), color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Icon(Icons.Filled.Edit, null, Modifier.size(20.dp), tint = ink.muted)
                    }
                }
            }
        }
    }
}

/** When the search is for, in the folded line: "Depart at 08:15", "Arrive by Tue 18:00", "Last Fri", or "Now". */
private fun whenLine(state: PlanState): String {
    val t = state.time
    return when (state.mode) {
        TimeMode.LAST -> L10n.t("Last") + (t?.let { " · " + Fmt.dayLabel(it) } ?: "")
        TimeMode.ARRIVE -> L10n.t("Arrive by") + " " + (t?.let { (Fmt.dayIfNotToday(it)?.plus(" ") ?: "") + Fmt.time(it) } ?: L10n.t("Now"))
        else -> if (t == null) L10n.t("Now") else L10n.t("Depart at") + " " + (Fmt.dayIfNotToday(t)?.plus(" ") ?: "") + Fmt.time(t)
    }
}
