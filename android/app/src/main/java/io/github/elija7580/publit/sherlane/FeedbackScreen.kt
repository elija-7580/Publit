// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
import io.github.elija7580.publit.data.TransitGraphClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Feedback, opened from a station's "report" (the map's `/__gtapp/report`). The station is named on the form when the
 * map gave one; the rider writes the message. A failed send says so and keeps the text.
 */
@Composable
fun FeedbackScreen(stationId: Int?, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var stationName by remember(stationId) { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf("") }
    var sending by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }
    var sent by remember { mutableStateOf(false) }

    LaunchedEffect(stationId) {
        if (stationId != null && stationId > 0) {
            stationName = try {
                TransitGraphClient.get<StationDetail>("stations/$stationId").name
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(L10n.t("Send feedback"), style = MaterialTheme.typography.titleLarge)
        }
        stationName?.let { Text(L10n.f("About %s", it)) }
        OutlinedTextField(
            value = message,
            onValueChange = { message = it.take(2000) },
            modifier = Modifier.fillMaxWidth(),
            label = { Text(L10n.t("What should we know?")) },
            minLines = 4,
        )
        if (sending) CircularProgressIndicator()
        status?.let { Text(it) }
        Button(
            enabled = !sending && !sent && message.isNotBlank(),
            onClick = {
                sending = true
                status = null
                scope.launch {
                    try {
                        SherlaneFeedback.send(message, stationId?.takeIf { it > 0 }, stationName, category = null)
                        sent = true
                        status = L10n.t("Thank you. Your feedback was sent.")
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        status = ApiMessages.of(e, L10n.t("Couldn't send your feedback. Your text is still here; try again."))
                    } finally {
                        sending = false
                    }
                }
            },
        ) { Text(L10n.t("Send")) }
    }
}
