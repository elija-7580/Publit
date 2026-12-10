// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.content.Context
import android.util.Log
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.sherlane.JourneySuggestion
import io.github.elija7580.publit.sherlane.JourneySuggestionRules
import io.github.elija7580.publit.sherlane.SherlaneJourneySuggestions
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

private const val TAG = "SuggestedTrips"

/**
 * Suggested trips on the Saved screen (`GET journeys/suggestions`; iOS `SuggestedTripsSection`), only while signed in to the
 * Sherlane account: tickets on the account that are in no trip yet and look like one journey. Each can be saved as a trip on
 * the account (`POST journeys` with its ticket ids) or dismissed (kept on this phone). Signed out, nothing is asked and
 * nothing is shown. A failed load shows nothing: these are proposals, never data the rider relies on.
 */
@Composable
fun SuggestedTripsCard() {
    val ink = LocalInk.current
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("publit", Context.MODE_PRIVATE) }
    val auth by SherlaneAuth.state.collectAsStateWithLifecycle()
    val signedIn = auth is AuthState.SignedIn
    var shown by remember { mutableStateOf(emptyList<JourneySuggestion>()) }
    var saving by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    fun dismissed() = JourneySuggestionRules.parse(prefs.getString(JourneySuggestionRules.DISMISSED_KEY, null))

    LaunchedEffect(signedIn) {
        note = null
        if (!signedIn) { shown = emptyList(); return@LaunchedEffect }
        shown = try {
            JourneySuggestionRules.shown(SherlaneJourneySuggestions.list(), dismissed())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "journey suggestions not loaded: ${e.javaClass.simpleName}")
            emptyList()
        }
    }
    if (!signedIn || (shown.isEmpty() && note == null)) return

    Column {
        Text(L10n.t("Suggested trips"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(start = 28.dp, top = 8.dp, bottom = 6.dp))
        InkCard {
            val fallback = L10n.t("Trip from your tickets")
            shown.forEachIndexed { i, s ->
                if (i > 0) HorizontalDivider(color = ink.hairline, modifier = Modifier.padding(horizontal = 16.dp))
                Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(JourneySuggestionRules.name(s, fallback), fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                    s.legs.mapNotNull { it.title }.forEach { Text(it, color = ink.muted, fontSize = 14.sp) }
                    if (s.reason.isNotBlank()) Text(s.reason, color = ink.muted, fontSize = 14.sp)
                    Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        InkButton(L10n.t("Save as trip"), enabled = saving == null) {
                            saving = s.key
                            note = null
                            scope.launch {
                                try {
                                    SherlaneJourneySuggestions.save(s, fallback)
                                    shown = shown.filter { it.key != s.key }
                                    note = L10n.t("Saved to your account.")
                                } catch (e: CancellationException) {
                                    throw e
                                } catch (e: Exception) {
                                    note = ApiMessages.of(e, L10n.t("This trip wasn't saved. Please try again."))
                                } finally {
                                    saving = null
                                }
                            }
                        }
                        SoftButton(L10n.t("Dismiss"), enabled = saving == null) {
                            prefs.edit().putString(JourneySuggestionRules.DISMISSED_KEY,
                                JourneySuggestionRules.format(JourneySuggestionRules.dismissing(s, dismissed()))).apply()
                            shown = shown.filter { it.key != s.key }
                            note = null
                        }
                    }
                }
            }
            note?.let { Text(it, color = ink.muted, fontSize = 14.sp, modifier = Modifier.padding(16.dp)) }
        }
        if (shown.isNotEmpty()) Text(L10n.t("Tickets on your account that are in no trip yet. Saving keeps them together as one trip on your account."),
            color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(start = 28.dp, end = 28.dp, top = 6.dp))
    }
}
