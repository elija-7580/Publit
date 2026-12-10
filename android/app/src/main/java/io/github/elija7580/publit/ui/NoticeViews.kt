// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.FindInPage
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.automirrored.filled.ListAlt
import androidx.compose.material.icons.filled.Warning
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
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AgencyNoticeList
import io.github.elija7580.publit.data.NoticeGroup
import io.github.elija7580.publit.data.RideNote
import io.github.elija7580.publit.data.RideWords
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException

/**
 * A stop's alerts, one card (10.12.2026; iOS `StopNoticesSection`): the live feed's alerts, then each agency's own notices and
 * the AI readings that name the stop ([NoticeGroupCard]), then the general events nearby (roadworks, rail works, weather,
 * airports, ports; warnings only). Alerts and notices are one card because for a rider they are the same thing (owner,
 * 10.12.2026). Nothing is drawn when there is nothing to say; a failed notice load is one short line with Try again, and the
 * departures stay.
 */
@Composable
fun StopNoticesCard(alerts: List<io.github.elija7580.publit.data.Alert>, groups: List<NoticeGroup>, events: List<RideNote>,
                    failed: String?, onRetry: () -> Unit) {
    if (alerts.isEmpty() && failed == null && groups.isEmpty() && events.isEmpty()) return
    val ink = LocalInk.current
    var showsAllAlerts by remember(alerts) { mutableStateOf(false) }
    InkCard {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(L10n.t("Alerts"), fontWeight = FontWeight.Bold, fontSize = 15.sp)
            if (alerts.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                io.github.elija7580.publit.data.Alerts.folded(alerts, showsAllAlerts).forEach {
                    Text(it.headerText, color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                }
                if (io.github.elija7580.publit.data.Alerts.needsFolding(alerts)) {
                    TextButton(onClick = { showsAllAlerts = !showsAllAlerts }) {
                        Text(if (showsAllAlerts) L10n.t("Show fewer alerts") else L10n.f("Show all alerts (%lld)", alerts.size),
                            fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                    }
                }
                if (failed != null || groups.isNotEmpty() || events.isNotEmpty()) HorizontalDivider(color = ink.hairline)
            }
            failed?.let { NoticeLoadFailedRow(it, onRetry) }
            groups.forEachIndexed { i, g ->
                if (i > 0) HorizontalDivider(color = ink.hairline)
                NoticeGroupCard(g, folds = true)
            }
            if (events.isNotEmpty()) {
                if (groups.isNotEmpty()) HorizontalDivider(color = ink.hairline)
                Text(L10n.t("Nearby"), color = ink.muted, fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                events.forEach { RideNoteRow(it) }
            }
        }
    }
}

/** A failed notice load: what went wrong and Try again, as one row. */
@Composable
fun NoticeLoadFailedRow(message: String, onRetry: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.Warning, null, Modifier.size(14.dp), tint = ink.delay)
        Spacer(Modifier.width(6.dp))
        Text(message, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        TextButton(onRetry) { Text(L10n.t("Try again"), color = ink.ink, fontWeight = FontWeight.SemiBold, fontSize = 13.sp) }
    }
}

/**
 * One mark of the map's notice layer (`notices/effects`, UI rework step 9, as the web map's popup): the stop or the added trip,
 * then the reading as every AI reading shows ([RideNoteRow]: the "AI" badge, "Read by AI … may be wrong", the notice's words,
 * "From this notice"), its credit, and for a stop the way to its departures. The card itself is the map's selection sheet.
 */
@Composable
fun NoticeEffectCard(effect: io.github.elija7580.publit.data.NoticeEffect, onDepartures: ((stationId: String, name: String) -> Unit)? = null) {
    val ink = LocalInk.current
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (effect.name.isNotEmpty()) Text(effect.name, fontWeight = FontWeight.Bold, fontSize = 17.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
        effect.lineText?.let { Text(it, color = ink.muted, fontSize = 14.sp) }
        if (effect.timeGiven == false) Text(L10n.t("Some stop times are not given in the notice."), color = ink.muted, fontSize = 13.sp)
        if (effect.textHidden) Text(L10n.t("The notice text is in the agency's notice list."), color = ink.muted, fontSize = 12.sp)
        RideNoteRow(effect.note, textLimit = 6)
        effect.credit?.let { Text(it, color = ink.muted, fontSize = 11.sp) }
        val id = effect.stationId
        if (id != null && onDepartures != null) TextButton({ onDepartures(id, effect.name) }) {
            Text(L10n.t("Departures"), color = ink.ink, fontWeight = FontWeight.SemiBold)
        }
    }
}

/**
 * One agency's notices from one source (iOS `NoticeGroupCard`): its name, its own notices (the agency's words, with their day
 * and page), the AI readings that name the stop (badge, "may be wrong", quotes, "From this notice"), a stale source said as
 * such (never "no notices"), how many notices are only in its own list, the source's credit, and "All notices from <agency>".
 *
 * [folds] (a stop's board, as the MAUI app did it): the agency is one closed line, "⚠ ZET · 9 notices", that opens on a tap;
 * open, each notice shows its title and opens its text on a tap of the title. Without it everything shows (the agency's own list).
 */
@Composable
fun NoticeGroupCard(group: NoticeGroup, textLimit: Int? = null, showsAgencyLink: Boolean = true, folds: Boolean = false) {
    val ink = LocalInk.current
    val name = RideWords.operatorName(group.operatorName, group.operatorUnnamed)
    var open by remember(group.operatorGlobalId, group.sourceName) { mutableStateOf(!folds) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        val count = group.notices.size + group.readings.size
        Row(verticalAlignment = Alignment.CenterVertically,
            modifier = if (folds) Modifier.fillMaxWidth().clickable { open = !open } else Modifier) {
            if (folds) { Icon(Icons.Filled.Warning, null, Modifier.size(16.dp), tint = ink.delay); Spacer(Modifier.width(6.dp)) }
            Text(if (folds && count > 0) RideWords.noticesLine(name, count) else name,
                fontWeight = FontWeight.SemiBold, fontSize = 14.sp, modifier = Modifier.weight(1f))
            if (group.sourceName.isNotEmpty()) Text(group.sourceName, color = ink.muted, fontSize = 12.sp)
            if (folds) { Spacer(Modifier.width(4.dp)); Icon(if (open) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, Modifier.size(20.dp), tint = ink.muted) }
        }
        if (group.isStale) Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Warning, null, Modifier.size(14.dp), tint = ink.delay)
            Spacer(Modifier.width(6.dp))
            Text(RideWords.staleGroup(group.notices.isNotEmpty()), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        }
        if (!open) return@Column
        group.notices.forEach { RideNoteRow(it, textLimit = textLimit, showsAgencyLink = false, foldsText = folds) }
        group.readings.forEach { RideNoteRow(it, textLimit = textLimit, showsAgencyLink = false) }
        if (group.hiddenNoticeCount > 0) Text(RideWords.hiddenNotices(group.hiddenNoticeCount), color = ink.muted, fontSize = 12.sp)
        group.credit?.let { Text(it, color = ink.muted, fontSize = 11.sp) }
        if (showsAgencyLink) AgencyNoticesLink(group.operatorGlobalId, name)
    }
}

