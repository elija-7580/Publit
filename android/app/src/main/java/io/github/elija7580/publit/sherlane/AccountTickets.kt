// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.Fares
import io.github.elija7580.publit.data.SherlaneClient
import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.tickets.TicketRecognizer
import io.github.elija7580.publit.ui.EmptyState
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.SoftButton
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneOffset

// The account's wallet, payments and tickets in the Tickets tab (owner, 2026-12-09). a3ccb62 had no screen for them; these are built
// from SherlaneAPI's contracts (`wallet`, `tickets`, `importedtickets`). Every list says when it could not be read, with Try again, and
// an empty list says it is empty.

/** `WalletTransactionResponse`. [type] is the server's enum as its number: Deposit, Withdrawal, TicketPurchase, Refund, Hold, Release. */
@Serializable
data class WalletTransactionDto(
    val id: Int = 0,
    val amount: Double = 0.0,
    val type: Int = 0,
    val description: String? = null,
    val createdAt: String = "",
    val currency: String = "",
)

/** `WalletResponse`. */
@Serializable
data class WalletDto(
    val balance: Double = 0.0,
    val reserved: Double = 0.0,
    val available: Double = 0.0,
    val currency: String = "",
    val recentTransactions: List<WalletTransactionDto> = emptyList(),
)

/** `TicketResponse`, a ticket bought through Sherlane. [format]: QR, Barcode, PDF, NFC, Reference; [status]: Active, Used, Expired, Cancelled, Refunded. */
@Serializable
data class BoughtTicketDto(
    val id: Int = 0,
    val purchaseId: Int = 0,
    val externalTicketId: String? = null,
    val format: Int = 0,
    val data: String = "",
    val validFrom: String? = null,
    val validTo: String? = null,
    val status: Int = 0,
    val journeyId: Int? = null,
)

/** `ImportedTicketResponse`, the fields the list shows. [status]: Active, Used, Expired, Cancelled; [source]: Manual, Photo, Pdf, QrScan, PkPass, Calendar, Text, Email. */
@Serializable
data class ImportedTicketDto(
    val id: Int = 0,
    val operatorNameSnapshot: String? = null,
    val ticketName: String? = null,
    val routeDescription: String? = null,
    val originName: String? = null,
    val destinationName: String? = null,
    val price: Double? = null,
    val currency: String? = null,
    val validFrom: String? = null,
    val validTo: String? = null,
    val status: Int = 0,
    val source: Int = 0,
)

@Serializable
data class PagedImportedTickets(val data: List<ImportedTicketDto> = emptyList(), val total: Int = 0, val hasNextPage: Boolean = false)

/** What the account holds for the Tickets tab. A wallet the server has not made yet is null (absence, not a failure). */
object AccountTickets {
    suspend fun wallet(): WalletDto? = try {
        SherlaneClient.get<WalletDto>("wallet")
    } catch (e: ApiProblem) {
        if (e.status == 404) null else throw e
    }

    suspend fun bought(): List<BoughtTicketDto> = SherlaneClient.get<List<BoughtTicketDto>>("tickets")

    /** The first page of imported tickets (up to 100) and whether there are more than shown. */
    suspend fun imported(): PagedImportedTickets =
        SherlaneClient.get<PagedImportedTickets>("importedtickets", mapOf("page" to "1", "perPage" to "100"))

    fun transactionTitle(type: Int): String = when (type) {
        0 -> L10n.t("Top-up")
        1 -> L10n.t("Withdrawal")
        2 -> L10n.t("Ticket purchase")
        3 -> L10n.t("Refund")
        4 -> L10n.t("Held for a booking")
        5 -> L10n.t("Hold released")
        else -> L10n.t("Payment")
    }

    fun boughtStatus(status: Int): String = when (status) {
        0 -> L10n.t("Active")
        1 -> L10n.t("Used")
        2 -> L10n.t("Expired")
        3 -> L10n.t("Cancelled")
        4 -> L10n.t("Refunded")
        else -> ""
    }

