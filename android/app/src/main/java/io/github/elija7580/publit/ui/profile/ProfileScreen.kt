// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.DirectionsWalk
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.ExitToApp
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Gavel
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Key
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Policy
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.sherlane.AppUpdates
import io.github.elija7580.publit.sherlane.ProfileApi
import io.github.elija7580.publit.sherlane.ProfileDto
import io.github.elija7580.publit.sherlane.TicketAiReadingDto
import io.github.elija7580.publit.sherlane.TicketReadingConsent
import io.github.elija7580.publit.sherlane.profileProblemText
import io.github.elija7580.publit.ui.LocalInk
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Profile: one list. The header (the account, or Sign in), the account rows (signed in), the settings rows, the support
 * rows, and Sign out and Delete account for a signed-in account. Rows that open a page name the route ([onOpen]).
 */
@Composable
fun ProfileScreen(onOpen: (String) -> Unit, onWhatsNew: () -> Unit, onTour: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val auth by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedInEmail = (auth as? AuthState.SignedIn)?.email
    val signedIn = auth is AuthState.SignedIn
    val user: ProfileDto? = ProfileApi.current
    val ink = LocalInk.current

    var aiStatus by remember { mutableStateOf<TicketAiReadingDto?>(null) }
    var aiAllowed by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var deletePassword by rememberSaveable { mutableStateOf("") }

    LaunchedEffect(signedIn) {
        if (signedIn) {
            try {
                ProfileApi.refresh()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                problem = profileProblemText(e)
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
        } else {
            ProfileApi.clear()
            aiStatus = null
        }
    }

    val name = user?.fullName?.takeIf { it.isNotBlank() }
    val email = user?.email?.takeIf { it.isNotBlank() } ?: signedInEmail
    val linked = listOfNotNull(
        "Google".takeIf { user?.hasGoogle == true },
        "Apple".takeIf { user?.hasApple == true },
    )

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(bottom = 24.dp)) {
        item("header") {
            ProfileGroup {
                Row(Modifier.fillMaxWidth().clickable { if (!signedIn) onOpen("account") }.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(56.dp).clip(CircleShape).background(ink.fill), contentAlignment = Alignment.Center) {
                        if (signedIn) {
                            val letter = (name ?: email)?.trim()?.firstOrNull()?.uppercaseChar()?.toString().orEmpty()
                            Text(letter, fontWeight = FontWeight.Bold, fontSize = 22.sp, color = ink.ink)
                        } else {
                            Icon(Icons.Filled.Person, null, Modifier.size(28.dp), tint = ink.ink)
                        }
                    }
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        if (!signedIn) {
                            Text(L10n.t("Sign in"), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = ink.ink)
                        } else {
                            Text(name ?: email.orEmpty(), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = ink.ink)
                            if (name != null && email != null) Text(email, fontSize = 14.sp, color = ink.muted)
                        }
                    }
                }
            }
        }
        if (signedIn) {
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
        }
        item("settings") {
            ProfileGroup {
                ProfileRow(L10n.t("Language"), value = AppLanguages.all.firstOrNull { it.tag == AppPreferences.language }?.name
                    ?: L10n.t("Same as phone"), icon = Icons.Filled.Language) { onOpen("language") }
                ProfileDivider()
                ProfileRow(L10n.t("Appearance"), value = appearanceLabel(AppPreferences.appearance), icon = Icons.Filled.Palette) { onOpen("appearance") }
                ProfileDivider()
                ProfileRow(L10n.t("Travel settings"), icon = Icons.Filled.DirectionsWalk) { onOpen("settings?page=TRAVEL") }
                ProfileDivider()
                ProfileRow(L10n.t("Notifications"), icon = Icons.Filled.Notifications) { onOpen("settings?page=NOTIFICATIONS") }
                ProfileDivider()
                ProfileRow(L10n.t("Map"), icon = Icons.Filled.Map) { onOpen("settings?page=MAP") }
                ProfileDivider()
                ProfileRow(L10n.t("Data"), icon = Icons.Filled.Storage) { onOpen("settings?page=DATA") }
                ProfileDivider()
                ProfileRow(L10n.t("Diagnostics"), icon = Icons.Filled.BugReport) { onOpen("settings?page=DIAGNOSTICS") }
            }
        }
        if (signedIn && aiStatus?.available == true) {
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
                                    problem = profileProblemText(e)
                                }
                            }
                        })
                    }
                }
            }
        }
        item("support") {
            ProfileGroup {
                ProfileRow(L10n.t("Send feedback"), icon = Icons.Filled.Feedback) { onOpen("feedback?station=0") }
                ProfileDivider()
                ProfileRow(L10n.t("Rate Publit"), icon = Icons.Filled.Star) {
                    scope.launch { openWeb(context, PublitLinks.rateUrl(AppUpdates.fetch()?.storeUrl)) }
                }
                ProfileDivider()
                ProfileRow(L10n.t("About and data sources"), icon = Icons.Filled.Info) { onOpen("settings?page=ABOUT") }
                ProfileDivider()
                ProfileRow(L10n.t("Privacy policy"), icon = Icons.Filled.Policy) { openWeb(context, PublitLinks.PRIVACY) }
                ProfileDivider()
                ProfileRow(L10n.t("Terms of use"), icon = Icons.Filled.Gavel) { openWeb(context, PublitLinks.TERMS) }
                ProfileDivider()
                ProfileRow(L10n.t("What's new in Publit"), icon = Icons.Filled.AutoAwesome, onClick = onWhatsNew)
                ProfileDivider()
                ProfileRow(L10n.t("Take the tour"), icon = Icons.Filled.Explore, onClick = onTour)
            }
        }
        if (signedIn) {
            item("session") {
                ProfileGroup {
                    ProfileRow(L10n.t("Sign out"), icon = Icons.Filled.ExitToApp, chevron = false) {
                        scope.launch {
                            try {
                                SherlaneAuth.logout()
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                problem = profileProblemText(e)
                            }
                        }
                    }
                    ProfileDivider()
                    ProfileRow(L10n.t("Delete account"), icon = Icons.Filled.Delete, color = ink.danger, chevron = false) { confirmDelete = true }
                }
            }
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
                    scope.launch {
                        try {
                            SherlaneAuth.deleteAccount(pw.ifEmpty { null })
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            problem = profileProblemText(e)
                        }
                    }
                }) { Text(L10n.t("Delete account"), color = ink.danger) }
            },
            dismissButton = { TextButton({ confirmDelete = false }) { Text(L10n.t("Cancel")) } },
        )
    }
}

/** Opens a web address in the browser. A phone with no browser shows nothing (the row does nothing). */
private fun openWeb(context: android.content.Context, url: String) {
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
}
