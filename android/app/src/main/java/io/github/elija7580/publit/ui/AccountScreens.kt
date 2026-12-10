// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.app.Activity
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import kotlinx.coroutines.launch

// The sign-in page (signed out only), ported from a3ccb62. Once signed in, the account is the Account page (Settings, top).

/** Sherlane's password rule (its Identity options): 12 characters, an upper-case letter, a digit and a symbol. */
private const val PASSWORD_RULE = "At least 12 characters, with a capital letter, a digit and a symbol."

internal fun passwordIsStrong(p: String): Boolean =
    p.length >= 12 && p.any { it.isUpperCase() } && p.any { it.isDigit() } && p.any { !it.isLetterOrDigit() }

/** Sign in, create an account, or sign in with Google or Apple. Goes back once signed in. The app works without any of it. */
@Composable
fun AccountScreen(onBack: () -> Unit, onRegister: () -> Unit, showsBack: Boolean = true) {
    val ink = LocalInk.current
    val ctx = LocalContext.current
    val activity = ctx as? Activity
    val scope = rememberCoroutineScope()
    val s by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedIn = s as? AuthState.SignedIn

    var email by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }

    fun attempt(block: suspend () -> Unit) {
        busy = true
        problem = null
        scope.launch {
            try {
                block()
            } catch (e: Exception) {
                problem = ApiMessages.of(e).ifEmpty { null }
            } finally {
                busy = false
            }
        }
    }

    LaunchedEffect(signedIn != null) {
        if (signedIn != null && showsBack) onBack()
    }

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (showsBack) IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
                else Spacer(Modifier.width(24.dp))
                Text(L10n.t("Sign in"), fontWeight = FontWeight.Bold, fontSize = 24.sp)
            }
        }
        item {
            Text(L10n.t("An account is optional. Signed in, your saved stops, trips and usual routes are kept on your account too, and you can see your wallet and tickets."),
                color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(horizontal = 24.dp))
        }
        item {
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(email, { email = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("Email")) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email))
                    OutlinedTextField(password, { password = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("Password")) }, visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                    InkButton(L10n.t("Sign in"), Modifier.fillMaxWidth(), enabled = !busy && email.isNotBlank() && password.isNotEmpty()) {
                        attempt { SherlaneAuth.login(email.trim(), password) }
                    }
                    SoftButton(L10n.t("Create account"), Modifier.fillMaxWidth(), enabled = !busy, onClick = onRegister)
                }
            }
        }
        item {
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    SoftButton(L10n.t("Continue with Google"), Modifier.fillMaxWidth(), enabled = !busy && activity != null) {
                        activity?.let { a -> attempt { SherlaneAuth.signInWithGoogle(a) } }
                    }
                    SoftButton(L10n.t("Continue with Apple"), Modifier.fillMaxWidth(), enabled = !busy) {
                        attempt { SherlaneAuth.signInWithApple(ctx) }
                    }
                }
            }
        }
        problem?.takeIf { it.isNotEmpty() }?.let { item { Text(it, color = ink.danger, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 28.dp)) } }
    }
}

/** Create account: its own screen with first and last name, email, password twice and the server's password rule. */
@Composable
fun RegisterScreen(onBack: () -> Unit, onDone: () -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var first by rememberSaveable { mutableStateOf("") }
    var last by rememberSaveable { mutableStateOf("") }
    var email by rememberSaveable { mutableStateOf("") }
    var password by rememberSaveable { mutableStateOf("") }
    var confirm by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var created by remember { mutableStateOf(false) }

    // As in the MAUI app: "Account created / You can now log in.", then back to the sign-in screen.
    if (created) {
        AlertDialog(onDismissRequest = onDone, confirmButton = { TextButton(onDone) { Text(L10n.t("Continue")) } },
            title = { Text(L10n.t("Account created")) }, text = { Text(L10n.t("You can now log in.")) })
    }

    fun create() {
        val mail = email.trim()
        problem = when {
            first.isBlank() || last.isBlank() || mail.isEmpty() -> L10n.t("Fill in every field.")
            !android.util.Patterns.EMAIL_ADDRESS.matcher(mail).matches() -> L10n.t("Enter a valid email address.")
            !passwordIsStrong(password) -> L10n.t(PASSWORD_RULE)
            password != confirm -> L10n.t("The passwords do not match.")
            else -> null
        }
        if (problem != null) return
        busy = true
        scope.launch {
            try {
                SherlaneAuth.register(mail, password, "${first.trim()} ${last.trim()}")
                created = true
            } catch (e: Exception) {
                problem = ApiMessages.of(e).ifEmpty { null }
            } finally {
                busy = false
            }
        }
    }

    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
                Text(L10n.t("Create account"), fontWeight = FontWeight.Bold, fontSize = 24.sp)
            }
        }
        item {
            InkCard {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(first, { first = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("First name")) })
                    OutlinedTextField(last, { last = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("Last name")) })
                    OutlinedTextField(email, { email = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("Email")) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email))
                    OutlinedTextField(password, { password = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("Password")) }, visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        supportingText = { PasswordChecklist(password) })
                    OutlinedTextField(confirm, { confirm = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                        label = { Text(L10n.t("Confirm password")) }, visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                    InkButton(L10n.t("Create account"), Modifier.fillMaxWidth(), enabled = !busy) { create() }
                }
            }
        }
        problem?.takeIf { it.isNotEmpty() }?.let { item { Text(it, color = ink.danger, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 28.dp)) } }
    }
}

/** The MAUI app's live checklist: each part of the server's rule, ticked once the password meets it. */
@Composable
private fun PasswordChecklist(p: String) {
    val ink = LocalInk.current
    Column {
        Text(L10n.t("Your password needs:"), fontSize = 12.sp)
        listOf(
            (p.length >= 12) to "at least 12 characters",
            p.any { it.isDigit() } to "a number",
            p.any { it.isUpperCase() } to "a capital letter",
            p.any { !it.isLetterOrDigit() } to "a symbol",
        ).forEach { (met, rule) ->
            Text((if (met) "✓ " else "○ ") + L10n.t(rule), fontSize = 12.sp, color = if (met) ink.live else ink.muted)
        }
    }
}