    fun importedStatus(status: Int): String = boughtStatus(status).takeIf { status in 0..3 }.orEmpty()

    /** A server time (UTC, with or without its "Z") as the viewer's time; null when it cannot be read. */
    fun instantOf(text: String?): Instant? = text?.takeIf { it.isNotBlank() }?.let { t ->
        runCatching { Instant.parse(t) }.getOrNull() ?: runCatching { LocalDateTime.parse(t).toInstant(ZoneOffset.UTC) }.getOrNull()
    }

    /** An event time on the viewer's clock ("12 Dec, 10:05"), as the account recorded it. */
    fun dateTime(text: String?): String? = instantOf(text)?.let { Fmt.dayLabel(it) + ", " + Fmt.time(it) }
}

/** One state of a list read from the account. */
private sealed class Load<out T> {
    object Loading : Load<Nothing>()
    data class Ready<T>(val value: T) : Load<T>()
    data class Failed(val text: String) : Load<Nothing>()
}

@Composable
private fun <T> rememberLoad(key: Int, generic: String, read: suspend () -> T): Load<T> {
    var state by remember { mutableStateOf<Load<T>>(Load.Loading) }
    LaunchedEffect(key) {
        state = Load.Loading
        state = try {
            Load.Ready(read())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Load.Failed(ApiMessages.of(e, generic))
        }
    }
    return state
}

/**
 * The account part of the Tickets tab (signed in only): the wallet's balance, the bought and imported tickets, and the choice to read
 * tickets with AI. Tickets themselves are added on this phone and copied to the account by the sync (owner, 2026-12-10).
 * Each row opens its page. A wallet the account does not have yet is said as such.
 */
@Composable
fun AccountTicketsCard(onWallet: () -> Unit, onBought: () -> Unit, onImported: () -> Unit, onImport: () -> Unit) {
    val ink = LocalInk.current
    var attempt by remember { mutableIntStateOf(0) }
    val wallet = rememberLoad(attempt, L10n.t("Couldn't load your wallet. Check your connection and try again.")) { AccountTickets.wallet() }
    InkCard {
        Row(Modifier.fillMaxWidth().clickable(onClick = onWallet).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.AccountBalanceWallet, null, Modifier.size(20.dp))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(L10n.t("Wallet"), fontWeight = FontWeight.SemiBold)
                when (wallet) {
                    Load.Loading -> Text(L10n.t("Loading…"), color = ink.muted, fontSize = 13.sp)
                    is Load.Failed -> Text(wallet.text, color = ink.danger, fontSize = 13.sp)
                    is Load.Ready -> Text(wallet.value?.let { w -> L10n.f("Available: %@", Fares.format(w.available, w.currency)) }
                        ?: L10n.t("No wallet on your account yet"), color = ink.muted, fontSize = 13.sp)
                }
            }
            if (wallet is Load.Failed) SoftButtonSmall(L10n.t("Try again")) { attempt += 1 }
            else Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
        }
        HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
        AccountRow(Icons.Filled.ConfirmationNumber, L10n.t("Bought tickets"), onBought)
        HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
        AccountRow(Icons.Filled.ReceiptLong, L10n.t("Imported tickets"), onImported)
        HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
        AccountRow(Icons.Filled.Upload, L10n.t("Read tickets with AI"), onImport)
    }
}

@Composable
private fun SoftButtonSmall(text: String, onClick: () -> Unit) = androidx.compose.material3.TextButton(onClick) { Text(text) }

@Composable
private fun AccountRow(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, onClick: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, Modifier.weight(1f))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
    }
}

@Composable
private fun PageTop(title: String, onBack: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
        Text(title, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
    }
}

@Composable
private fun Failed(text: String, onRetry: () -> Unit) {
    EmptyState(L10n.t("Couldn't load this"), Icons.Filled.ConfirmationNumber, text) { SoftButton(L10n.t("Try again"), onClick = onRetry) }
}

