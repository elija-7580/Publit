// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.text.format.Formatter
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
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
import io.github.elija7580.publit.offline.OfflineArea
import io.github.elija7580.publit.offline.OfflineAreaStore
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * Settings → Data → Offline timetables (`OfflineTimetablesView` on iOS): download a country, and routes, departures
 * and stops work there without a network (docs/offline-timetables.md).
 */
@Composable
fun OfflineTimetablesScreen(onBack: () -> Unit) {
    val store = OfflineAreaStore
    val app = LocalContext.current.applicationContext as PublitApplication
    val scope = rememberCoroutineScope()
    var here by remember { mutableStateOf<LatLon?>(null) }
    LaunchedEffect(Unit) { store.loadList() }
    LaunchedEffect(Unit) { here = runCatching { withTimeoutOrNull(3_000) { app.location.fixes.firstOrNull() } }.getOrNull()?.coordinate }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
            Text(L10n.t("Offline timetables"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
        LazyColumn(Modifier.testTag("offlineTimetablesList"), verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
            if (store.installed.isNotEmpty()) {
                item { Header(L10n.t("Downloaded")) }
                items(store.installed.size, key = { "own-" + store.installed[it].id }) { AreaCard(store.installed[it], isInstalled = true) }
                item { Footer(L10n.t("There are new timetables every week. Publit updates downloaded countries by itself on Wi-Fi.")) }
            }
            item { Header(L10n.t("Countries")) }
            val more = store.available(here)
            if (more.isEmpty() && store.areas.isEmpty()) item {
                val message = store.failures[""]
                if (store.isLoadingList) LogoLoader()
                else if (message != null) EmptyState(message, Icons.Filled.WifiOff) { SoftButton(L10n.t("Try again")) { scope.launch { store.loadList() } } }
            }
            items(more.size, key = { more[it].id }) { AreaCard(more[it], isInstalled = false) }
            item {
                Footer(L10n.t("Download a country and Publit plans routes there without a network, with departures and stop search. These are timetable times, without delays and disruptions."))
                Footer(L10n.t("The files come from GitHub, which sees the download but not your searches: those stay on your device."))
            }
        }
    }
}

/** Under a search that failed without a network: where to get the timetable for the next time. */
@Composable
fun OfflineTimetablesHint(onOpen: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().clickable(onClick = onOpen).padding(horizontal = 16.dp, vertical = 14.dp).testTag("offlineTimetablesHint"),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(Icons.Filled.Download, null, Modifier.size(20.dp), tint = ink.ink)
        Text(L10n.t("Download timetables for offline use"), color = ink.ink, fontSize = 17.sp)
    }
}

@Composable
private fun Header(text: String) =
    Text(text, color = LocalInk.current.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 28.dp, top = 8.dp))

@Composable
private fun Footer(text: String) =
    Text(text, color = LocalInk.current.muted, fontSize = 13.sp, modifier = Modifier.padding(start = 28.dp, end = 28.dp, bottom = 6.dp))

/** One country: size, how long it is valid, what is missing, and one key for what can be done with it. */
@Composable
private fun AreaCard(area: OfflineArea, isInstalled: Boolean) {
    val store = OfflineAreaStore
    val ink = LocalInk.current
    val context = LocalContext.current
    val title = area.title()
    val newer = if (isInstalled) store.update(area) else null
    val size = Formatter.formatShortFileSize(context, if (isInstalled) area.unpacked else area.bytes)
    val until = area.lastDay?.takeIf { isInstalled }?.let {
        L10n.f("Valid until %@", it.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(L10n.locale)))
    }
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp).testTag("offlineArea-${area.id}"), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Row(Modifier.padding(start = 16.dp, top = 12.dp, bottom = 12.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(title, color = ink.ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                Text(listOfNotNull(until, size).joinToString(" · "), color = ink.muted, fontSize = 15.sp)
                if (isInstalled && area.hasExpired()) {
                    Text(L10n.t("This timetable has run out."), color = ink.danger, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
                if (area.partial) Text(L10n.t("Some operators are missing: their timetables may not be passed on."), color = ink.muted, fontSize = 13.sp)
                if (isInstalled) {
                    Text(L10n.f("Timetable data: %@", area.sources.joinToString("; ")), color = ink.muted, fontSize = 13.sp, maxLines = 6,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                }
                store.progress[area.id]?.let { share ->
                    LinearProgressIndicator(progress = { share }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp).semantics { contentDescription = title },
                        color = ink.ink, trackColor = ink.fill)
                }
                store.failures[area.id]?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
            }
            when {
                store.isLoading(area) -> IconButton(onClick = { store.cancel(area) }) { Icon(Icons.Filled.Close, L10n.t("Cancel"), tint = ink.muted) }
                isInstalled -> {
                    if (newer != null) SoftButton(L10n.t("Update")) { store.download(newer) }
                    IconButton(onClick = { store.remove(area) }) { Icon(Icons.Filled.Delete, L10n.t("Delete") + ", " + title, tint = ink.muted) }
                }
                else -> SoftButton(L10n.t("Download"), Modifier.testTag("offlineDownload-${area.id}")) { store.download(area) }
            }
        }
    }
}
