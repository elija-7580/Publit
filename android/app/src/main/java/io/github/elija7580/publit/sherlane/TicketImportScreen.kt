// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Ticket import: a photo or PDF of a ticket is sent to the account, which reads it. The rider first says whether the AI may
 * read tickets (the consent is kept on the account and on the phone). The reading then runs in the background and a
 * notification says when it is ready; the ticket is checked in the app before it is used.
 */
@Composable
fun TicketImportScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var consent by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        try {
            consent = TicketReadingConsent.status().allowed == true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            status = ApiMessages.of(e, L10n.t("Couldn't load your choice. Check your connection."))
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        busy = true
        status = null
        scope.launch {
            try {
                val type = context.contentResolver.getType(uri) ?: "application/octet-stream"
                if (type != "application/pdf" && !type.startsWith("image/")) {
                    status = L10n.t("Pick a photo or a PDF of the ticket.")
                    return@launch
                }
                // A file that cannot be opened is not a lost connection: it says so in its own words.
                val bytes = runCatching { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }.getOrNull()
                    ?: throw TicketImport.FileRefused(L10n.t("This file could not be read."))
                val name = uri.lastPathSegment?.substringAfterLast('/') ?: "ticket"
                val answer = TicketImport.upload(name, type, bytes)
                TicketReadingWatch.watch(context, answer.blobKey)
                status = L10n.t("Sent. We'll notify you when the ticket is read.")
            } catch (e: CancellationException) {
                throw e
            } catch (e: TicketImport.FileRefused) {
                status = e.message
            } catch (e: Exception) {
                status = ApiMessages.of(e, L10n.t("Couldn't send the ticket. Check your connection and try again."))
            } finally {
                busy = false
            }
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(L10n.t("Add a ticket from a photo or PDF"), style = MaterialTheme.typography.titleLarge)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(
                checked = consent,
                onCheckedChange = { next ->
                    scope.launch {
                        try {
                            TicketReadingConsent.set(next)
                            consent = next
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            status = ApiMessages.of(e, L10n.t("Couldn't save your choice. Try again."))
                        }
                    }
                },
            )
            Text(L10n.t("Let the AI read my tickets to fill them in. Without this, the ticket is only stored."))
        }
        Button(enabled = !busy, onClick = { picker.launch(arrayOf("image/*", "application/pdf")) }) {
            Text(L10n.t("Choose a photo or PDF"))
        }
        if (busy) CircularProgressIndicator()
        status?.let { Text(it) }
    }
}
