// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.Key
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Repeat
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.sherlane.AccountSync
import io.github.elija7580.publit.sherlane.ProfileApi
import io.github.elija7580.publit.sherlane.TicketAiReadingDto
import io.github.elija7580.publit.sherlane.TicketReadingConsent
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.LogoLoader
import io.github.elija7580.publit.ui.SoftButton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * The account at the top of Settings (owner, 2026-12-09): signed out, a "Sign in" row that says the account is optional; signed in,
 * the name or email, which opens the Account page. [onOpen] names the route ("account" or "profile").
 */
@Composable
fun AccountCard(onOpen: (String) -> Unit) {
    val ink = LocalInk.current
    val auth by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedIn = auth is AuthState.SignedIn
    val email = (auth as? AuthState.SignedIn)?.email
    val user = ProfileApi.current
    val problem by AccountSync.problem.collectAsStateWithLifecycle()
    LaunchedEffect(signedIn) {
        if (signedIn && ProfileApi.current == null) runCatching { ProfileApi.refresh() }
        if (!signedIn) ProfileApi.clear()
    }
    val name = user?.fullName?.takeIf { it.isNotBlank() }
    val shownEmail = user?.email?.takeIf { it.isNotBlank() } ?: email
    ProfileGroup {
        Row(Modifier.fillMaxWidth().clickable { onOpen(if (signedIn) "profile" else "account") }.padding(16.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(48.dp).clip(CircleShape).background(ink.fill), contentAlignment = Alignment.Center) {
                if (signedIn) {
                    val letter = (name ?: shownEmail)?.trim()?.firstOrNull()?.uppercaseChar()?.toString().orEmpty()
                    Text(letter, fontWeight = FontWeight.Bold, fontSize = 20.sp, color = ink.ink)
                } else {
                    Icon(Icons.Filled.Person, null, Modifier.size(26.dp), tint = ink.ink)
                }
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                if (!signedIn) {
                    Text(L10n.t("Sign in"), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = ink.ink)
                    Text(L10n.t("Optional: keep your saved stops, trips and usual routes on your account, and see your tickets."),
                        fontSize = 13.sp, color = ink.muted)
                } else {
                    Text(name ?: shownEmail.orEmpty(), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = ink.ink)
                    if (name != null && shownEmail != null) Text(shownEmail, fontSize = 13.sp, color = ink.muted)
                    if (problem != null) Text(L10n.t("Not synced"), fontSize = 13.sp, color = ink.delay)
                }
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
        }
    }
}

/**
 * The signed-in account (a3ccb62's Profile, without the settings it shared with this app's Settings page): the account rows, the
 * wallet and bought tickets, AI ticket reading, the sync state with Try again, Sign out and Delete account. Signed out, it goes back.
 * Usual routes are managed in Settings (owner, 2026-12-10), not here. As the Profile tab's page ([showsBack] false) it also carries
 * [phone], what the guest profile shows (this phone's saved things, help), above the account side, and the gear [onSettings].
 */
@Composable
fun AccountPage(onBack: () -> Unit, showsBack: Boolean = true, onSettings: (() -> Unit)? = null, phone: (@Composable () -> Unit)? = null,
                onOpen: (String) -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    val auth by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedIn = auth is AuthState.SignedIn
    val user = ProfileApi.current
    val syncProblem by AccountSync.problem.collectAsStateWithLifecycle()
    val syncing by AccountSync.syncing.collectAsStateWithLifecycle()
    val note by AccountSync.note.collectAsStateWithLifecycle()
    val accountTrips by AccountSync.accountTrips.collectAsStateWithLifecycle()

    var aiStatus by remember { mutableStateOf<TicketAiReadingDto?>(null) }
    var aiAllowed by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var deletePassword by rememberSaveable { mutableStateOf("") }

    LaunchedEffect(signedIn) {
        if (!signedIn) { onBack(); return@LaunchedEffect }
        try {
            ProfileApi.refresh()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            problem = ApiMessages.of(e)
        }
        try {
            val status = TicketReadingConsent.status()
            aiStatus = status
            aiAllowed = status.allowed == true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            aiStatus = null
        }
    }

    val linked = listOfNotNull("Google".takeIf { user?.hasGoogle == true }, "Apple".takeIf { user?.hasApple == true })

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(bottom = 24.dp)) {
        item("top") { ProfileTopBar(L10n.t(if (showsBack) "Account" else "Profile"), onBack, showsBack, onSettings) }
        item("account") {
            ProfileGroup {
                ProfileRow(L10n.t("Personal information"), icon = Icons.Filled.Person) { onOpen("personal") }
                ProfileDivider()
                ProfileRow(L10n.t("Google and Apple sign-in"), value = if (linked.isEmpty()) L10n.t("Not linked") else linked.joinToString(" · "),
                    icon = Icons.Filled.Key) { onOpen("signinmethods") }
                if (user != null) {
                    ProfileDivider()
                    // An account made with Google or Apple has no password yet: the same screen sets one.
                    ProfileRow(L10n.t(if (user.hasPassword) "Change password" else "Set password"), icon = Icons.Filled.Lock) { onOpen("password") }
                }
                ProfileDivider()
                ProfileRow(L10n.t("Saved travellers"), icon = Icons.Filled.Group) { onOpen("travellers") }
            }
        }
        // Money and purchases of the account: the wallet and the bought tickets (the same pages as on the Tickets tab).
        item("wallet") {
            ProfileGroup {
                ProfileRow(L10n.t("Wallet"), icon = Icons.Filled.AccountBalanceWallet) { onOpen("wallet") }
                ProfileDivider()
                ProfileRow(L10n.t("Bought tickets"), icon = Icons.Filled.ConfirmationNumber) { onOpen("boughttickets") }
            }
        }
        if (phone != null) item("phone") { phone() }
        item("sync") {
            ProfileGroup {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(L10n.t("Sync"), fontWeight = FontWeight.SemiBold, color = ink.ink)
                    when {
                        syncing -> LogoLoader(L10n.t("Syncing with your account…"), size = 36.dp)
                        syncProblem != null -> {
                            Text(syncProblem.orEmpty(), color = ink.danger, fontSize = 14.sp)
                            SoftButton(L10n.t("Try again"), Modifier.fillMaxWidth()) { AccountSync.syncNow() }
                        }
                        else -> Text(L10n.t("Your saved stops, trips and usual routes on this phone are kept on your account too."),
                            color = ink.muted, fontSize = 14.sp)
                    }
                    note?.let { Text(it, color = ink.muted, fontSize = 13.sp) }
                }
            }
        }
        if (accountTrips.isNotEmpty()) {
            item("accountTripsTitle") {
                Text(L10n.t("Trips on your account"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(start = 28.dp, top = 4.dp))
            }
            item("accountTrips") {
                ProfileGroup {
                    accountTrips.take(20).forEachIndexed { i, j ->
                        if (i > 0) ProfileDivider()
                        // Saved on another phone: its legs and prices (the trip itself stays on that phone).
                        ProfileRow(j.name.ifBlank { L10n.t("Trip") }) {
                            io.github.elija7580.publit.sherlane.PendingJourneyLegs.json = io.github.elija7580.publit.sherlane.RouteLegs.toJson(j.routeLegs)
                            io.github.elija7580.publit.sherlane.PendingJourneyLegs.title = j.name
                            onOpen("journeyprice")
                        }
                    }
                }
            }
        }
        if (aiStatus?.available == true) {
            item("ai") {
                ProfileGroup {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(L10n.t("Let AI read my tickets"), fontSize = 16.sp, color = ink.ink, modifier = Modifier.weight(1f))
                        Switch(checked = aiAllowed, onCheckedChange = { next ->
                            val before = aiAllowed
                            aiAllowed = next
                            scope.launch {
                                try {
                                    TicketReadingConsent.set(next)
                                    problem = null
                                } catch (e: CancellationException) {
                                    throw e
                                } catch (e: Exception) {
                                    aiAllowed = before
                                    problem = ApiMessages.of(e)
                                }
                            }
                        })
                    }
                }
            }
        }
        item("session") {
            ProfileGroup {
                ProfileRow(L10n.t("Sign out"), icon = Icons.AutoMirrored.Filled.ExitToApp, chevron = false) {
                    scope.launch {
                        try {
                            SherlaneAuth.logout()
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            problem = ApiMessages.of(e)
                        }
                    }
                }
                ProfileDivider()
                ProfileRow(L10n.t("Delete account"), icon = Icons.Filled.Delete, color = ink.danger, chevron = false) { confirmDelete = true }
            }
        }
        item("after") {
            Text(L10n.t("Signed out, Publit keeps working: what is saved on this phone stays on this phone."),
                color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 24.dp))
        }
        problem?.let { text ->
            item("problem") { Text(text, color = ink.danger, modifier = Modifier.padding(horizontal = 24.dp)) }
        }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(L10n.t("Delete account")) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(L10n.t("Your account and what it holds on the server are deleted. This cannot be undone."))
                    Text(L10n.t("Enter your password to confirm. Leave it empty for an account made with Google or Apple."))
                    OutlinedTextField(deletePassword, { deletePassword = it }, singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.Password))
                }
            },
            confirmButton = {
                TextButton({
                    confirmDelete = false
                    val pw = deletePassword
                    deletePassword = ""
                    scope.launch {
                        try {
                            SherlaneAuth.deleteAccount(pw.ifEmpty { null })
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            problem = ApiMessages.of(e)
                        }
                    }
                }) { Text(L10n.t("Delete account"), color = ink.danger) }
            },
            dismissButton = { TextButton({ confirmDelete = false }) { Text(L10n.t("Cancel")) } },
        )
    }
}
