// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.content.SharedPreferences
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.CrashLog
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.CrashChoice
import io.github.elija7580.publit.data.CrashLaunchAction
import io.github.elija7580.publit.data.CrashReportPolicy
import io.github.elija7580.publit.data.CrashReports
import io.github.elija7580.publit.data.Feedback
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The launch step of crash reports, once per process, once the first screen is settled ([ready]): with saved reports and
 * no choice yet, one question "Send crash report?" (Send / Don't send, remembered); with a choice, the reports are sent
 * or deleted without a word. Closing the dialog another way remembers nothing: the question comes again next launch.
 */
@Composable
fun CrashReportPrompt(prefs: SharedPreferences, ready: Boolean) {
    val context = LocalContext.current
    var ask by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(ready) {
        if (!ready || !CrashReports.firstLaunchStep()) return@LaunchedEffect
        val store = CrashLog(context).store
        val action = withContext(Dispatchers.IO) { CrashReportPolicy.onLaunch(CrashChoice.read(prefs), store.count()) }
        if (action == CrashLaunchAction.ASK) ask = true else CrashReports.apply(action, store, Feedback.current())
    }
    if (!ask) return
    fun choose(choice: CrashChoice) {
        ask = false
        CrashChoice.write(prefs, choice)
        CrashReports.apply(CrashReportPolicy.afterChoice(choice), CrashLog(context).store, Feedback.current())
    }
    AlertDialog(
        onDismissRequest = { ask = false },
        title = { Text(L10n.t("Send crash report?")) },
        text = { Text(L10n.t("Publit closed unexpectedly. The report says what went wrong, with the app and system version and the device model. No account, email or location.")) },
        confirmButton = { TextButton({ choose(CrashChoice.SEND) }) { Text(L10n.t("Send")) } },
        dismissButton = { TextButton({ choose(CrashChoice.DONT_SEND) }) { Text(L10n.t("Don't send")) } },
    )
}

private sealed interface ProblemSend {
    data object Editing : ProblemSend
    data object Sending : ProblemSend
    data object Sent : ProblemSend
    data class Failed(val message: String) : ProblemSend
}

/**
 * "Report a problem" (Settings): the rider writes, Publit sends it to its own server (`POST feedback`, category
 * `Problem`) with the app's version and platform. No email field and nothing that identifies the rider. Sent shows
 * "Message sent"; a failure stays visible with "Try again" and keeps the text. GitHub stays as the other way.
 */
@Composable
fun ProblemReportDialog(onGitHub: () -> Unit, onDismiss: () -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    var state by remember { mutableStateOf<ProblemSend>(ProblemSend.Editing) }
    val scope = rememberCoroutineScope()
    val body = Feedback.problem(text, Feedback.current())
    fun send() {
        val b = body ?: return
        state = ProblemSend.Sending
        scope.launch {
            state = try {
                Feedback.send(b)
                ProblemSend.Sent
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                ProblemSend.Failed(ApiMessages.of(e, L10n.t("Your message wasn't sent. Please try again.")))
            }
        }
    }
    AlertDialog(
        onDismissRequest = { if (state != ProblemSend.Sending) onDismiss() },
        title = { Text(if (state == ProblemSend.Sent) L10n.t("Message sent") else L10n.t("Report a problem")) },
        text = {
            if (state == ProblemSend.Sent) {
                Text(L10n.t("Thank you. We read every message."))
            } else Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(L10n.t("Tell us what went wrong. Publit adds its version; no email or account is sent."), fontSize = 14.sp)
                OutlinedTextField(text, { if (it.length <= Feedback.MESSAGE_MAX) text = it }, Modifier.fillMaxWidth(),
                    enabled = state != ProblemSend.Sending, minLines = 4, maxLines = 8,
                    placeholder = { Text(L10n.t("What went wrong?")) })
                (state as? ProblemSend.Failed)?.let {
                    Text(it.message, color = MaterialTheme.colorScheme.error, fontSize = 14.sp)
                }
            }
        },
        confirmButton = {
            when (state) {
                ProblemSend.Sent -> TextButton(onDismiss) { Text(L10n.t("Done")) }
                ProblemSend.Sending -> TextButton({}, enabled = false) { CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) }
                is ProblemSend.Failed -> TextButton({ send() }, enabled = body != null) { Text(L10n.t("Try again")) }
                ProblemSend.Editing -> TextButton({ send() }, enabled = body != null) { Text(L10n.t("Send")) }
            }
        },
        dismissButton = {
            if (state != ProblemSend.Sent) Row {
                TextButton(onGitHub, enabled = state != ProblemSend.Sending) { Text(L10n.t("On GitHub (account needed)")) }
                TextButton(onDismiss, enabled = state != ProblemSend.Sending) { Text(L10n.t("Cancel")) }
            }
        },
    )
}
