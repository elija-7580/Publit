// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.DirectionsBus
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.BuildConfigInfo
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ProblemReport
import io.github.elija7580.publit.ui.LocalInk
import io.github.elija7580.publit.ui.PRIVACY_URL
import io.github.elija7580.publit.ui.ProblemReportDialog
import io.github.elija7580.publit.ui.REPOSITORY

/**
 * The Profile tab without an account (owner, 2026-12-10, guest mode as in the old MAUI app): everything that works on this phone,
 * and one clear way in to the optional account. Settings stays the gear in the corner; nothing here needs a sign-in.
 */
@Composable
fun GuestProfile(
    savedStops: Int,
    savedTrips: Int,
    tickets: Int,
    onOpen: (String) -> Unit,
    onTab: (String) -> Unit,
    onSettings: () -> Unit,
) {
    val ink = LocalInk.current
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(bottom = 24.dp)) {
        item("top") { ProfileTopBar(L10n.t("Profile"), onBack = {}, showsBack = false, onSettings = onSettings) }
        item("signin") {
            ProfileGroup {
                ProfileRow(L10n.t("Sign in or create an account"), icon = Icons.Filled.Person) { onOpen("account") }
            }
        }
        item("optional") {
            Text(L10n.t("An account is optional. Signed in, your saved stops, trips and usual routes are kept on your account too, and you can see your wallet and tickets."),
                color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 24.dp))
        }
        item("phone") { ProfilePhoneSection(savedStops, savedTrips, tickets, onOpen, onTab) }
        item("help") { ProfileHelpSection() }
    }
}

/**
 * What lives on this phone (counts of what is saved, the offline maps), the same with or without an account. A count row opens the tab
 * that holds the things ([onTab]: "trips", "tickets"); "Offline maps" opens its page ([onOpen]).
 */
@Composable
fun ProfilePhoneSection(savedStops: Int, savedTrips: Int, tickets: Int, onOpen: (String) -> Unit, onTab: (String) -> Unit) {
    val ink = LocalInk.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(L10n.t("On this phone"), color = ink.muted, fontSize = 13.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold,
            modifier = Modifier.padding(start = 28.dp, top = 4.dp))
        ProfileGroup {
            ProfileRow(L10n.t("Saved stops"), value = savedStops.toString(), icon = Icons.Filled.DirectionsBus) { onTab("trips") }
            ProfileDivider()
            ProfileRow(L10n.t("Saved trips"), value = savedTrips.toString(), icon = Icons.Filled.Tram) { onTab("trips") }
            ProfileDivider()
            ProfileRow(L10n.t("Tickets"), value = tickets.toString(), icon = Icons.Filled.ConfirmationNumber) { onTab("tickets") }
            ProfileDivider()
            ProfileRow(L10n.t("Offline maps"), icon = Icons.Filled.Storage) { onOpen("offlinemaps") }
        }
    }
}

/** "Report a problem", the source code and the privacy policy, the same with or without an account (Settings has the same links). */
@Composable
fun ProfileHelpSection() {
    val ink = LocalInk.current
    val context = LocalContext.current
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    var report by remember { mutableStateOf(false) }
    if (report) {
        val footer = ProblemReport.footer(BuildConfigInfo.version, "${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}",
            android.os.Build.VERSION.RELEASE ?: "?")
        ProblemReportDialog(onGitHub = { report = false; open(ProblemReport.issueUrl(footer)) }) { report = false }
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(L10n.t("Help and about"), color = ink.muted, fontSize = 13.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold,
            modifier = Modifier.padding(start = 28.dp, top = 4.dp))
        ProfileGroup {
            ProfileRow(L10n.t("Report a problem"), icon = Icons.Filled.BugReport) { report = true }
            ProfileDivider()
            ProfileRow(L10n.t("Source code and feedback"), icon = Icons.Filled.Info) { open(REPOSITORY) }
            ProfileDivider()
            ProfileRow(L10n.t("Privacy policy"), icon = Icons.Filled.Lock) { open(PRIVACY_URL) }
        }
        Text("Publit ${BuildConfigInfo.version}", color = ink.muted, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 24.dp))
    }
}