/** The wallet: balance, held and available amounts, and the recent payments the server lists. */
@Composable
fun WalletScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    var attempt by remember { mutableIntStateOf(0) }
    val state = rememberLoad(attempt, L10n.t("Couldn't load your wallet. Check your connection and try again.")) { AccountTickets.wallet() }
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { PageTop(L10n.t("Wallet"), onBack) }
        when (state) {
            Load.Loading -> item { LogoLoader() }
            is Load.Failed -> item { Failed(state.text) { attempt += 1 } }
            is Load.Ready -> {
                val w = state.value
                if (w == null) item {
                    EmptyState(L10n.t("No wallet yet"), Icons.Filled.AccountBalanceWallet, L10n.t("Your account has no wallet yet. It is made with your first purchase."))
                } else {
                    item {
                        InkCard {
                            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(L10n.t("Available"), color = ink.muted, fontSize = 13.sp)
                                Text(Fares.format(w.available, w.currency), fontWeight = FontWeight.Bold, fontSize = 28.sp)
                                Text(L10n.f("Balance %@", Fares.format(w.balance, w.currency)), color = ink.muted, fontSize = 14.sp)
                                if (w.reserved > 0) Text(L10n.f("Held for bookings %@", Fares.format(w.reserved, w.currency)), color = ink.muted, fontSize = 14.sp)
                            }
                        }
                    }
                    item {
                        Text(L10n.t("Payment history"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.padding(start = 28.dp, top = 8.dp))
                    }
                    if (w.recentTransactions.isEmpty()) item {
                        Text(L10n.t("No payments yet."), color = ink.muted, modifier = Modifier.padding(horizontal = 28.dp))
                    } else item {
                        InkCard {
                            w.recentTransactions.forEachIndexed { i, t ->
                                if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                                Row(Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f)) {
                                        Text(t.description?.takeIf { it.isNotBlank() } ?: AccountTickets.transactionTitle(t.type), maxLines = 2)
                                        Text(listOfNotNull(AccountTickets.transactionTitle(t.type), AccountTickets.dateTime(t.createdAt)).joinToString(" · "),
                                            color = ink.muted, fontSize = 13.sp)
                                    }
                                    Text(Fares.format(t.amount, t.currency.ifBlank { w.currency }), fontWeight = FontWeight.SemiBold)
                                }
                            }
                        }
                    }
                    item {
                        Text(L10n.t("The latest payments, as your account lists them."), color = ink.muted, fontSize = 12.sp,
                            modifier = Modifier.padding(horizontal = 28.dp))
                    }
                }
            }
        }
    }
}

/** The tickets bought through Sherlane, each with its code or reference for an inspection. */
@Composable
fun BoughtTicketsScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    var attempt by remember { mutableIntStateOf(0) }
    val state = rememberLoad(attempt, L10n.t("Couldn't load your tickets. Check your connection and try again.")) { AccountTickets.bought() }
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { PageTop(L10n.t("Bought tickets"), onBack) }
        when (state) {
            Load.Loading -> item { LogoLoader() }
            is Load.Failed -> item { Failed(state.text) { attempt += 1 } }
            is Load.Ready -> {
                if (state.value.isEmpty()) item {
                    EmptyState(L10n.t("No bought tickets"), Icons.Filled.ConfirmationNumber, L10n.t("Tickets you buy through Publit are listed here."))
                }
                items(state.value, key = { it.id }) { t ->
                    InkCard {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(t.externalTicketId?.takeIf { it.isNotBlank() } ?: L10n.f("Ticket %lld", t.id), fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                                Text(AccountTickets.boughtStatus(t.status), color = if (t.status == 0) ink.live else ink.muted, fontSize = 13.sp)
                            }
                            val from = AccountTickets.dateTime(t.validFrom)
                            val to = AccountTickets.dateTime(t.validTo)
                            if (from != null || to != null) Text(listOfNotNull(from?.let { L10n.f("From %@", it) }, to?.let { L10n.f("until %@", it) }).joinToString(" "),
                                color = ink.muted, fontSize = 13.sp)
                            TicketCode(t)
                        }
                    }
                }
            }
        }
    }
}

