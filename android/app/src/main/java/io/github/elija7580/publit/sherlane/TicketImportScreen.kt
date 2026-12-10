// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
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
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.ui.LocalInk
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Reading tickets with AI (owner, 2026-12-10): only the rider's choice, kept on the account. Tickets are imported and read on this
 * phone (Tickets → Add); with this on, a ticket that has a file can also be read by the account's AI from the ticket's page, before
 * it goes to the account. Nothing is uploaded from here.
 */
@Composable
fun TicketImportScreen(onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var consent by remember { mutableStateOf(false) }
    var available by remember { mutableStateOf(true) }
    var loaded by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        try {
            val answer = TicketReadingConsent.status()
            available = answer.available
            consent = answer.allowed == true
            loaded = true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            status = ApiMessages.of(e, L10n.t("Couldn't load this setting just now."))
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(L10n.t("Read tickets with AI"), style = MaterialTheme.typography.titleLarge)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(L10n.t("Read tickets with AI"), Modifier.weight(1f))
            Switch(
                checked = consent,
                enabled = loaded && available,
                onCheckedChange = { next ->
                    scope.launch {
                        try {
                            TicketReadingConsent.set(next)
                            consent = next
                            status = null
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            status = ApiMessages.of(e, L10n.t("Couldn't save your choice. Try again."))
                        }
                    }
                },
            )
        }
        if (loaded && !available) Text(L10n.t("Reading tickets with AI is not offered right now."), color = LocalInk.current.muted)
        Text(
            L10n.t("Publit reads your tickets on this iPhone. With this on, you can also ask your Sherlane account to read a ticket that is on your account; the file is then read by an AI service. Off, no ticket is read by AI.")
                .replace("iPhone", "Android"),
            color = LocalInk.current.muted,
        )
        status?.let { Text(it, color = LocalInk.current.danger) }
    }
}
