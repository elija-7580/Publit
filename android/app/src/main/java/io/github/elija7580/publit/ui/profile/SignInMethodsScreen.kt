// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import android.app.Activity
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.sherlane.ProfileApi
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.SoftButton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Google and Apple sign-in on the account: which are linked, Link Google (the Credential Manager sheet) and Unlink for
 * each. Apple can only be unlinked here; linking Apple runs through the browser sign-in, not on this screen.
 */
@Composable
fun SignInMethodsScreen(onBack: () -> Unit) {
    val ink = LocalInk.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val user = ProfileApi.current
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        try {
            ProfileApi.refresh()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            problem = ApiMessages.of(e).ifEmpty { null }
        }
    }

    fun act(block: suspend () -> Unit) {
        busy = true
        problem = null
        scope.launch {
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                problem = ApiMessages.of(e).ifEmpty { null }
            } finally {
                busy = false
            }
        }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        ProfileTopBar(L10n.t("Google and Apple sign-in"), onBack)
        InkCard {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                LinkLine("Google", user?.hasGoogle == true, enabledAction = !busy,
                    onLink = { (context as? Activity)?.let { a -> act { ProfileApi.linkGoogle(a) } } },
                    onUnlink = { act { ProfileApi.unlinkGoogle() } })
                LinkLine("Apple", user?.hasApple == true, enabledAction = !busy, onLink = null,
                    onUnlink = { act { ProfileApi.unlinkApple() } })
                problem?.let { Text(it, color = ink.danger) }
            }
        }
    }
}

@Composable
private fun LinkLine(name: String, linked: Boolean, enabledAction: Boolean, onLink: (() -> Unit)?, onUnlink: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(name, fontSize = 16.sp, color = ink.ink)
            Text(if (linked) L10n.t("Linked") else L10n.t("Not linked"), fontSize = 14.sp, color = ink.muted)
        }
        Spacer(Modifier.width(8.dp))
        if (linked) {
            SoftButton(L10n.t("Unlink"), enabled = enabledAction, onClick = onUnlink)
        } else if (onLink != null) {
            SoftButton(L10n.t("Link"), enabled = enabledAction, onClick = onLink)
        }
    }
}
