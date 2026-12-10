// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.Event
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.DelayFacts
import io.github.elija7580.publit.data.LegDelayFact
import io.github.elija7580.publit.data.LegFacts
import io.github.elija7580.publit.data.MapCrowding
import io.github.elija7580.publit.data.RideNote
import io.github.elija7580.publit.data.RideWords
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * How full the vehicle is, or usually is, from our map's `crowding` (iOS `CrowdingRow`, the one crowding building block): the
 * level with its source in one line ("Few seats free (ZET's live data)", "Usually few seats free at this hour (12 of 20 days,
 * ZET)"), and for Live the time it was read, in the viewer's zone. Nothing for a level or a Usual this build cannot word.
 */
@Composable
fun CrowdingLine(c: MapCrowding) {
    val text = RideWords.crowding(c) ?: return
    val ink = LocalInk.current
    val severity = RideWords.crowdingSeverity(c.level)
    val color = when (severity) { 0 -> ink.live; 1 -> ink.delay; else -> ink.danger }
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(when (severity) { 0 -> Icons.Filled.Person; 1 -> Icons.Filled.People; else -> Icons.Filled.Groups },
                null, tint = color, modifier = Modifier.size(16.dp))
            Text(text, color = color, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
        }
        // An event time: when the feed said so, in the viewer's own zone.
        if (c.isLive) c.asOf?.let { Text(L10n.f("As of %@", Fmt.time(it, null)), color = ink.muted, fontSize = 12.sp) }
    }
}

/** The "AI" badge on anything an AI reading made. */
@Composable
fun AiBadge() {
    val ink = LocalInk.current
    Text(RideWords.aiBadge, color = ink.onInk, fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier.background(ink.ink, RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 2.dp))
}

/**
 * One note on a ride (an alert, an AI reading of a notice, a general warning, our own live observation). An AI one opens
 * with the AI badge and the warning, as the MAUI app showed it, then the notice's own words, then "From this notice".
 * [foldsText]: an agency's own notice shows its title, day and page, and its text opens on a tap of the title (stop boards, as
 * the MAUI app did); an AI reading always shows in full.
 */
@Composable
fun RideNoteRow(note: RideNote, textLimit: Int? = null, showsAgencyLink: Boolean = true, foldsText: Boolean = false) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val folds = foldsText && note.kind == RideNote.NOTICE && (note.text.isNotBlank() || note.periods.isNotEmpty() || note.trips.isNotEmpty())
    var open by remember(note) { mutableStateOf(false) }
    val shows = !folds || open
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically,
            modifier = if (folds) Modifier.fillMaxWidth().clickable { open = !open } else Modifier) {
            if (note.ai) { AiBadge(); Spacer(Modifier.width(8.dp)) }
            Text(note.title, color = if (note.kind == RideNote.OBSERVATION) ink.muted else ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 13.sp,
                modifier = Modifier.weight(1f, fill = false))
            if (folds) Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                null, Modifier.size(18.dp), tint = ink.muted)
        }
        // Where the notice applies (a general warning says so by its kind, below).
        if (note.kind != RideNote.WARNING) RideWords.noticeLevel(note.level)?.let { Text(it, color = ink.muted, fontSize = 12.sp) }
        if (note.ai) Text(RideWords.aiWarning(note, noticeDay(note.date)), color = ink.muted, fontSize = 12.sp)
        else if (note.kind == RideNote.NOTICE) noticeDay(note.date)?.let { Text(RideWords.published(it), color = ink.muted, fontSize = 12.sp) }
        if (shows && note.text.isNotBlank()) Text(note.text, fontSize = 13.sp, maxLines = if (folds) Int.MAX_VALUE else textLimit ?: Int.MAX_VALUE,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        if (shows) note.periods.forEach { p -> NoteDetail(Icons.Filled.Event, RideWords.periodText(p, note.timeZone)) }
        if (shows) note.trips.forEach { t -> NoteDetail(Icons.Filled.AddCircleOutline, RideWords.noticeTrip(t, RideWords.tripTime(t))) }
        // What an AI read from the agency's own notice: marked as the AI's, never as the agency's words.
        RideWords.readEffects(note.effects)?.let { effects ->
            Row(verticalAlignment = Alignment.Top) {
                AiBadge(); Spacer(Modifier.width(8.dp))
                Column {
                    Text(effects, color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                    Text(RideWords.aiWarning, color = ink.muted, fontSize = 12.sp)
                }
            }
        }
        // The source: an agency for its own alerts, the kind of event for a general warning (AI-made or not).
        if (!note.ai || note.kind == RideNote.WARNING) note.source?.takeIf { it.isNotBlank() }?.let { Text(it, color = ink.muted, fontSize = 12.sp) }
        RideWords.safeLink(note.url)?.let { url ->
            Text(RideWords.fromNotice, color = ink.ink, fontWeight = FontWeight.SemiBold, fontSize = 13.sp,
                modifier = Modifier.clickable {
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                })
        }
        if (showsAgencyLink && note.kind == RideNote.READING) {
            val id = note.operatorGlobalId
            val agency = note.source
            if (id != null && agency != null) AgencyNoticesLink(id, agency)
        }
    }
}

