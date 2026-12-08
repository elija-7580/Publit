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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.sherlane.ProfileApi
import io.github.elija7580.publit.sherlane.profileProblemText
import io.github.elija7580.publit.ui.InkButton
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Personal information: the full name and the email, read from the account and saved with PUT profile. */
@Composable
fun PersonalInfoScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    val scope = rememberCoroutineScope()
    var fullName by rememberSaveable { mutableStateOf("") }
    var email by rememberSaveable { mutableStateOf("") }
    var loaded by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        try {
            val p = ProfileApi.refresh()
            fullName = p.fullName.orEmpty()
            email = p.email
            loaded = true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            problem = profileProblemText(e)
        }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ProfileTopBar(L10n.t("Personal information"), onBack)
        InkCard {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(fullName, { fullName = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    label = { Text(L10n.t("Full name")) })
                OutlinedTextField(email, { email = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
                    label = { Text(L10n.t("Email")) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email))
                InkButton(L10n.t("Save"), Modifier.fillMaxWidth(), enabled = loaded && !busy && email.isNotBlank()) {
                    busy = true
                    problem = null
                    scope.launch {
                        try {
                            ProfileApi.save(fullName.trim().ifEmpty { null }, email.trim())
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
            }
        }
    }
}
