// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.util.Log
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.sherlane.AccountTicketsCard
import io.github.elija7580.publit.sherlane.ReadingCard
import io.github.elija7580.publit.sherlane.ReadingCardKind
import io.github.elija7580.publit.sherlane.ReadingCards
import io.github.elija7580.publit.sherlane.ReadingForm
import io.github.elija7580.publit.sherlane.ReadingMemory
import io.github.elija7580.publit.sherlane.SherlaneShop
import io.github.elija7580.publit.sherlane.ShopScreen
import io.github.elija7580.publit.sherlane.TicketReadings
import io.github.elija7580.publit.tickets.PassStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

private const val TAG_READINGS = "TicketReadings"

/** Where the Tickets tab's account rows lead (routes of the tab's own screens). */
class TicketsTabActions(
    val onWallet: () -> Unit,
    val onBought: () -> Unit,
    val onImported: () -> Unit,
    val onImport: () -> Unit,
    val onOpenReading: (ReadingForm) -> Unit,
)

/**
 * The Tickets tab (owner, 2026-12-09): this phone's wallet of passes, as before, and for a signed-in rider the account's wallet and
 * tickets and the notices of AI readings above it. The Shop sits beside it (My tickets | Shop) only while the business API says the
 * shop is on (`shop/status`), exactly as a3ccb62 decided it: a status that cannot be read hides the shop.
 */
@Composable
fun TicketsTab(store: PassStore, onOpen: (String) -> Unit, onAdd: () -> Unit, onArchive: () -> Unit, onSettings: () -> Unit,
               actions: TicketsTabActions) {
    val signedIn = SherlaneAuth.state.collectAsStateWithLifecycle().value is AuthState.SignedIn
    var shopOn by remember { mutableStateOf(false) }
    var shop by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(signedIn) {
        shopOn = try {
            SherlaneShop.status().enabled
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            false
        }
    }
    val switch: @Composable () -> Unit = {
        BevelSegmented(selection = shop, options = listOf(false to L10n.t("My tickets"), true to L10n.t("Shop")),
            modifier = Modifier.padding(horizontal = 12.dp)) { shop = it }
    }
    if (shop && shopOn) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.padding(vertical = 12.dp)) { switch() }
            Box(Modifier.weight(1f)) { ShopScreen(onBack = { shop = false }) }
        }
        return
    }
    val accountTop: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (shopOn) switch()
            if (signedIn) {
                ReadingNotices(actions.onOpenReading)
                AccountTicketsCard(actions.onWallet, actions.onBought, actions.onImported, actions.onImport)
                Text(L10n.t("On this phone"), color = LocalInk.current.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(start = 28.dp, top = 4.dp))
            }
        }
    }
    PassWalletScreen(store, onOpen, onAdd, onArchive, onSettings, top = if (shopOn || signedIn) accountTop else null)
}

/**
 * The notices of the AI readings of imported tickets (a3ccb62): a ticket ready to check opens the ticket editor with what was read;
 * a failed reading can be read again or dismissed. A list that cannot be read shows no notice (never an old list as current).
 */
@Composable
private fun ReadingNotices(onOpenReading: (ReadingForm) -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val memory = remember { ReadingMemory(context) }
    val scope = rememberCoroutineScope()
    var cards by remember { mutableStateOf<List<ReadingCard>>(emptyList()) }
    var note by remember { mutableStateOf<String?>(null) }
    fun reload() {
        scope.launch {
            cards = try {
                ReadingCards.of(TicketReadings.list(), memory.opened(), memory.dismissed())
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG_READINGS, "reading list failed: ${e.javaClass.simpleName}")
                emptyList()
            }
        }
    }
    LaunchedEffect(Unit) { reload() }
    fun act(block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
                note = null
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG_READINGS, "reading action failed: ${e.javaClass.simpleName}")
                note = L10n.t("Couldn't do that just now. Try again.")
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        note?.let { Text(it, color = ink.danger, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 16.dp)) }
        cards.forEach { card ->
            ReadingNoticeCard(card,
                onOpen = { act {
                    val form = TicketReadings.form(card.blobKey)
                    memory.markOpened(card.blobKey)
                    cards = cards.filterNot { it.blobKey == card.blobKey }
                    onOpenReading(form)
                } },
                onReadAgain = { act { TicketReadings.readAgain(card.blobKey); reload() } },
                onDismiss = { memory.dismiss(card.blobKey); cards = cards.filterNot { it.blobKey == card.blobKey } })
        }
    }
}

@Composable
private fun ReadingNoticeCard(card: ReadingCard, onOpen: () -> Unit, onReadAgain: () -> Unit, onDismiss: () -> Unit) {
    val ink = LocalInk.current
    val ready = card.kind == ReadingCardKind.READY
    val body: @Composable () -> Unit = {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("AI", color = ink.onInk, fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.background(ink.ink, RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 2.dp))
                Spacer(Modifier.width(8.dp))
                Text(if (ready) L10n.t("Your ticket is ready to check") else L10n.t("We couldn't read your ticket"), fontWeight = FontWeight.SemiBold)
            }
            if (ready) Text(L10n.t("Read by AI, check it before you travel"), color = ink.muted, fontSize = 14.sp)
            if (!ready) Row {
                TextButton(onClick = onReadAgain) { Text(L10n.t("Read again")) }
                TextButton(onClick = onDismiss) { Text(L10n.t("Dismiss")) }
            }
        }
    }
    val modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp)
    if (ready) Surface(onClick = onOpen, modifier = modifier, shape = RoundedCornerShape(14.dp), color = ink.surface) { body() }
    else Surface(modifier = modifier, shape = RoundedCornerShape(14.dp), color = ink.surface) { body() }
}