/** A bought ticket's code: a QR or barcode drawn again, otherwise its text (a reference). A PDF or NFC ticket says where it is. */
@Composable
private fun TicketCode(t: BoughtTicketDto) {
    val ink = LocalInk.current
    if (t.data.isBlank()) return
    when (t.format) {
        0, 1 -> {
            val code = TicketPass.Barcode(if (t.format == 0) TicketPass.Barcode.Format.QR else TicketPass.Barcode.Format.CODE128, message = t.data)
            val bitmap = remember(t.data, t.format) { runCatching { TicketRecognizer.renderCode(code, 600, if (t.format == 0) 600 else 200) }.getOrNull() }
            if (bitmap != null) Box(Modifier.fillMaxWidth().background(Color.White).padding(12.dp), contentAlignment = Alignment.Center) {
                Image(bitmap.asImageBitmap(), L10n.t("Ticket code"), Modifier.size(if (t.format == 0) 220.dp else 260.dp, if (t.format == 0) 220.dp else 90.dp))
            } else Text(L10n.t("This code could not be drawn."), color = ink.danger, fontSize = 13.sp)
        }
        2 -> Text(L10n.t("This ticket is a PDF from the seller."), color = ink.muted, fontSize = 13.sp)
        3 -> Text(L10n.t("This ticket is on a card (NFC)."), color = ink.muted, fontSize = 13.sp)
        else -> SelectionContainer { Text(t.data, fontFamily = FontFamily.Monospace, fontSize = 15.sp) }
    }
}

/** The tickets imported into the account (photo, PDF, email …), as the account lists them. */
@Composable
fun ImportedTicketsScreen(onBack: () -> Unit, onImport: () -> Unit) {
    val ink = LocalInk.current
    var attempt by remember { mutableIntStateOf(0) }
    val state = rememberLoad(attempt, L10n.t("Couldn't load your tickets. Check your connection and try again.")) { AccountTickets.imported() }
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { PageTop(L10n.t("Imported tickets"), onBack) }
        when (state) {
            Load.Loading -> item { LogoLoader() }
            is Load.Failed -> item { Failed(state.text) { attempt += 1 } }
            is Load.Ready -> {
                val page = state.value
                if (page.data.isEmpty()) item {
                    EmptyState(L10n.t("No imported tickets"), Icons.Filled.ReceiptLong,
                        L10n.t("Tickets you add on the Tickets tab are copied to your account while you are signed in."))
                }
                items(page.data, key = { it.id }) { t ->
                    InkCard {
                        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(t.ticketName?.takeIf { it.isNotBlank() } ?: t.operatorNameSnapshot?.takeIf { it.isNotBlank() } ?: L10n.t("Ticket"),
                                    fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                                Text(AccountTickets.importedStatus(t.status), color = if (t.status == 0) ink.live else ink.muted, fontSize = 13.sp)
                            }
                            val route = t.routeDescription?.takeIf { it.isNotBlank() }
                                ?: listOfNotNull(t.originName, t.destinationName).filter { it.isNotBlank() }.joinToString(" → ").takeIf { it.isNotBlank() }
                            route?.let { Text(it, color = ink.muted, fontSize = 14.sp) }
                            t.operatorNameSnapshot?.takeIf { it.isNotBlank() && it != t.ticketName }?.let { Text(it, color = ink.muted, fontSize = 13.sp) }
                            val until = AccountTickets.dateTime(t.validTo)
                            val price = if (t.price != null && !t.currency.isNullOrBlank()) Fares.format(t.price, t.currency) else null
                            listOfNotNull(until?.let { L10n.f("Valid until %@", it) }, price).joinToString(" · ").takeIf { it.isNotBlank() }
                                ?.let { Text(it, color = ink.muted, fontSize = 13.sp) }
                        }
                    }
                }
                if (page.hasNextPage) item {
                    Text(L10n.f("Showing %lld of %lld tickets.", page.data.size, page.total), color = ink.muted, fontSize = 13.sp,
                        modifier = Modifier.padding(horizontal = 28.dp))
                }
            }
        }
    }
}
