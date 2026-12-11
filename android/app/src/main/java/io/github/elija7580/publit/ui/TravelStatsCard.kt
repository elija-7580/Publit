// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.background
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.LostTime
import io.github.elija7580.publit.data.TravelLog
import io.github.elija7580.publit.data.TravelStats
import io.github.elija7580.publit.data.YearReview
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import java.text.NumberFormat
import java.time.DayOfWeek
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.roundToInt

/**
 * "Your statistics" (Dec 2026, iOS `TravelStatsSections`): the user's own trips this month, this year or in all.
 * Ink for amounts, green / orange / red only for on time / late (docs/design §1). Computed on the device.
 */
@Composable
fun TravelStatsCard(log: List<TravelLog.Entry>, lost: List<LostTime.Entry>, onReset: () -> Unit) {
    val ink = LocalInk.current
    var period by rememberSaveable { mutableStateOf(TravelStats.Period.YEAR) }
    val s = remember(log, lost, period) { TravelStats.summary(log, lost, period) }
    var confirmReset by rememberSaveable { mutableStateOf(false) }
    Column {
        BevelSegmented(period, listOf(TravelStats.Period.MONTH to L10n.t("Month"), TravelStats.Period.YEAR to L10n.t("Year"),
            TravelStats.Period.ALL to L10n.t("All time")), Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) { period = it }
        // "Your year in review": the year as a story (from three trips; in January the year that ended).
        val reviewYear = remember(log) { YearReview.year(log) }
        var reviewing by rememberSaveable { mutableStateOf(false) }
        if (reviewYear != null) {
            val source = remember { MutableInteractionSource() }
            InkCard {
                Row(Modifier.fillMaxWidth().pressFeel(source, 0.985f).pressClick(source) { reviewing = true }
                    .padding(horizontal = 16.dp, vertical = 14.dp).testTag("yearReview"), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.AutoAwesome, null, Modifier.size(18.dp), tint = ink.ink)
                    Spacer(Modifier.width(10.dp))
                    Text(L10n.f("Your %@ in review", reviewYear.toString()), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                        color = ink.ink, modifier = Modifier.weight(1f))
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, Modifier.size(20.dp), tint = ink.muted)
                }
            }
            if (reviewing) Dialog({ reviewing = false }, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
                YearReviewScreen(remember(log, lost, reviewYear) { YearReview.make(log, lost, reviewYear) }) { reviewing = false }
            }
        }
        InkCard {
            Column(Modifier.padding(16.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Figure(s.trips.toString(), null, if (s.trips == 1) L10n.t("Trip") else L10n.t("Trips"), Modifier.weight(1f))
                    Figure(number(s.meters / 1000), "km", L10n.t("by public transport"), Modifier.weight(1f))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Figure(number(s.rideSeconds / 3600), "h", L10n.t("on board"), Modifier.weight(1f))
                    Figure(number(s.savedGrams / 1000), "kg", L10n.t("CO₂ saved against the car"), Modifier.weight(1f),
                        if (s.savedGrams > 0) ink.live else null)
                }
            }
            if (!s.isEmpty) Bars(s.bars, period)
        }
        if (s.isEmpty) Footnote(L10n.t("Your statistics fill up as you save or start trips. Every trip that is over counts."))
        if (s.punctuality.measured > 0) {
            Header(L10n.t("Punctuality"))
            InkCard { PunctualityRow(s.punctuality) }
            Footnote(L10n.t("Arrivals at your destination with live times. Under 1 min late counts as on time."))
        }
        if (s.modes.isNotEmpty()) {
            Header(L10n.t("By mode"))
            InkCard { Modes(s.modes) }
        }
        if (s.lines.isNotEmpty()) {
            Header(L10n.t("Your lines"))
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    s.lines.take(5).forEach { l ->
                        val rides = if (l.rides == 1) L10n.t("1 ride") else L10n.f("%lld rides", l.rides)
                        val p = l.punctuality?.let { L10n.f("%@ on time", percent(it)) }
                        Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = listOfNotNull(l.ride.lineName, rides, p).joinToString(", ") },
                            verticalAlignment = Alignment.CenterVertically) {
                            LineBadge(l.ride)
                            Spacer(Modifier.width(10.dp))
                            Text(rides, fontSize = 15.sp, modifier = Modifier.weight(1f))
                            if (p != null) Text(p, fontSize = 13.sp, color = if (l.punctuality!! >= 0.9) ink.live else ink.delay)
                        }
                    }
                }
            }
        }
        if (!s.isEmpty) {
            Header(L10n.t("When you travel"))
            InkCard { Heat(s) }
        }
        if (s.countries.isNotEmpty()) {
            Header(L10n.t("Countries"))
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    s.countries.take(8).forEach { c ->
                        Row(Modifier.semantics(mergeDescendants = true) {}) {
                            Text("${TravelStats.flag(c.code)}  ${Locale("", c.code.uppercase()).displayCountry}", fontSize = 15.sp, modifier = Modifier.weight(1f))
                            Text(if (c.trips == 1) L10n.t("1 trip") else L10n.f("%lld trips", c.trips), fontSize = 15.sp)
                        }
                    }
                }
            }
        }
        Footnote(L10n.t("CO₂ against the same distance by car, with the German Environment Agency's averages per passenger kilometre (car 154 g, long-distance trains 29 g, local trains, trams and metros 54 g, buses 83 g). Computed and kept on this device only."))
        if (log.isNotEmpty()) TextButton({ confirmReset = true }, Modifier.padding(start = 16.dp)) {
            Text(L10n.t("Reset statistics"), color = ink.danger, fontSize = 13.sp)
        }
    }
    if (confirmReset) AlertDialog(onDismissRequest = { confirmReset = false },
        title = { Text(L10n.t("Reset statistics?")) },
        text = { Text(L10n.t("Trips you still have saved are counted again.")) },
        confirmButton = { TextButton({ confirmReset = false; onReset() }) { Text(L10n.t("Reset statistics"), color = ink.danger) } },
        dismissButton = { TextButton({ confirmReset = false }) { Text(L10n.t("Cancel")) } })
}