/** One small detail line of a note (when it is in force, a trip it adds): a muted symbol and text. */
@Composable
private fun NoteDetail(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    val ink = LocalInk.current
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, null, Modifier.size(14.dp).padding(top = 1.dp), tint = ink.muted)
        Spacer(Modifier.width(6.dp))
        Text(text, color = ink.muted, fontSize = 12.sp)
    }
}

/** The notice's printed day in the phone's format, or null when it gives none (a date, no zone). */
private fun noticeDay(date: String?): String? = date?.let {
    runCatching { LocalDate.parse(it).format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(L10n.locale)) }.getOrNull()
}

/**
 * What the map says about a ride beyond its times: its state lines (an AI-made one with the badge and the warning), the
 * ride's usual delay from recorded runs ([habit]), and its notes. Nothing when there is nothing.
 */
@Composable
fun RideFactsBlock(facts: LegFacts?, habit: LegDelayFact? = null) {
    val lines = facts?.let { RideWords.legFacts(it) }.orEmpty()
    val habits = habit?.let { RideWords.habit(it) }.orEmpty()
    val notes = facts?.notes.orEmpty()
    if (lines.isEmpty() && habits.isEmpty() && notes.isEmpty()) return
    val ink = LocalInk.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        lines.forEach { line ->
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (line.ai) { AiBadge(); Spacer(Modifier.width(8.dp)) }
                    Text(line.text, color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                }
                if (line.ai) Text(RideWords.aiWarning, color = ink.muted, fontSize = 12.sp)
            }
        }
        habits.forEach { Text(it, color = ink.muted, fontSize = 13.sp) }
        notes.forEach { RideNoteRow(it) }
    }
}

/**
 * The short form for a list row (a departure, a vehicle card): the state lines, AI-made ones with the badge and the warning,
 * and each AI reading's title with its badge; the full notices are on the trip.
 */
@Composable
fun RideFactsCompact(facts: LegFacts?) {
    val f = facts ?: return
    val lines = RideWords.legFacts(f)
    val readings = f.notes.filter { it.ai }
    if (lines.isEmpty() && readings.isEmpty()) return
    val ink = LocalInk.current
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        lines.forEach { line ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (line.ai) { AiBadge(); Spacer(Modifier.width(6.dp)) }
                Text(line.text, color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
            }
        }
        readings.take(2).forEach { note ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                AiBadge(); Spacer(Modifier.width(6.dp))
                Text(note.title, color = ink.delay, fontSize = 12.sp, maxLines = 2)
            }
        }
        if (lines.any { it.ai } || readings.isNotEmpty()) Text(RideWords.aiWarning, color = ink.muted, fontSize = 11.sp)
    }
}

/** The map's reliability read of a route: the badge (or "Not enough history yet") and, when actionable, its reasons. */
@Composable
fun ReliabilityCard(r: DelayFacts) {
    val badge = RideWords.badge(r) ?: return
    val reasons = RideWords.reasons(r)
    val ink = LocalInk.current
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val color = when (r.badge) { "Reliable" -> ink.live; "Risky" -> ink.danger; "UsuallyOk" -> ink.delay; else -> ink.muted }
            Text(badge, color = color, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
            reasons.forEach { Text(it, color = ink.muted, fontSize = 13.sp) }
            Text(L10n.t("From recorded live data"), color = ink.muted, fontSize = 11.sp)
        }
    }
}
