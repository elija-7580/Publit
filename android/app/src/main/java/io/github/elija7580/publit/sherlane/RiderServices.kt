// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.collectAsState
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import kotlinx.coroutines.CancellationException

/**
 * The rider's account services, listed in the account area for a signed-in rider: usual routes, the ticket import, feedback,
 * and the shop only while the business API says the shop is on. Each row opens its screen through [onOpen] (a route name).
 */
@Composable
fun RiderServicesCard(onOpen: (String) -> Unit) {
    val signedIn = SherlaneAuth.state.collectAsState().value is AuthState.SignedIn
    var shopOn by remember { mutableStateOf(false) }
    LaunchedEffect(signedIn) {
        shopOn = if (!signedIn) false else try {
            SherlaneShop.status().enabled
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            false
        }
    }
    if (!signedIn) return
    Column {
        TextButton(onClick = { onOpen("usual") }) { Text(L10n.t("Usual routes")) }
        TextButton(onClick = { onOpen("importtickets") }) { Text(L10n.t("Add a ticket from a photo or PDF")) }
        if (shopOn) TextButton(onClick = { onOpen("shop") }) { Text(L10n.t("Shop")) }
        TextButton(onClick = { onOpen("feedback?station=0") }) { Text(L10n.t("Send feedback")) }
    }
}
