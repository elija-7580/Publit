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
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.Fares
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.time.LocalDate

/**
 * The shop: from and to (each a place from the search), today's date, one adult. Results are the sellers' offers; one is
 * booked as a sandbox order when the shop allows buying. The screen is only reached from the account area, and only while
 * the shop is switched on ([SherlaneShop.status]).
 */
@Composable
fun ShopScreen(onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var shop by remember { mutableStateOf<ShopStatus?>(null) }
    var from by remember { mutableStateOf("") }
    var to by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var offers by remember { mutableStateOf<List<ShopOfferDto>>(emptyList()) }
    var chosen by remember { mutableStateOf<ShopOfferDto?>(null) }
    var givenName by remember { mutableStateOf("") }
    var familyName by remember { mutableStateOf("") }
    var order by remember { mutableStateOf<ShopOrderDto?>(null) }

    LaunchedEffect(Unit) {
        shop = try {
            SherlaneShop.status()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            ShopStatus(enabled = false)
        }
    }

    Column(
        modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = L10n.t("Back")) }
            Text(L10n.t("Shop"), style = MaterialTheme.typography.titleLarge)
        }
        val status = shop
        if (status == null) {
            CircularProgressIndicator()
            return@Column
        }
        if (!status.enabled) {
            Text(L10n.t("The shop is not open yet."))
            return@Column
        }

        OutlinedTextField(value = from, onValueChange = { from = it.take(100) }, label = { Text(L10n.t("From")) }, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = to, onValueChange = { to = it.take(100) }, label = { Text(L10n.t("To")) }, modifier = Modifier.fillMaxWidth())
        Text(L10n.f("Travel date: %@", LocalDate.now().toString()))
        Button(
            enabled = !busy && from.isNotBlank() && to.isNotBlank(),
            onClick = {
                busy = true
                message = null
                chosen = null
                order = null
                scope.launch {
                    try {
                        val fromPlace = SherlaneShop.places(from).firstOrNull()
                        val toPlace = SherlaneShop.places(to).firstOrNull()
                        if (fromPlace == null || toPlace == null) {
                            offers = emptyList()
                            message = L10n.t("No stop was found for one of the places.")
                        } else {
                            offers = SherlaneShop.search(fromPlace.globalId, toPlace.globalId, LocalDate.now().toString())
                            if (offers.isEmpty()) message = L10n.t("No offers for this trip today.")
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        offers = emptyList()
                        message = ApiMessages.of(e, L10n.t("The search failed. Check your connection, sign in, and try again."))
                    } finally {
                        busy = false
                    }
                }
            },
        ) { Text(L10n.t("Search")) }
        if (busy) CircularProgressIndicator()
        message?.let { Text(it) }

        offers.forEach { offer ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                val price = offer.price
                val priceText = when {
                    price != null && price.currency.isNotBlank() -> Fares.format(price.amount, price.currency)
                    else -> offer.priceProblem?.takeIf { it.isNotBlank() } ?: L10n.t("Price unknown")
                }
                Text(
                    listOfNotNull(offer.sellerName.ifBlank { null }, offer.carrierName, if (offer.sandbox) L10n.t("Test sale") else null)
                        .joinToString(" · "),
                )
                Text(priceText, style = MaterialTheme.typography.titleSmall)
                offer.departure?.let { Text(L10n.f("Departs %@", it)) }
                if (status.buyingEnabled) {
                    TextButton(onClick = { chosen = offer; order = null }) { Text(L10n.t("Book this")) }
                }
            }
        }

        val picked = chosen
        if (picked != null) {
            Text(L10n.t("Traveller"), style = MaterialTheme.typography.titleSmall)
            OutlinedTextField(value = givenName, onValueChange = { givenName = it.take(100) }, label = { Text(L10n.t("Given name")) }, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(value = familyName, onValueChange = { familyName = it.take(100) }, label = { Text(L10n.t("Family name")) }, modifier = Modifier.fillMaxWidth())
            Button(
                enabled = !busy && givenName.isNotBlank() && familyName.isNotBlank(),
                onClick = {
                    busy = true
                    message = null
                    scope.launch {
                        try {
                            order = SherlaneShop.book(picked.offerRef, givenName, familyName)
                            chosen = null
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            message = ApiMessages.of(e, L10n.t("The booking failed. Nothing was paid. Try again."))
                        } finally {
                            busy = false
                        }
                    }
                },
            ) { Text(L10n.t("Book")) }
            OutlinedButton(onClick = { chosen = null }) { Text(L10n.t("Cancel")) }
        }

        order?.let { o ->
            Text(L10n.f("Order %lld: %@", o.id, L10n.t(ShopOrderStates.label(o.status))), style = MaterialTheme.typography.titleSmall)
            o.bookingReference?.let { Text(L10n.f("Booking reference: %@", it)) }
            o.failureCode?.let { Text(L10n.f("Not booked: %@", it)) }
            o.documents.forEach { d -> d.barcodeData?.let { Text(L10n.f("Ticket code: %@", it)) } }
            OutlinedButton(
                enabled = !busy,
                onClick = {
                    busy = true
                    scope.launch {
                        try {
                            order = SherlaneShop.order(o.id)
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            message = ApiMessages.of(e, L10n.t("Couldn't read the order. Try again."))
                        } finally {
                            busy = false
                        }
                    }
                },
            ) { Text(L10n.t("Check the order")) }
        }
    }
}
