// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.text.format.Formatter
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Download
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.offline.OfflineAreaStore
import io.github.elija7580.publit.offline.OfflineSuggestion
import io.github.elija7580.publit.offline.OfflineSuggestions
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.withTimeoutOrNull
import java.util.Locale

/**
 * On Plan, before a search: the timetable of the country you are in, one tap from being on the phone (`OfflineCard` on
 * iOS). A card like [PublitNoticeCard] (symbol plate, title, text, close key). Closed once, it does not come back for
 * that country.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun OfflineCard(lastFix: LatLon?, onAll: () -> Unit) {
    val store = OfflineAreaStore
    val app = LocalContext.current.applicationContext as PublitApplication
    var here by remember { mutableStateOf(lastFix) }
    // Nothing is offered before it is clear whether there is a position: the phone's region may be another country.
    var isLocated by remember { mutableStateOf(lastFix != null) }
    LaunchedEffect(Unit) {
        if (!isLocated) here = runCatching { withTimeoutOrNull(3_000) { app.location.fixes.firstOrNull() } }.getOrNull()?.coordinate
        isLocated = true
    }
    if (!isLocated) return
    // The country whose download was started here: the card stays to show how it goes and that it is done.
    var started by rememberSaveable { mutableStateOf<String?>(null) }
    val installed = store.installed.map { it.id }.toSet()
    val suggestion = OfflineSuggestions.all.firstOrNull { it.id == started }
        ?: OfflineSuggestion.pick(OfflineSuggestions.all, here, Locale.getDefault().country, installed, OfflineSuggestions.closed)
        ?: return
    val ink = LocalInk.current
    val name = suggestion.title()
    val isDone = suggestion.id in installed
    val size = Formatter.formatShortFileSize(LocalContext.current, suggestion.bytes)
    Box(Modifier.padding(horizontal = 12.dp).fillMaxWidth().background(ink.surface, RoundedCornerShape(14.dp)).testTag("offlineCard")) {
        Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Box(Modifier.size(36.dp).background(ink.fill, CircleShape), contentAlignment = Alignment.Center) {
                    Icon(if (isDone) Icons.Filled.Check else Icons.Filled.Download, null, Modifier.size(18.dp), tint = ink.ink)
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f).padding(end = 28.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(L10n.t("Plan routes without a network"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                    Text(if (isDone) L10n.f("%@ is downloaded. Publit now plans routes there without a network, too.", name)
                         else L10n.f("Download %@ once (%@). Routes, departures and stop search then work there offline.", name, size),
                        color = ink.muted, fontSize = 13.sp)
                    store.failures[suggestion.id]?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
                }
            }
            val share = store.progress[suggestion.id]
            if (share != null) {
                LinearProgressIndicator(progress = { share }, modifier = Modifier.fillMaxWidth().padding(start = 48.dp).semantics { contentDescription = name },
                    color = ink.ink, trackColor = ink.fill)
            } else {
                FlowRow(Modifier.padding(start = 48.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (!isDone) InkButton(L10n.t("Download"), Modifier.testTag("offlineCardDownload")) {
                        started = suggestion.id
                        store.downloadSuggested(suggestion.id)
                    }
                    SoftButton(L10n.t("All countries"), Modifier.testTag("offlineCardAll"), onClick = onAll)
                }
            }
        }
        val close = remember { MutableInteractionSource() }
        val dismiss = L10n.t("Dismiss")
        Box(Modifier.align(Alignment.TopEnd).size(44.dp).pressFeel(close).pressClick(close) {
            started = null
            OfflineSuggestions.close(suggestion.id)
        }.semantics { contentDescription = dismiss }.testTag("offlineCardDismiss"), contentAlignment = Alignment.Center) {
            Icon(Icons.Filled.Close, null, Modifier.size(16.dp), tint = ink.muted)
        }
    }
}
