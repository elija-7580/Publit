// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountBalance
import androidx.compose.material.icons.filled.Accessible
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.PlanKind
import io.github.elija7580.publit.data.StationLevels
import io.github.elija7580.publit.data.StationPlan
import io.github.elija7580.publit.data.StationPlanItem
import io.github.elija7580.publit.data.StationPlanWay
import io.github.elija7580.publit.data.StationPlans
import kotlinx.coroutines.launch

/** The row on a station's board that opens the plan (#443). */
@Composable
fun StationPlanRow(onClick: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp).clip(RoundedCornerShape(14.dp)).clickable(onClick = onClick)
        .padding(horizontal = 16.dp, vertical = 10.dp).testTag("stationPlanLink"), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Filled.AccountBalance, null, tint = ink.ink)
        Text(L10n.t("Station plan"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
    }
}

/**
 * Station plan (#443, iOS `StationPlanView`): platforms, entrances, lifts, escalators and stairs from OpenStreetMap,
 * one floor at a time, and the way between two platforms (step-free: lifts only).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StationPlanSheet(name: String, at: LatLon, onClose: () -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var attempt by remember { mutableStateOf(0) }
    // null while loading; Result.failure when every server failed.
    val state by produceState<Result<StationPlan>?>(null, at, attempt) {
        value = null
        value = StationPlans.plan(at)?.let { Result.success(it) } ?: Result.failure(IllegalStateException())
    }
    var level by rememberSaveable { mutableStateOf<Double?>(null) }
    var fromId by rememberSaveable { mutableStateOf<String?>(null) }
    var toId by rememberSaveable { mutableStateOf<String?>(null) }
    var stepFree by rememberSaveable { mutableStateOf(false) }
    val ctx = androidx.compose.ui.platform.LocalContext.current
    ModalBottomSheet(onDismissRequest = onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = ink.surface) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).navigationBarsPadding().testTag("stationPlan"),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(L10n.t("Station plan"), fontWeight = FontWeight.Bold, fontSize = 22.sp)
            Text(name, color = ink.muted, fontSize = 15.sp)
            val result = state
            val plan = result?.getOrNull()
            when {
                result == null -> LogoLoader(modifier = Modifier.fillMaxWidth())
                result.isFailure -> EmptyState(L10n.t("Couldn't load the station plan"), Icons.Filled.AccountBalance,
                    L10n.t("OpenStreetMap's servers did not answer. Try again in a minute.")) {
                    InkButton(L10n.t("Try again")) { scope.launch { attempt++ } }
                }
                plan == null || plan.isEmpty -> EmptyState(L10n.t("No station plan yet"), Icons.Filled.AccountBalance,
                    L10n.t("Nobody has mapped this station's platforms, lifts and stairs in OpenStreetMap yet."))
                else -> {
                    val platforms = plan.platforms
                    val a = platforms.firstOrNull { it.id == fromId } ?: platforms.firstOrNull()
                    val b = platforms.firstOrNull { it.id == toId } ?: platforms.getOrNull(1)
                    val way = if (a != null && b != null && a != b) plan.way(a, b, stepFree) else null
                    val marked = setOfNotNull(a?.id.takeIf { way != null }, b?.id.takeIf { way != null }, way?.via?.id)
                    val content = remember(plan, level, marked, ink.dark) {
                        MapContent(dots = plan.itemsOn(level).map { item ->
                            val on = item.id in marked
                            MapContent.Dot(item.coordinate, ink.ink, if (on) Signature else Color.White, if (on) 10f else 7f, 2f, id = item.id,
                                label = pinLabel(item), labelSize = 11f, labelBold = item.kind == PlanKind.PLATFORM)
                        })
                    }
                    PublitMap(content, MapCamera.Around(at, 350.0), Modifier.fillMaxWidth().height(280.dp).clip(RoundedCornerShape(14.dp)), name)
                    if (plan.levels.size > 1) {
                        val choices = listOf(io.github.elija7580.publit.ui.Choice<Double?>(null, L10n.t("All floors"))) +
                            plan.levels.map { io.github.elija7580.publit.ui.Choice<Double?>(it, L10n.f("Floor %@", StationLevels.name(it))) }
                        TextChips(choices, level) { level = if (it == level) null else it }
                    }
                    Text(listOf(L10n.f("Platforms: %lld", plan.count(PlanKind.PLATFORM)), L10n.f("Lifts: %lld", plan.count(PlanKind.ELEVATOR)),
                        L10n.f("Escalators: %lld", plan.count(PlanKind.ESCALATOR)), L10n.f("Entrances: %lld", plan.count(PlanKind.ENTRANCE)))
                        .joinToString(" · "), color = ink.muted, fontSize = 13.sp)
                    if (platforms.size > 1 && a != null && b != null) {
                        Text(L10n.t("Between platforms"), fontWeight = FontWeight.Bold, fontSize = 17.sp)
                        Text(L10n.t("From"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        TextChips(platforms.map { io.github.elija7580.publit.ui.Choice(it.id, title(it)) }, a.id) { fromId = it }
                        Text(L10n.t("To"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        TextChips(platforms.map { io.github.elija7580.publit.ui.Choice(it.id, title(it)) }, b.id) { toId = it }
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Icon(Icons.Filled.Accessible, null, tint = ink.ink)
                            Text(L10n.t("Step-free (lifts only)"), Modifier.weight(1f), fontSize = 15.sp)
                            InkSwitch(stepFree, { stepFree = it })
                        }
                        way?.let { WayText(it) }
                    }
                }
            }
            Text(L10n.t("Edit in OpenStreetMap"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp,
                modifier = Modifier.clickable {
                    runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW,
                        android.net.Uri.parse(io.github.elija7580.publit.data.ShareLinks.osmEdit(at))).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)) }
                }.padding(vertical = 6.dp))
            Text(L10n.t("Map data © OpenStreetMap contributors. Ways are straight lines through the nearest lift, escalator or stair, not a route through the corridors."),
                color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(bottom = 16.dp))
        }
    }
}

@Composable
private fun WayText(way: StationPlanWay) {
    val ink = LocalInk.current
    Column(Modifier.testTag("stationPlanWay"), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(L10n.f("About %lld min (%@)", way.minutes, Fmt.distance(way.meters)), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
        val via = way.via
        val from = way.fromLevel
        val to = way.toLevel
        when {
            via != null && from != null && to != null -> Text(L10n.f(when (via.kind) {
                PlanKind.ELEVATOR -> "Lift from floor %@ to %@"
                PlanKind.ESCALATOR -> "Escalator from floor %@ to %@"
                else -> "Stairs from floor %@ to %@"
            }, StationLevels.name(from), StationLevels.name(to)), fontSize = 15.sp)
            way.missingConnection -> Text(L10n.t("No lift between these floors is mapped. Ask staff or check the signs."), color = ink.muted, fontSize = 15.sp)
            else -> Text(L10n.t("Same floor."), color = ink.muted, fontSize = 15.sp)
        }
    }
}

private fun title(p: StationPlanItem): String {
    val base = p.label?.let { L10n.f("Platform %@", it) } ?: L10n.t("Platform")
    return p.levels.firstOrNull()?.let { base + " · " + L10n.f("Floor %@", StationLevels.name(it)) } ?: base
}

private fun pinLabel(item: StationPlanItem): String? = when (item.kind) {
    PlanKind.PLATFORM -> item.label
    PlanKind.ELEVATOR -> "⇅"
    PlanKind.ESCALATOR -> "↗"
    PlanKind.STAIRS -> "≡"
    PlanKind.ENTRANCE -> item.label
}
