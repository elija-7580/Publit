// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** What a step shows on the stroke: a ring where something starts, the destination's dot, or only the stroke. */
internal enum class StepMark { RING, DOT, NONE }

/** The piece of stroke above or below a step: a ride in its line's colour, anything on foot dotted. */
internal data class StepRail(val color: Color?) {
    companion object { val foot = StepRail(null) }
}

/**
 * One step of a route on one continuous stroke (iOS ItineraryDetailView "Steps"): the time on the left, the
 * stroke with its mark, the step itself on the right. The stroke is drawn behind the row, so it is exactly as
 * tall as the row and runs on into the next one; all steps sit in one card instead of a card per ride (UI
 * audit Dec 2026: Android showed loose cards with no times column).
 */
@Composable
internal fun StepRow(time: String?, late: Boolean, mark: StepMark, above: StepRail?, below: StepRail?,
                     content: @Composable ColumnScope.() -> Unit) {
    val ink = LocalInk.current
    val timeWidth = TimelineTime.width
    Row(Modifier.fillMaxWidth().drawBehind {
        val x = (16.dp + timeWidth + 11.dp).toPx()
        val markY = 10.dp.toPx()
        val gap = if (mark == StepMark.NONE) 0f else 8.dp.toPx()
        fun piece(rail: StepRail, from: Float, to: Float) {
            if (to <= from) return
            if (rail.color != null) drawLine(rail.color, Offset(x, from), Offset(x, to), 4.dp.toPx())
            else drawLine(ink.ink.copy(alpha = 0.35f), Offset(x, from), Offset(x, to), 2.dp.toPx(), cap = StrokeCap.Round,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(1.dp.toPx(), 5.dp.toPx())))
        }
        above?.let { piece(it, 0f, markY - gap) }
        below?.let { piece(it, markY + gap, size.height) }
        when (mark) {
            StepMark.RING -> drawCircle(ink.ink, 5.dp.toPx(), Offset(x, markY), style = Stroke(2.5.dp.toPx()))
            StepMark.DOT -> drawCircle(ink.ink, 6.dp.toPx(), Offset(x, markY))
            StepMark.NONE -> {}
        }
    }.padding(horizontal = 16.dp)) {
        Text(time ?: "", Modifier.width(timeWidth), fontWeight = FontWeight.Bold, fontSize = 15.sp,
            color = if (late) ink.delay else ink.ink, maxLines = 1, softWrap = false)
        Spacer(Modifier.width(24.dp))
        Column(Modifier.weight(1f).padding(bottom = 16.dp), content = content)
    }
}