/**
 * "All notices from <agency>": opens the agency's whole notice list over the screen (iOS a sheet). Over the screen, not a
 * route: the link sits in a ride's facts and a stop's notices on many screens, and none of them needs to know about it.
 */
@Composable
fun AgencyNoticesLink(operatorGlobalId: String, name: String) {
    val ink = LocalInk.current
    var open by remember { mutableStateOf(false) }
    Row(Modifier.clickable { open = true }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.AutoMirrored.Filled.ListAlt, null, Modifier.size(16.dp), tint = ink.ink)
        Spacer(Modifier.width(6.dp))
        Text(RideWords.allNotices(name), color = ink.ink, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
    }
    if (open) AgencyNoticesDialog(operatorGlobalId, name) { open = false }
}

/** The agency's notice list as a full-screen dialog over the screen: shared by "All notices from <agency>" and the operator's name beside a line ([OperatorTag]). */
@Composable
fun AgencyNoticesDialog(operatorGlobalId: String, name: String, onDismiss: () -> Unit) {
    val ink = LocalInk.current
    val client = (LocalContext.current.applicationContext as PublitApplication).client
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize(), color = ink.ground) {
            AgencyNoticesScreen(client, operatorGlobalId, name, onDismiss)
        }
    }
}

/**
 * An agency's whole notice list (`operator-notices/{operatorGlobalId}`; iOS `AgencyNoticesView`): what the server sends, newest
 * first, by source. An agency whose notices are not read says so (not "no notices"); a checked one with none says so; a failed
 * load says so with Try again; a cut list says only the newest are shown.
 */
@Composable
fun AgencyNoticesScreen(client: TransitousClient, operatorGlobalId: String, name: String, onBack: () -> Unit) {
    val ink = LocalInk.current
    var list by remember { mutableStateOf<AgencyNoticeList?>(null) }
    var failed by remember { mutableStateOf<String?>(null) }
    var retry by remember { mutableStateOf(0) }
    LaunchedEffect(operatorGlobalId, retry) {
        failed = null
        try {
            list = client.agencyNotices(operatorGlobalId)
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            // A failed load says so with Try again; an older list is not left standing as if it were current.
            list = null
            failed = e.message ?: L10n.t("Couldn't load the notices")
        }
    }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 4.dp)) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(name, fontWeight = FontWeight.Bold, fontSize = 22.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        }
        val l = list
        LazyColumn(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(10.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
            when {
                l != null -> {
                    if (l.officialName.isNotEmpty() && l.officialName != l.operatorName) item("official") {
                        Text(l.officialName, color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 20.dp))
                    }
                    when {
                        !l.hasSource -> item("nosource") {
                            EmptyState(L10n.t("No notices read"), Icons.Filled.FindInPage, L10n.t("Publit doesn't read this agency's notices yet."))
                        }
                        l.groups.isEmpty() -> item("none") {
                            EmptyState(L10n.t("No notices"), Icons.Filled.CheckCircle,
                                L10n.t("This agency's page was checked and has no notices from the last 60 days."))
                        }
                        else -> {
                            l.groups.forEachIndexed { i, g ->
                                item("group$i") { InkCard { Column(Modifier.padding(16.dp)) { NoticeGroupCard(g, showsAgencyLink = false) } } }
                            }
                            if (l.truncated) item("truncated") {
                                Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Icon(Icons.Filled.Info, null, Modifier.size(14.dp), tint = ink.muted)
                                    Spacer(Modifier.width(6.dp))
                                    Text(L10n.t("Only the newest notices are shown."), color = ink.muted, fontSize = 13.sp)
                                }
                            }
                        }
                    }
                }
                failed != null -> item("failed") {
                    EmptyState(L10n.t("Couldn't load the notices"), Icons.Filled.Warning, failed) {
                        InkButton(L10n.t("Try again")) { retry++ }
                    }
                }
                else -> item("loading") { Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) { LogoLoader() } }
            }
        }
    }
}
