// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.app.Activity
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SherlaneAuth
import kotlinx.coroutines.launch

// The Sherlane account screen (P6). The Publit account and its ticket sale were removed (Sherlane merge): there is no
// Sherlane equivalent of the ticket sale on Android yet, so no entry for it is shown.

@Composable
private fun Card(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = LocalInk.current.surface) {
        Column(content = content)
    }
}

@Composable
private fun Caption(text: String, color: Color = LocalInk.current.muted) =
    Text(text, color = color, fontSize = 13.sp, modifier = Modifier.padding(start = 28.dp, end = 28.dp, top = 6.dp))

@Composable
private fun Hairline() = HorizontalDivider(color = LocalInk.current.hairline, modifier = Modifier.padding(horizontal = 16.dp))

/** The row in Settings: the signed-in email, or the offer to sign in. */
@Composable
fun AccountSettingsRow(onClick: () -> Unit) {
    val ink = LocalInk.current
    val s by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedIn = s as? AuthState.SignedIn
    Card {
        Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.AccountCircle, null, Modifier.size(34.dp), tint = if (signedIn != null) ink.ink else ink.muted)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(L10n.t("Sherlane account"), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                Text(
                    if (signedIn != null) signedIn.email ?: L10n.t("Signed in") else L10n.t("Sign in (optional)"),
                    color = ink.muted, fontSize = 13.sp,
                )
            }
            Icon(Icons.Filled.ChevronRight, null, tint = ink.muted)
        }
    }
}

/** Sign in, create an account, sign out, set or change the password, delete the account. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AccountScreen(onBack: () -> Unit, onOpen: (String) -> Unit = {}) {
    val ink = LocalInk.current
    val ctx = LocalContext.current
    val activity = ctx as? Activity
    val scope = rememberCoroutineScope()
    val s by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedIn = s as? AuthState.SignedIn

    var email by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var currentPassword by rememberSaveable { mutableStateOf("") }
    var newPassword by rememberSaveable { mutableStateOf("") }
    var deletePassword by rememberSaveable { mutableStateOf("") }
    var confirmDelete by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }

    fun attempt(block: suspend () -> Unit) {
        busy = true
        problem = null
        scope.launch {
            try {
                block()
            } catch (e: ApiProblem) {
                problem = e.title ?: e.code ?: L10n.t("The account could not be reached.")
            } catch (e: Exception) {
                problem = e.message ?: L10n.t("The account could not be reached.")
            } finally {
                busy = false
            }
        }
    }

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
                Text(L10n.t("Sherlane account"), fontWeight = FontWeight.Bold, fontSize = 24.sp)
            }
        }
        if (signedIn == null) {
            item {
                Card {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        OutlinedTextField(email, { email = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                            label = { Text(L10n.t("Email")) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email))
                        OutlinedTextField(password, { password = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                            label = { Text(L10n.t("Password")) }, visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                        Button({ attempt { SherlaneAuth.login(email.trim(), password) } },
                            Modifier.fillMaxWidth(), enabled = !busy && email.isNotBlank() && password.isNotEmpty(),
                            colors = ButtonDefaults.buttonColors(containerColor = ink.ink, contentColor = ink.onInk)) {
                            Text(L10n.t("Sign in"), fontWeight = FontWeight.SemiBold)
                        }
                        OutlinedButton({ attempt { SherlaneAuth.register(email.trim(), password) } },
                            Modifier.fillMaxWidth(), enabled = !busy && email.isNotBlank() && password.length >= 12) {
                            Text(L10n.t("Create account"), color = ink.ink)
                        }
                    }
                }
            }
            item {
                Card {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        OutlinedButton({ activity?.let { a -> attempt { SherlaneAuth.signInWithGoogle(a) } } },
                            Modifier.fillMaxWidth(), enabled = !busy && activity != null) {
                            Text(L10n.t("Continue with Google"), color = ink.ink)
                        }
                        OutlinedButton({ attempt { SherlaneAuth.signInWithApple(ctx) } }, Modifier.fillMaxWidth(), enabled = !busy) {
                            Text(L10n.t("Continue with Apple"), color = ink.ink)
                        }
                    }
                }
            }
        } else {
            item {
                Card {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(L10n.t("Signed in"), fontWeight = FontWeight.SemiBold)
                        Text(signedIn.email ?: "", color = ink.muted, fontSize = 14.sp)
                        OutlinedButton({ attempt { SherlaneAuth.logout() } }, Modifier.fillMaxWidth(), enabled = !busy) {
                            Text(L10n.t("Sign out"), color = ink.ink)
                        }
                    }
                }
            }
            item {
                Card {
                    Column(Modifier.padding(16.dp)) {
                        io.github.elija7580.publit.sherlane.RiderServicesCard(onOpen)
                    }
                }
            }
            item {
                Card {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(L10n.t("Password"), fontWeight = FontWeight.SemiBold)
                        Caption(L10n.t("Leave the current password empty to set one for an account made with Google or Apple."), color = ink.muted)
                        OutlinedTextField(currentPassword, { currentPassword = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                            label = { Text(L10n.t("Current password")) }, visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                        OutlinedTextField(newPassword, { newPassword = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                            label = { Text(L10n.t("New password")) }, visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                        OutlinedButton({
                            val current = currentPassword
                            val next = newPassword
                            attempt {
                                if (current.isEmpty()) SherlaneAuth.setPassword(next) else SherlaneAuth.changePassword(current, next)
                                currentPassword = ""
                                newPassword = ""
                            }
                        }, Modifier.fillMaxWidth(), enabled = !busy && newPassword.length >= 12) {
                            Text(L10n.t("Save password"), color = ink.ink)
                        }
                    }
                }
            }
            item {
                Card {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(L10n.t("Delete account"), fontWeight = FontWeight.SemiBold, color = ink.danger)
                        Text(L10n.t("Your account and what it holds on the server are deleted. This cannot be undone."), color = ink.muted, fontSize = 13.sp)
                        OutlinedButton({ confirmDelete = true }, Modifier.fillMaxWidth(), enabled = !busy) {
                            Text(L10n.t("Delete account"), color = ink.danger)
                        }
                    }
                }
            }
        }
        problem?.let { item { Caption(it, color = ink.danger) } }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(L10n.t("Delete account")) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(L10n.t("Enter your password to confirm. Leave it empty for an account made with Google or Apple."))
                    OutlinedTextField(deletePassword, { deletePassword = it }, singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                }
            },
            confirmButton = {
                TextButton({
                    confirmDelete = false
                    val pw = deletePassword
                    attempt { SherlaneAuth.deleteAccount(pw.ifEmpty { null }) }
                }) { Text(L10n.t("Delete account"), color = ink.danger) }
            },
            dismissButton = { TextButton({ confirmDelete = false }) { Text(L10n.t("Cancel")) } },
        )
    }
}

/**
 * The ticket cards of a connection: the operators' links. Publit's own ticket sale (PublitTicketBuyCard) went with
 * the retired Publit account (Sherlane merge); the Sherlane shop is not on Android yet.
 */
@Composable
fun ConnectionTickets(it: Itinerary) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        TicketLinksCard(it)
    }
}
