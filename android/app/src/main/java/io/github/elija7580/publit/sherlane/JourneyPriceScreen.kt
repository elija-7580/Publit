// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.Fares
import kotlinx.coroutines.CancellationException

/**
 * The trip's legs, from the map's `/__gtapp/journey` handoff. PublitApp sets it before it opens [JourneyPriceScreen].
 * A plain holder: the handoff is one call and the screen reads it once when it opens.
 */
object PendingJourneyLegs {
    @Volatile var json: String? = null
}

private sealed interface PriceState {
    data object Loading : PriceState
    data class Ready(val summary: PriceSummary) : PriceState
    data class Failed(val text: String) : PriceState
}

/**
 * A planned trip priced by `fares/price`: each ticket with its price or "price unknown", the honest total, the "as of"
 * day and how to buy. A failed request is an error with Retry; no price is substituted.
 */
@Composable
fun JourneyPriceScreen(legsJson: String?, onBack: () -> Unit) {
    var attempt by remember { mutableStateOf(0) }
    var state by remember { mutableStateOf<PriceState>(PriceState.Loading) }

    LaunchedEffect(legsJson, attempt) {
        state = PriceState.Loading
        val legs = legsJson?.let { RouteLegs.fromJson(it) }
        state = if (legs == null) {
            PriceState.Failed(L10n.t("This route could not be read, so it cannot be priced."))
        } else {
            try {
                PriceState.Ready(PriceSummary.of(SherlanePricing.price(legs)))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                PriceState.Failed(ApiMessages.of(e, L10n.t("Couldn't check the prices. No price is estimated in their place.")))
            }
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back"))
            }
            Text(L10n.t("Trip prices"), style = MaterialTheme.typography.titleLarge)
        }
        when (val s = state) {
            PriceState.Loading -> CircularProgressIndicator()
            is PriceState.Failed -> {
                Text(s.text)
                Button(onClick = { attempt += 1 }) { Text(L10n.t("Try again")) }
            }
            is PriceState.Ready -> PriceBody(s.summary)
        }
    }
}

@Composable
private fun PriceBody(summary: PriceSummary) {
    if (summary.tickets.isEmpty() && summary.totals.isEmpty()) {
        Text(L10n.t("No ticket price is known for this trip."))
    }
    summary.totals.forEach { total ->
        Text(L10n.t("Total") + ": " + Fares.format(total.amount, total.currency), style = MaterialTheme.typography.titleMedium)
    }
    if (summary.totals.isNotEmpty() && !summary.isComplete) {
        Text(L10n.t("The total leaves out the tickets listed below without a known price."))
    }
    if (summary.unknownCount > 0) Text(L10n.f("%d ticket(s): price unknown", summary.unknownCount))
    if (summary.failedCount > 0) Text(L10n.f("%d ticket(s): the price could not be checked", summary.failedCount))
    summary.tickets.forEach { TicketLine(it) }
    summary.asOf?.let { Text(L10n.f("Prices as of %s", it)) }
    if (summary.buyOptions.isNotEmpty()) {
        Text(L10n.t("How to buy"), style = MaterialTheme.typography.titleSmall)
        summary.buyOptions.forEach { option -> Text(option.noteEn?.takeIf { it.isNotBlank() } ?: option.channel) }
    }
}

@Composable
private fun TicketLine(ticket: PricedTicket) {
    val name = ticket.nameEn.ifBlank { ticket.nameHr }.ifBlank { ticket.schemeName }
    val price = when (ticket.priceState) {
        TicketPriceState.PRICED -> ticket.amount?.let { Fares.format(it, ticket.currency) } ?: L10n.t("Price unknown")
        TicketPriceState.FREE -> L10n.t("Free")
        TicketPriceState.LOOKUP_FAILED -> L10n.t("Couldn't check the price")
        else -> L10n.t("Price unknown")
    }
    Column {
        Text(name, style = MaterialTheme.typography.titleSmall)
        Text(price)
        ticket.priceAsOf?.let { Text(L10n.f("Price as of %s", it)) }
        if (ticket.isStale) Text(L10n.t("This price may be out of date."))
        ticket.priceNoteEn?.takeIf { it.isNotBlank() }?.let { Text(it) }
    }
}

/**
 * The update notice: asks `app/version` once when the screen starts, and shows a dialog when this build is below the
 * latest (dismissable) or below the minimum (not dismissable). A failed check shows nothing.
 */
@Composable
fun UpdateNotice(build: Int) {
    val context = LocalContext.current
    var info by remember { mutableStateOf<AppVersionInfo?>(null) }
    var dismissed by remember { mutableStateOf(false) }
    LaunchedEffect(build) { info = AppUpdates.fetch("android") }

    val decision = AppUpdateRules.decide(build, info)
    if (dismissed || decision == UpdateDecision.NONE) return
    val current = info ?: return
    val text = AppUpdateRules.messageFor(current, L10n.locale.language)
        ?: L10n.t("A new version of Publit is available.")

    if (decision == UpdateDecision.REQUIRED) {
        AlertDialog(
            onDismissRequest = {},
            title = { Text(L10n.t("Update Publit to keep using it")) },
            text = { Text(text) },
            confirmButton = { TextButton(onClick = { openStore(context, current.storeUrl) }) { Text(L10n.t("Update")) } },
        )
    } else {
        AlertDialog(
            onDismissRequest = { dismissed = true },
            title = { Text(L10n.t("Update available")) },
            text = { Text(text) },
            confirmButton = { TextButton(onClick = { openStore(context, current.storeUrl) }) { Text(L10n.t("Update")) } },
            dismissButton = { TextButton(onClick = { dismissed = true }) { Text(L10n.t("Later")) } },
        )
    }
}

private fun openStore(context: Context, url: String?) {
    if (url.isNullOrBlank()) return
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}
