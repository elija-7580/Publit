// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Campaign
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.PublitNotices
import io.github.elija7580.publit.data.ReleaseNotes

/**
 * A notice from Publit to everyone (publit.eu/hinweise/hinweise.json, e.g. the timetable change), as on iOS
 * (PublitNoticeCard): symbol plate, title, text, an optional link to publit.eu and a close key. A card like
 * CoverageBanner (surface, no tint, no border). Closed once, it does not come back.
 */
@Composable
fun PublitNoticeCard(notice: PublitNotices.Notice, onDismiss: () -> Unit, modifier: Modifier = Modifier.padding(horizontal = 12.dp)) {
    val ink = LocalInk.current
    val ctx = LocalContext.current
    val languages = remember { PublitNotices.languages() }
    Box(modifier.fillMaxWidth().background(ink.surface, RoundedCornerShape(14.dp))) {
        Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Box(Modifier.size(36.dp).background(ink.fill, CircleShape), contentAlignment = Alignment.Center) {
                    val symbol = notice.symbol
                    Icon(if (symbol != null && hasReleaseNoteIcon(symbol)) releaseNoteIcon(symbol) else Icons.Filled.Campaign,
                        null, Modifier.size(18.dp), tint = ink.ink)
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f).padding(end = 28.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(ReleaseNotes.localized(notice.title, languages), fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                    Text(ReleaseNotes.localized(notice.text, languages), color = ink.muted, fontSize = 13.sp)
                }
            }
            val url = notice.linkUrl
            val linkTitle = notice.link?.let { ReleaseNotes.localized(it, languages) }.orEmpty()
            if (url != null && linkTitle.isNotEmpty()) {
                val source = remember { MutableInteractionSource() }
                Row(Modifier.padding(start = 48.dp).pressFeel(source).background(ink.fill, CircleShape).pressClick(source) {
                    runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                }.padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(linkTitle, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, color = ink.ink)
                    Spacer(Modifier.width(6.dp))
                    Icon(Icons.AutoMirrored.Filled.OpenInNew, null, Modifier.size(12.dp), tint = ink.muted)
                }
            }
        }
        val close = remember { MutableInteractionSource() }
        val dismiss = L10n.t("Dismiss")
        Box(Modifier.align(Alignment.TopEnd).size(44.dp).pressFeel(close).pressClick(close, onClick = onDismiss)
            .semantics { contentDescription = dismiss }, contentAlignment = Alignment.Center) {
            Icon(Icons.Filled.Close, null, Modifier.size(16.dp), tint = ink.muted)
        }
    }
}
