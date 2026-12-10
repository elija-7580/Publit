// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.CloudDone
import androidx.compose.material.icons.filled.CloudUpload
import androidx.compose.material.icons.filled.Description
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.SoftButton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * A ticket and the Sherlane account (signed in only; PassAccountSection on iOS): whether the ticket is on the account, and the
 * AI reading. The AI reads a ticket only when the rider switched it on and asks for this ticket, before it goes to the account;
 * the rider checks what it read ([onCheck] opens the editor) before anything is saved. Pasted text is read by the account only
 * for a ticket already on it.
 */
@Composable
fun PassAccountSection(store: PassStore, pass: TicketPass, onCheck: (TicketPass) -> Unit) {
    val auth by SherlaneAuth.state.collectAsStateWithLifecycle()
    if (auth !is AuthState.SignedIn) return
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    val context = androidx.compose.ui.platform.LocalContext.current
    val linked by AccountSync.passesOnAccount.collectAsStateWithLifecycle()
    val onAccount = pass.id in linked
    var consent by remember { mutableStateOf(false) }
    var reading by remember { mutableStateOf<TicketReadingItem?>(null) }
    var working by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var pasting by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        consent = try { TicketReadingConsent.status().let { it.available && it.allowed == true } } catch (e: CancellationException) { throw e } catch (e: Exception) { false }
    }
    // Asks the account about the reading every few seconds while this page is open. A reading the account no longer lists is
    // over: the ticket syncs as Publit read it.
    LaunchedEffect(pass.readingKey, pass.readingChecked) {
        val key = pass.readingKey
        if (key == null || pass.readingChecked == true) { reading = null; return@LaunchedEffect }
        while (true) {
            try {
                val match = TicketReadings.list().firstOrNull { it.blobKey == key }
                if (match == null) { store.forgetReading(pass.id); return@LaunchedEffect }
                reading = match
                if (match.state != "Waiting") return@LaunchedEffect
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Offline for a moment: ask again.
            }
            delay(5_000)
        }
    }

    fun ask() = scope.launch {
        val file = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { store.accountFile(pass) }
        if (file == null) { message = L10n.t("This ticket's file is too large for your account."); return@launch }
        working = true
        try {
            val upload = TicketImport.upload(file.name, file.mime, file.bytes, asyncReading = true)
            if (upload.isWaiting) {
                store.pass(pass.id)?.let { store.update(it.copy(readingKey = upload.blobKey, readingChecked = null)) }
                // A notification says when it is ready, also after this page is closed.
                TicketReadingWatch.watch(context, upload.blobKey)
                message = null
            } else {
                message = L10n.t("The AI does not read this file. It stays as Publit read it.")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: TicketImport.FileRefused) {
            message = e.message
        } catch (e: Exception) {
            message = ApiMessages.of(e)
        } finally {
            working = false
        }
    }

    fun open() = scope.launch {
        val key = pass.readingKey ?: return@launch
        working = true
        try {
            val form = TicketReadings.form(key)
            val draft = form.fields?.let { TicketMapping.apply(it, pass) } ?: pass
            onCheck(draft.copy(readingChecked = true))
        } catch (e: CancellationException) {
            throw e
        } catch (e: ApiProblem) {
            if (e.status == 404) store.forgetReading(pass.id) else message = ApiMessages.of(e)
        } catch (e: Exception) {
            message = ApiMessages.of(e)
        } finally {
            working = false
        }
    }

    fun again() = scope.launch {
        val key = pass.readingKey ?: return@launch
        working = true
        try {
            TicketReadings.readAgain(key)
            reading = TicketReadingItem(blobKey = key, state = "Waiting")
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            message = ApiMessages.of(e)
        } finally {
            working = false
        }
    }

    Column(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(if (onAccount) Icons.Filled.CloudDone else Icons.Filled.CloudUpload, null, Modifier.size(18.dp))
            Text("  " + L10n.t(if (onAccount) "On your Sherlane account" else "Not on your account yet"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
        }
        val key = pass.readingKey
        if (key != null) {
            when (reading?.state) {
                READING_READY -> {
                    InkButton(L10n.t("Check what the AI read"), Modifier.fillMaxWidth(), enabled = !working, icon = Icons.Filled.CheckCircle) { open() }
                    SoftButton(L10n.t("Keep it as it is"), Modifier.fillMaxWidth()) { store.forgetReading(pass.id) }
                }
                READING_FAILED -> {
                    Text(L10n.t("The AI could not read this ticket."), fontSize = 15.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SoftButton(L10n.t("Read again"), enabled = !working) { again() }
                        SoftButton(L10n.t("Keep it as it is")) { store.forgetReading(pass.id) }
                    }
                }
                else -> if (pass.readingChecked == true) {
                    Text(L10n.t("Checked. It goes to your account with the next sync."), color = ink.muted, fontSize = 13.sp)
                } else {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                        Text(L10n.t("The AI is reading this ticket…"), color = ink.muted, fontSize = 15.sp, modifier = Modifier.weight(1f))
                        SoftButton(L10n.t("Stop waiting")) { store.forgetReading(pass.id) }
                    }
                }
            }
        } else if (consent && !onAccount && (pass.document != null || pass.originalFile != null)) {
            SoftButton(L10n.t("Read this ticket with AI"), Modifier.fillMaxWidth(), enabled = !working, icon = Icons.Filled.AutoAwesome) { ask() }
            Text(L10n.t("The file goes to your Sherlane account and is read by an AI service. You check what it read before it is saved."),
                color = ink.muted, fontSize = 13.sp)
        }
        if (onAccount) SoftButton(L10n.t("Read pasted text with your account"), Modifier.fillMaxWidth(), icon = Icons.Filled.Description) { pasting = true }
        message?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
    }

    if (pasting) PassPasteTextDialog(pass, onDismiss = { pasting = false }) { draft -> pasting = false; onCheck(draft) }
}

/** Paste a ticket's text (an SMS, a confirmation) for the account to read (`importedtickets/extract-text`); checked before saving. */
@Composable
private fun PassPasteTextDialog(pass: TicketPass, onDismiss: () -> Unit, onRead: (TicketPass) -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var working by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(L10n.t("Read pasted text")) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(text, { text = it.take(20_000) }, Modifier.fillMaxWidth().heightIn(min = 140.dp), label = { Text(L10n.t("Ticket text")) })
                Text(L10n.t("Your Sherlane account reads the text. Nothing is saved until you check it, and the changes stay on this iPhone.")
                    .replace("iPhone", "Android"), color = ink.muted, fontSize = 13.sp)
                message?.let { Text(it, color = ink.danger, fontSize = 13.sp) }
            }
        },
        confirmButton = {
            TextButton(enabled = !working && text.isNotBlank(), onClick = {
                scope.launch {
                    working = true
                    try {
                        onRead(TicketMapping.apply(AccountTicketService.extractText(text.trim()), pass))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        message = ApiMessages.of(e)
                    } finally {
                        working = false
                    }
                }
            }) { Text(L10n.t("Read")) }
        },
        dismissButton = { TextButton(onDismiss) { Text(L10n.t("Cancel")) } },
    )
}