/** "3,180", "12.4" (one decimal under 100). */
internal fun number(v: Double): String {
    val f = NumberFormat.getNumberInstance()
    f.maximumFractionDigits = if (v < 100 && v.roundToInt().toDouble() != v) 1 else 0
    f.minimumFractionDigits = f.maximumFractionDigits
    return f.format(v)
}

internal fun percent(v: Double): String = NumberFormat.getPercentInstance().format(v)

@Composable
private fun Header(text: String) {
    Text(text, color = LocalInk.current.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(start = 28.dp, top = 16.dp, bottom = 6.dp))
}

@Composable
private fun Footnote(text: String) {
    Text(text, color = LocalInk.current.muted, fontSize = 12.sp, modifier = Modifier.padding(start = 28.dp, end = 28.dp, top = 6.dp))
}

@Composable
private fun Figure(value: String, unit: String?, label: String, modifier: Modifier, tint: Color? = null) {
    val ink = LocalInk.current
    Column(modifier) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, fontSize = 24.sp, fontWeight = FontWeight.Bold, color = tint ?: ink.ink, maxLines = 1)
            if (unit != null) Text(" $unit", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = tint ?: ink.muted,
                modifier = Modifier.padding(bottom = 3.dp))
        }
        Text(label, fontSize = 13.sp, color = ink.muted, maxLines = 2)
    }
}

@Composable
private fun Bars(bars: List<TravelStats.Bar>, period: TravelStats.Period) {
    val ink = LocalInk.current
    val top = maxOf(1, bars.maxOf { it.trips })
    Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 14.dp).clearAndSetSemantics {
        contentDescription = L10n.t("Trips over time")
    }) {
        Canvas(Modifier.fillMaxWidth().height(96.dp)) {
            val gap = 4.dp.toPx()
            val w = (size.width - gap * (bars.size - 1)) / bars.size
            bars.forEachIndexed { i, b ->
                val h = if (b.trips == 0) 2.dp.toPx() else size.height * b.trips / top
                drawRoundRect(if (b.isCurrent) ink.ink else ink.ink.copy(alpha = 0.35f), Offset(i * (w + gap), size.height - h),
                    Size(w, h), CornerRadius(3.dp.toPx()))
            }
        }
        val labels = when (period) {
            TravelStats.Period.YEAR -> listOf(1, 4, 7, 10).map { Month.of(it).getDisplayName(TextStyle.SHORT, Locale.getDefault()) }
            TravelStats.Period.MONTH -> listOf("1", "8", "15", "22", bars.size.toString())
            TravelStats.Period.ALL -> bars.map { it.index.toString() }
        }
        Row(Modifier.fillMaxWidth().padding(top = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            labels.forEach { Text(it, fontSize = 11.sp, color = ink.muted) }
        }
    }
}

/** The on-time ring (iOS `PunctualityRing`): green on time, orange 1–10 min late, red more, the share in the middle. */
@Composable
internal fun PunctualityRing(p: TravelStats.Punctuality, size: androidx.compose.ui.unit.Dp = 92.dp, fontSize: androidx.compose.ui.unit.TextUnit = 17.sp) {
    val ink = LocalInk.current
    val parts = listOf(p.onTime to ink.live, p.slightlyLate to ink.delay, p.late to ink.danger)
    Box(Modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(size)) {
            val stroke = this.size.width * 0.13f
            var start = -90f
            val total = maxOf(1, p.measured)
            parts.forEach { (n, c) ->
                if (n == 0) return@forEach
                val sweep = 360f * n / total
                drawArc(c, start + 1f, sweep - 2f, false, Offset(stroke / 2, stroke / 2),
                    Size(this.size.width - stroke, this.size.height - stroke), style = Stroke(stroke))
                start += sweep
            }
        }
        Text(percent(p.share ?: 0.0), fontWeight = FontWeight.Bold, fontSize = fontSize, color = ink.ink)
    }
}

