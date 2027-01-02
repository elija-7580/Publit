// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AccountStore
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.RideBeta
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** The wallet example never contacts a server or creates a pass. */
@Composable
fun RideBetaEntry(leg: Leg? = null) {
    if (!AccountStore.ticketBeta) return
    var open by remember(leg) { mutableStateOf(false) }
    val ink = LocalInk.current
    InkCard {
        Row(Modifier.fillMaxWidth().testTag(if (leg == null) "tryTicketPurchase" else "checkRideBeta")
            .clickable { open = true }.padding(16.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Filled.ConfirmationNumber, null, tint = Signature)
            Column(Modifier.weight(1f)) {
                Text(if (leg == null) L10n.t("Buy tickets in Publit") else L10n.t("Tickets for this ride"), fontWeight = FontWeight.SemiBold)
                Text(if (leg == null) L10n.t("Try a purchase") else L10n.t("Test payment · No charge"), color = ink.muted, fontSize = 14.sp)
            }
            BetaBadge()
            Icon(Icons.Filled.ChevronRight, null, tint = ink.muted)
        }
    }
    if (open) RideBetaSheet(leg) { open = false }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RideBetaSheet(leg: Leg?, close: () -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val account by AccountStore.state.collectAsStateWithLifecycle()
    val departure = remember(leg) { leg?.scheduledStartTime ?: Instant.now().plusSeconds(3600) }
    var offset by remember { mutableIntStateOf(0) }
    val time = DateTimeFormatter.ofLocalizedDateTime(FormatStyle.SHORT).withLocale(L10n.locale)
        .withZone(ZoneId.of("Europe/Vienna")).format(departure.plusSeconds(offset * 60L))
    var fare by remember { mutableStateOf<RideBeta.Fare?>(null) }
    var done by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var retries by remember { mutableIntStateOf(0) }
    val warning = L10n.t("Test ticket · Not valid for travel")

    LaunchedEffect(leg, retries) {
        if (leg == null) return@LaunchedEffect
        busy = true
        try {
            fare = AccountStore.quoteBeta(leg)
            problem = if (fare == null) L10n.t("No ticket for this trip") else null
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { problem = L10n.t("Tickets cannot be bought right now. Please try again later.") }
        finally { busy = false }
    }

    ModalBottomSheet(onDismissRequest = close, containerColor = ink.ground) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (done) L10n.t("Ticket") else L10n.t("Buy ticket"), fontSize = 20.sp,
                    fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                TextButton(onClick = close) { Text(L10n.t("Done")) }
            }
            val selected = fare
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        BetaBadge()
                        Text(warning, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                    }
                    Text("${leg?.from?.name ?: "Krems Bahnhof"} → ${leg?.to?.name ?: "Dürnstein"}", fontWeight = FontWeight.Bold, fontSize = 20.sp)
                    Text(selected?.seller ?: leg?.agencyName ?: "Publit Demo", color = ink.muted)
                    if (leg == null && !done) {
                        val fmt = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(L10n.locale)
                            .withZone(ZoneId.of("Europe/Vienna"))
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            listOf(0, 30, 60).forEach { minutes ->
                                InkChip(fmt.format(departure.plusSeconds(minutes * 60L)), selected = offset == minutes) {
                                    offset = minutes
                                }
                            }
                        }
                    } else Text("${L10n.t("Departure")} · $time")
                    val cents = selected?.offer?.quote?.amount ?: if (leg == null) 1000 else null
                    if (cents != null) Row {
                        Text(L10n.t("Single ticket"), Modifier.weight(1f))
                        Text(TicketMoney.text(cents, "EUR"), fontWeight = FontWeight.Bold)
                    }
                }
            }
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                when {
                    done -> Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Filled.CheckCircle, null, tint = Signature)
                        Text(if (leg == null) warning else L10n.t("Your tickets are in the Tickets tab."))
                    }
                    busy -> CircularProgressIndicator(Modifier.size(24.dp))
                    leg == null -> InkButton(L10n.t("Try a purchase"), Modifier.fillMaxWidth().testTag("confirmTicketPreview")) { done = true }
                    selected == null -> SoftButton(L10n.t("Try again"), Modifier.fillMaxWidth()) { retries++ }
                    !account.signedIn -> SignInForm()
                    else -> InkButton(L10n.t("Test payment · No charge"), Modifier.fillMaxWidth()) {
                        if (!busy) {
                            busy = true
                            problem = null
                            scope.launch {
                                try {
                                    AccountStore.buyBeta(context, selected)
                                    done = true
                                } catch (e: CancellationException) { throw e }
                                catch (_: Exception) {
                                    if (selected.offer.expiresAt <= System.currentTimeMillis()) fare = null
                                    problem = L10n.t("Tickets cannot be bought right now. Please try again later.")
                                } finally { busy = false }
                            }
                        }
                    }
                }
                problem?.let { Text(it, color = ink.muted) }
                if (leg == null) Text(L10n.t("No charge. For a test ride, open a bus route in the planner."), fontSize = 14.sp, color = ink.muted)
            }
        }
    }
}
