// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Explore
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.ui.AccountSettingsRow
import io.github.elija7580.publit.ui.LocalInk

/**
 * Profile: the account, usual routes, feedback, Settings and About, what's new, and the guided tour.
 * Each row opens its own screen through [onOpen] (a route name); the tour and what's new are started here.
 */
@Composable
fun ProfileScreen(onOpen: (String) -> Unit, onWhatsNew: () -> Unit, onTour: () -> Unit) {
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(bottom = 24.dp)) {
        item("title") {
            Text(L10n.t("Profile"), fontWeight = FontWeight.Bold, fontSize = 32.sp, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp))
        }
        item("account") { AccountSettingsRow(onClick = { onOpen("account") }) }
        item("services") {
            Group {
                ProfileRow(Icons.Filled.Route, L10n.t("Usual routes")) { onOpen("usual") }
                Divider()
                ProfileRow(Icons.Filled.Feedback, L10n.t("Send feedback")) { onOpen("feedback?station=0") }
            }
        }
        item("app") {
            Group {
                ProfileRow(Icons.Filled.Settings, L10n.t("Settings")) { onOpen("settings") }
                Divider()
                ProfileRow(Icons.Filled.Info, L10n.t("About and data sources")) { onOpen("settings?page=ABOUT") }
            }
        }
        item("help") {
            Group {
                ProfileRow(Icons.Filled.AutoAwesome, L10n.t("What's new in Publit"), onWhatsNew)
                Divider()
                ProfileRow(Icons.Filled.Explore, L10n.t("Take the tour"), onTour)
            }
        }
    }
}

@Composable
private fun Group(content: @Composable () -> Unit) {
    val ink = LocalInk.current
    Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
        Column { content() }
    }
}

@Composable
private fun ProfileRow(icon: ImageVector, title: String, onClick: () -> Unit) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(20.dp), tint = ink.ink)
        Spacer(Modifier.width(12.dp))
        Text(title, fontSize = 16.sp, color = ink.ink, modifier = Modifier.weight(1f))
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
    }
}

@Composable
private fun Divider() = HorizontalDivider(color = LocalInk.current.hairline, modifier = Modifier.padding(horizontal = 16.dp))
