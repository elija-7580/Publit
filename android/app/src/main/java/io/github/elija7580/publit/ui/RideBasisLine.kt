// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.data.RideEstimate.Basis

/** A dashed, labelled estimate stays distinct from a confirmed fix without relying on colour. */
@Composable
internal fun RideBasisLine(basis: Basis) {
    val ink = LocalInk.current
    val confirmed = basis == Basis.GPS
    val color = if (confirmed) ink.muted else ink.delay
    val symbol = when (basis) {
        Basis.GPS -> Icons.Filled.MyLocation
        Basis.LAST_FIX -> Icons.Filled.LocationOn
        Basis.LIVE_TIMES -> Icons.Filled.Sensors
        Basis.MOTION -> Icons.Filled.GraphicEq
        Basis.TIMETABLE -> Icons.Filled.Schedule
    }
    Column(Modifier.testTag("rideBasis").semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(Modifier.drawBehind {
            val dash = if (confirmed) null else PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 2.dp.toPx()))
            drawRoundRect(color, cornerRadius = CornerRadius(size.height / 2), style = Stroke(1.dp.toPx(), pathEffect = dash))
        }.padding(horizontal = 8.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(symbol, null, Modifier.size(14.dp), tint = color)
            Spacer(Modifier.width(4.dp))
            Text(basis.mark, fontWeight = FontWeight.SemiBold, color = color, fontSize = 13.sp)
        }
        Text(basis.label, color = ink.muted, fontSize = 13.sp)
    }
}
