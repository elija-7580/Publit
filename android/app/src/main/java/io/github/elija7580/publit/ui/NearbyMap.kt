package io.github.elija7580.publit.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n

/** "Where to now?": the route search from here, leaving now (iOS whereToButton). */
@Composable
fun WhereToRow(onClick: () -> Unit, onAboard: (() -> Unit)? = null) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().tourTarget(TourTarget.WHERE_TO).clickable(onClick = onClick).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(L10n.t("To"), color = ink.muted, fontSize = 14.sp, modifier = Modifier.width(56.dp))
        Text(L10n.t("Where to now?"), fontWeight = FontWeight.SemiBold, fontSize = 16.sp, color = ink.muted, modifier = Modifier.weight(1f))
        // "I'm already on board": pick the vehicle you sit in and plan on from it (AboardView on iOS, Publit#326).
        // A key in this row, so the board below keeps its height.
        onAboard?.let { go ->
            Icon(androidx.compose.material.icons.Icons.Filled.Tram, L10n.t("I'm already on board"),
                Modifier.padding(end = 8.dp).clip(CircleShape).clickable(onClick = go).background(ink.fill, CircleShape).padding(8.dp), tint = ink.ink)
        }
        Icon(Icons.Filled.Search, null, Modifier.background(ink.ink, CircleShape).padding(8.dp), tint = ink.onInk)
    }
}
