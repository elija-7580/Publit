// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ChangeGuide
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.TransitLabels

/** The incoming ride, transfer walk and wait all point at the same departing leg. */
@Composable
internal fun ChangeGuideCard(route: Itinerary, before: Int, here: LatLon? = null) {
    val prefs = LocalContext.current.getSharedPreferences("publit", Context.MODE_PRIVATE)
    if (!prefs.getBoolean(ChangeGuide.KEY, ChangeGuide.DEFAULT)) return
    val guide = remember(route, before) { ChangeGuide.before(route, before) } ?: return
    if (SmartRouting.isThroughRun(guide.arriving, guide.departing)) return
    val ink = LocalInk.current
    InkCard(Modifier.testTag("changeGuide")) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(guide.headline, Modifier.semantics { heading() }, color = ink.ink, fontWeight = FontWeight.Bold, fontSize = 17.sp)
            guide.frame?.let { (center, meters) ->
                val ahead = if (ink.dark) Color(0xFF409CFF) else Color(0xFF0A7CFF)
                val content = remember(guide, ink.dark) {
                    fun marker(leg: Leg, stop: Place): MapContent.Dot {
                        val label = listOfNotNull(leg.lineName, TransitLabels.clean(stop.track)).joinToString(" · ")
                        return MapContent.Dot(stop.coordinate, lineStroke(leg, ink.dark), Color.White, 16f, 2f,
                            label = label, labelBold = true)
                    }
                    val dots = listOf(marker(guide.arriving, guide.arriving.to), marker(guide.departing, guide.departing.from))
                    MapContent(listOf(MapContent.Line(guide.path, ahead, 5f, dash = true)), dots.filter { it.at.isValid })
                }
                val position = here?.takeIf { it.isValid }?.let { MapContent.Dot(it, ahead, Color.White, 14f, 2f) }
                PublitMap(content, MapCamera.Around(center, meters),
                    Modifier.fillMaxWidth().height(200.dp).clip(RoundedCornerShape(12.dp)).clearAndSetSemantics {},
                    moving = listOfNotNull(position), base = prefs.getString("mapBase", "muted") ?: "muted")
            }
            // Keep both labels readable when neighbouring platforms overlap on the map.
            PlatformEnd(guide.arriving, L10n.t("Get off here"), guide.fromLabel)
            PlatformEnd(guide.departing, L10n.t("Board here"), guide.toLabel)
            when {
                guide.isSamePlatform -> Text(L10n.t("Same platform"), color = ink.live, fontWeight = FontWeight.SemiBold)
                else -> {
                    val walk = L10n.f("%@ walk", Fmt.duration(maxOf(60, guide.walkSeconds)))
                    val access = L10n.t(if (guide.isStepFree) "Step-free" else "With stairs")
                    Text("$walk · $access", fontWeight = FontWeight.SemiBold, color = if (guide.isStepFree) ink.ink else ink.delay)
                }
            }
            guide.steps.forEach { step ->
                Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(maneuverIcon(step.kind), null, Modifier.size(22.dp), tint = ink.ink)
                    Column {
                        Text(step.instruction(guide.departing.from.name), fontSize = 15.sp, color = ink.ink)
                        step.exitNote?.let { Text(it, fontSize = 13.sp, fontWeight = FontWeight.SemiBold) }
                    }
                }
            }
        }
    }
}

@Composable
private fun PlatformEnd(leg: Leg, action: String, platform: String) {
    Row(Modifier.semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        LineBadge(leg, compact = true)
        Text("$action · $platform", color = LocalInk.current.ink, fontSize = 15.sp)
    }
}
