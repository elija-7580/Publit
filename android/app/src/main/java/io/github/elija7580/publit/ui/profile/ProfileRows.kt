// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.ui.InkCard
import io.github.elija7580.publit.ui.LocalInk

/** A group of Profile rows: one flat card (the list's section). */
@Composable
fun ProfileGroup(content: @Composable ColumnScope.() -> Unit) {
    InkCard(content = content)
}

/** One row of a group. [color] tints the row (the red delete); [chevron] shows the › of a row that opens a page. */
@Composable
fun ProfileRow(
    title: String,
    value: String? = null,
    icon: ImageVector? = null,
    color: Color? = null,
    chevron: Boolean = true,
    onClick: () -> Unit,
) {
    val ink = LocalInk.current
    val tint = color ?: ink.ink
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(icon, null, Modifier.size(20.dp), tint = tint)
            Spacer(Modifier.width(12.dp))
        }
        Text(title, fontSize = 16.sp, color = tint, modifier = Modifier.weight(1f))
        if (value != null) {
            Text(value, fontSize = 14.sp, color = ink.muted, maxLines = 1)
            Spacer(Modifier.width(6.dp))
        }
        if (chevron) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = ink.muted)
    }
}

/** The hairline between two rows of a group. */
@Composable
fun ProfileDivider() {
    HorizontalDivider(color = LocalInk.current.hairline, modifier = Modifier.padding(horizontal = 16.dp))
}

/** The top line of a page under Profile: a back key and a small title (no large screen title). */
@Composable
fun ProfileTopBar(title: String, onBack: () -> Unit, showsBack: Boolean = true, onSettings: (() -> Unit)? = null) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (showsBack) IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
        else Spacer(Modifier.width(24.dp))
        Text(title, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, modifier = Modifier.weight(1f))
        // Settings stays the gear in the top corner, not a page inside Profile (owner, 2026-12-10).
        if (onSettings != null) IconButton(onClick = onSettings) { Icon(Icons.Filled.Settings, L10n.t("Settings")) }
    }
}
