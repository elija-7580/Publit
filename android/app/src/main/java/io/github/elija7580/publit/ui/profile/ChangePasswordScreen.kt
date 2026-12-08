// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.sherlane.profileProblemText
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Change password (an account with a password). An empty current password sets one, as before. */
@Composable
fun ChangePasswordScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var currentPassword by rememberSaveable { mutableStateOf("") }
    var newPassword by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ProfileTopBar(L10n.t("Change password"), onBack)
        InkCard {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(L10n.t("Leave the current password empty to set one for an account made with Google or Apple."), color = ink.muted)
                OutlinedTextField(currentPassword, { currentPassword = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    label = { Text(L10n.t("Current password")) }, visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                OutlinedTextField(newPassword, { newPassword = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    label = { Text(L10n.t("New password")) }, visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                InkButton(L10n.t("Save password"), Modifier.fillMaxWidth(), enabled = !busy && newPassword.length >= 12) {
                    val current = currentPassword
                    val next = newPassword
                    busy = true
                    problem = null
                    saved = false
                    scope.launch {
                        try {
                            if (current.isEmpty()) SherlaneAuth.setPassword(next) else SherlaneAuth.changePassword(current, next)
                            currentPassword = ""
                            newPassword = ""
                            saved = true
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            problem = profileProblemText(e)
                        } finally {
                            busy = false
                        }
                    }
                }
                problem?.let { Text(it, color = ink.danger) }
                if (saved) Text(L10n.t("Saved"), color = ink.muted)
            }
        }
    }
}