@Composable
private fun PunctualityRow(p: TravelStats.Punctuality) {
    val ink = LocalInk.current
    val parts = listOf(Triple(L10n.t("On time"), p.onTime, ink.live), Triple(L10n.t("1–10 min late"), p.slightlyLate, ink.delay),
        Triple(L10n.t("Over 10 min late"), p.late, ink.danger))
    Row(Modifier.padding(16.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        PunctualityRing(p)
        Spacer(Modifier.width(20.dp))
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            parts.forEach { (label, n, c) ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(9.dp).clip(CircleShape).background(c))
                    Spacer(Modifier.width(8.dp))
                    Text(label, fontSize = 15.sp, modifier = Modifier.weight(1f))
                    Text(n.toString(), fontSize = 15.sp)
                }
            }
        }
    }
}

private val shades = listOf(1f, 0.7f, 0.5f, 0.35f, 0.22f, 0.14f, 0.08f)
internal fun modeShade(i: Int) = shades[minOf(i, shades.size - 1)]

/** One bar split by mode, each share as wide as its distance, in shades of ink (iOS `ModeShareBar`). */
@Composable
internal fun ModeShareBar(modes: List<TravelStats.ModeShare>, height: androidx.compose.ui.unit.Dp = 14.dp) {
    val ink = LocalInk.current
    val total = maxOf(1.0, modes.sumOf { it.meters })
    Row(Modifier.fillMaxWidth().height(height).clip(RoundedCornerShape(height / 2)), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        modes.forEachIndexed { i, m ->
            Box(Modifier.weight(maxOf(0.01f, (m.meters / total).toFloat())).height(height).background(ink.ink.copy(alpha = modeShade(i))))
        }
    }
}

@Composable
private fun Modes(modes: List<TravelStats.ModeShare>) {
    val ink = LocalInk.current
    val total = maxOf(1.0, modes.sumOf { it.meters })
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ModeShareBar(modes)
        modes.forEachIndexed { i, m ->
            Row(Modifier.semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(9.dp).clip(CircleShape).background(ink.ink.copy(alpha = shades[minOf(i, shades.size - 1)])))
                Spacer(Modifier.width(8.dp))
                Icon(symbolIcon(m.group.symbol), null, Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(m.group.title, fontSize = 15.sp, modifier = Modifier.weight(1f))
                Text("${number(m.meters / 1000)} km", fontSize = 15.sp)
                Text(percent(m.meters / total), fontSize = 13.sp, color = ink.muted, modifier = Modifier.width(48.dp).padding(start = 8.dp))
            }
        }
    }
}

@Composable
private fun Heat(s: TravelStats.Summary) = TravelHeatGrid(s.heat, Modifier.padding(16.dp))

/** Weekday × time of day (iOS `TravelHeatGrid`): Monday first; 6–9, 9–16, 16–19, evening; darker with more trips. */
@Composable
internal fun TravelHeatGrid(heat: List<List<Int>>, modifier: Modifier = Modifier, cellHeight: androidx.compose.ui.unit.Dp = 18.dp) {
    val ink = LocalInk.current
    val days = DayOfWeek.entries.map { it.getDisplayName(TextStyle.SHORT, Locale.getDefault()) }
    val parts = listOf(L10n.t("6–9"), L10n.t("9–16"), L10n.t("16–19"), L10n.t("Evening"))
    val top = maxOf(1, heat.flatten().maxOrNull() ?: 0)
    Column(modifier.clearAndSetSemantics { contentDescription = L10n.t("When you travel") },
        verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row {
            Spacer(Modifier.width(52.dp))
            days.forEach { Text(it, fontSize = 11.sp, color = ink.muted, modifier = Modifier.weight(1f)) }
        }
        parts.forEachIndexed { p, label ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(label, fontSize = 11.sp, color = ink.muted, modifier = Modifier.width(49.dp))
                (0 until 7).forEach { d ->
                    val n = heat[p][d]
                    Box(Modifier.weight(1f).height(cellHeight).clip(RoundedCornerShape(4.dp))
                        .background(if (n == 0) ink.fill else ink.ink.copy(alpha = 0.15f + 0.85f * n / top)))
                }
            }
        }
    }
}
