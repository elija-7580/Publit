// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.InstalledPack
import io.github.elija7580.publit.data.MapPackEntry
import io.github.elija7580.publit.data.MapPacks
import io.github.elija7580.publit.data.OfflineMaps
import io.github.elija7580.publit.data.PackStatus
import io.github.elija7580.publit.data.TransitGraphClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Settings → Data → Offline maps (OfflineMapsView on iOS): the countries of the map's catalogue with their size and build
 * date; per country Download, Update (when the catalogue's is newer) and Delete; the progress of a download with Cancel; the
 * space the packs use. A catalogue that cannot be loaded is said, with Try again; the packs on the phone stay listed.
 */
@Composable
fun OfflineMapsScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val installed by OfflineMaps.installed.collectAsStateWithLifecycle()
    val downloads by OfflineMaps.downloads.collectAsStateWithLifecycle()
    var catalogue by remember { mutableStateOf<List<MapPackEntry>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var attempt by remember { mutableIntStateOf(0) }
    var deleting by remember { mutableStateOf<InstalledPack?>(null) }
    LaunchedEffect(attempt) {
        error = null
        try {
            val body = TransitGraphClient.getBytes("map/packs")
            catalogue = withContext(Dispatchers.Default) { MapPacks.parseCatalogue(body.decodeToString()) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            error = ApiMessages.of(e, L10n.t("The list of offline maps could not be loaded."))
        }
    }
    val used = remember(installed, downloads.isEmpty()) { OfflineMaps.spaceUsed() }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
            Text(L10n.t("Offline maps"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp), contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = 24.dp)) {
            item {
                Column(Modifier.padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(L10n.t("Offline maps are used only when your phone has no connection. They show the map and the timetable, never live times."),
                        color = ink.muted, fontSize = 13.sp)
                    Text(L10n.f("Space used: %@", android.text.format.Formatter.formatShortFileSize(context, used)), color = ink.muted, fontSize = 13.sp)
                }
            }
            val list = catalogue
            when {
                error != null -> item {
                    EmptyState(L10n.t("Couldn't load the offline maps"), Icons.Filled.Warning, error) {
                        SoftButton(L10n.t("Try again")) { attempt++ }
                    }
                }
                list == null -> item { Row(Modifier.fillMaxWidth().padding(24.dp), horizontalArrangement = Arrangement.Center) { LogoLoader() } }
                list.isEmpty() && installed.isEmpty() -> item {
                    EmptyState(L10n.t("No offline maps yet"), Icons.Filled.Map, L10n.t("Offline maps are not available yet."))
                }
            }
            // Every country of the catalogue, and every pack on the phone the catalogue no longer lists (it can still go).
            val rows = (list.orEmpty().map { it.id to it } + installed.filter { p -> list.orEmpty().none { it.id == p.id } }.map { it.id to null })
            items(rows, key = { it.first }) { (id, entry) ->
                PackRow(entry, installed.firstOrNull { it.id == id }, downloads[id], onDelete = { deleting = it })
            }
        }
    }
    deleting?.let { pack ->
        AlertDialog(onDismissRequest = { deleting = null },
            title = { Text(L10n.f("Delete the offline map of %@?", pack.displayName)) },
            confirmButton = { TextButton({ OfflineMaps.delete(pack.id); deleting = null }) { Text(L10n.t("Delete"), color = ink.danger) } },
            dismissButton = { TextButton({ deleting = null }) { Text(L10n.t("Cancel"), color = ink.ink) } })
    }
}

@Composable
private fun PackRow(entry: MapPackEntry?, installed: InstalledPack?, download: io.github.elija7580.publit.data.PackDownload?, onDelete: (InstalledPack) -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val status = MapPacks.status(entry, installed)
    val name = entry?.displayName?.takeIf { it.isNotBlank() } ?: installed?.displayName ?: entry?.id ?: installed?.id ?: ""
    fun size(bytes: Long) = android.text.format.Formatter.formatShortFileSize(context, bytes)
    InkCard {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(name, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            // What the row offers: the catalogue's sizes and build date, else what is on the phone.
            val mapBytes = entry?.takeIf { it.mapDownloadable }?.sizeBytes ?: installed?.mapSizeBytes
            val scheduleBytes = entry?.takeIf { it.scheduleDownloadable }?.scheduleSizeBytes ?: installed?.scheduleSizeBytes
            val parts = listOfNotNull(mapBytes?.let { L10n.f("Map %@", size(it)) }, scheduleBytes?.let { L10n.f("Timetable %@", size(it)) })
            if (parts.isNotEmpty()) Text(parts.joinToString(" · "), color = ink.muted, fontSize = 13.sp)
            (entry?.mapBuilt ?: entry?.scheduleBuilt ?: installed?.mapBuilt ?: installed?.scheduleBuilt)?.let {
                Text(L10n.f("Built %@", OfflinePackText.date(it)), color = ink.muted, fontSize = 13.sp)
            }
            when {
                download != null && download.running -> DownloadProgress(download.done, download.total) { OfflineMaps.cancel(download.id) }
                else -> {
                    download?.error?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        when (status) {
                            PackStatus.AVAILABLE -> SoftButton(L10n.t("Download")) { OfflineMaps.download(entry!!) }
                            PackStatus.UPDATE_AVAILABLE -> InkButton(L10n.t("Update")) { OfflineMaps.download(entry!!) }
                            PackStatus.INSTALLED -> Text(L10n.t("Downloaded"), color = ink.live, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            PackStatus.NOT_AVAILABLE -> Text(L10n.t("Not available yet"), color = ink.muted, fontSize = 14.sp)
                        }
                        if (installed != null) TextButton({ onDelete(installed) }) { Text(L10n.t("Delete"), color = ink.danger) }
                    }
                }
            }
        }
    }
}
