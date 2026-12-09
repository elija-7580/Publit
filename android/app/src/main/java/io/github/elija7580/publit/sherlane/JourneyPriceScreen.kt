// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.Fares
import io.github.elija7580.publit.ui.EmptyState
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.SoftButton
import kotlinx.coroutines.CancellationException

/**
 * The legs of an account journey to price on [JourneyPriceScreen] (a trip saved on the account from another phone, which
 * this phone cannot open as a planned trip). PublitApp sets it before it opens the screen; the screen reads it once.
 */
object PendingJourneyLegs {
    @Volatile var json: String? = null
    @Volatile var title: String? = null
}

private sealed interface PriceState {
    data object Loading : PriceState
    data class Ready(val summary: PriceSummary) : PriceState
    data class Failed(val text: String) : PriceState
}

/**
 * A route's ticket prices from `fares/price`, as a card in the trip's detail: each ticket with its price or "price unknown",
 * the honest total, the "as of" day and how to buy. A failed request says so with Try again; no price is put in its place.
 */
@Composable
fun JourneyPriceCard(legs: List<RouteLeg>, modifier: Modifier = Modifier) {
    var attempt by remember { mutableStateOf(0) }
    var state by remember(legs) { mutableStateOf<PriceState>(PriceState.Loading) }
    LaunchedEffect(legs, attempt) {
        state = PriceState.Loading
        state = try {
            PriceState.Ready(PriceSummary.of(SherlanePricing.price(legs)))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            PriceState.Failed(ApiMessages.of(e, L10n.t("Couldn't check the prices. No price is estimated in their place.")))
        }
    }
    InkCard(modifier) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L10n.t("Ticket prices"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            when (val s = state) {
                PriceState.Loading -> LogoLoader(size = 32.dp, modifier = Modifier.fillMaxWidth())
                is PriceState.Failed -> {
                    Text(s.text, color = LocalInk.current.danger, fontSize = 15.sp)
                    SoftButton(L10n.t("Try again"), onClick = { attempt += 1 })
                }
                is PriceState.Ready -> PriceBody(s.summary)
            }
        }
    }
}

/**
 * An account journey priced on its own page (a trip from the account that is not saved on this phone). The legs come from
 * [PendingJourneyLegs]; legs that cannot be read are said, never priced by guess.
 */
@Composable
fun JourneyPriceScreen(legsJson: String?, title: String?, onBack: () -> Unit) {
    val legs = remember(legsJson) { legsJson?.let { RouteLegs.fromJson(it) } }
    Column(Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()).padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.padding(horizontal = 4.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(title?.takeIf { it.isNotBlank() } ?: L10n.t("Trip prices"), fontWeight = FontWeight.Bold, fontSize = 20.sp)
        }
        if (legs == null) {
            EmptyState(L10n.t("Trip prices"), Icons.Filled.ConfirmationNumber, L10n.t("This route could not be read, so it cannot be priced."))
        } else {
            legs.filter { it.isTransit }.forEach { leg ->
                val line = listOfNotNull(leg.routeShortName ?: leg.tripShortName, leg.fromStopName ?: leg.fromName, leg.toStopName ?: leg.toName)
                Text(line.joinToString(" · "), color = LocalInk.current.muted, modifier = Modifier.padding(horizontal = 16.dp))
            }
            JourneyPriceCard(legs)
        }
    }
}

@Composable
private fun PriceBody(summary: PriceSummary) {
    val ink = LocalInk.current
    val uri = LocalUriHandler.current
    if (summary.tickets.isEmpty() && summary.totals.isEmpty()) {
        Text(L10n.t("No ticket price is known for this trip."), color = ink.muted)
    }
    summary.totals.forEach { total ->
        Text(L10n.t("Total") + ": " + Fares.format(total.amount, total.currency), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
    }
    if (summary.totals.isNotEmpty() && !summary.isComplete) {
        Text(L10n.t("The total leaves out the tickets listed below without a known price."), color = ink.muted, fontSize = 14.sp)
    }
    if (summary.unknownCount > 0) Text(L10n.f("%lld ticket(s): price unknown", summary.unknownCount), fontSize = 14.sp)
    if (summary.failedCount > 0) Text(L10n.f("%lld ticket(s): the price could not be checked", summary.failedCount), color = ink.danger, fontSize = 14.sp)
    summary.tickets.forEach { TicketLine(it) }
    summary.asOf?.let { Text(L10n.f("Prices as of %@", it), color = ink.muted, fontSize = 13.sp) }
    if (summary.buyOptions.isNotEmpty()) {
        Text(L10n.t("How to buy"), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
        summary.buyOptions.forEach { option ->
            val label = option.noteEn?.takeIf { it.isNotBlank() } ?: option.channel
            val url = option.url?.takeIf { it.startsWith("https://") }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(label, fontSize = 14.sp, modifier = Modifier.weight(1f))
                if (url != null) {
                    Spacer(Modifier.width(8.dp))
                    SoftButton(L10n.t("Open"), onClick = { runCatching { uri.openUri(url) } })
                }
            }
        }
    }
}

@Composable
private fun TicketLine(ticket: PricedTicket) {
    val ink = LocalInk.current
    val name = ticket.nameEn.ifBlank { ticket.nameHr }.ifBlank { ticket.schemeName }
    val price = when (ticket.priceState) {
        TicketPriceState.PRICED -> ticket.amount?.let { Fares.format(it, ticket.currency) } ?: L10n.t("Price unknown")
        TicketPriceState.FREE -> L10n.t("Free")
        TicketPriceState.LOOKUP_FAILED -> L10n.t("Couldn't check the price")
        else -> L10n.t("Price unknown")
    }
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(name, fontWeight = FontWeight.Medium, fontSize = 15.sp, modifier = Modifier.weight(1f))
            Text(price, fontWeight = FontWeight.SemiBold, fontSize = 15.sp,
                color = if (ticket.priceState == TicketPriceState.LOOKUP_FAILED) ink.danger else ink.ink)
        }
        ticket.operatorLabel?.takeIf { it.isNotBlank() }?.let { Text(it, color = ink.muted, fontSize = 13.sp) }
        ticket.priceAsOf?.let { Text(L10n.f("Price as of %@", it), color = ink.muted, fontSize = 13.sp) }
        if (ticket.isStale) Text(L10n.t("This price may be out of date."), color = ink.muted, fontSize = 13.sp)
        ticket.priceNoteEn?.takeIf { it.isNotBlank() }?.let { Text(it, color = ink.muted, fontSize = 13.sp) }
    }
}
