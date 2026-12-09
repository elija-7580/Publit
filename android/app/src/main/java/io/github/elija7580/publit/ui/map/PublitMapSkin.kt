// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.map

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import io.github.elija7580.publit.ui.Ink
import io.github.elija7580.publit.ui.Signature

/**
 * Publit's look on the map page, inside the app only (owner, 2026-12-09). The page keeps its layout and behaviour; the
 * app sets the page's own design tokens (`--accent`, `--bg`, … in `map/public.html`) to Publit's "Ink & Dot" colours,
 * so a browser or another client sees the page unchanged. Only these fixed colour and radius values are set: no markup,
 * no data, no token.
 */
object PublitMapSkin {
    private fun hex(c: Color): String = String.format("#%06X", c.toArgb() and 0xFFFFFF)

    /** The page's tokens in Publit's colours; `:root:root` outranks the page's own `:root` blocks, light and dark. */
    fun css(ink: Ink): String = buildString {
        append(":root:root{")
        append("--page:${hex(ink.ground)};--bg:${hex(ink.surface)};--bg-2:${hex(ink.ground)};--hover:${hex(ink.fill)};")
        append("--line:${hex(ink.hairline)};--line-2:${hex(ink.hairline)};--grab:${hex(ink.muted)};")
        append("--text:${hex(ink.ink)};--text-2:${hex(ink.ink)};--text-3:${hex(ink.muted)};--text-4:${hex(ink.muted)};")
        append("--accent:${hex(ink.ink)};--accent-hover:${hex(ink.ink)};--accent-fg:${hex(ink.onInk)};")
        append("--accent-line:${hex(Signature)};--accent-text:${hex(ink.ink)};--accent-soft:${hex(ink.fill)};")
        append("--chip-line:${hex(ink.hairline)};--chip-text:${hex(ink.ink)};--warn-text:${hex(ink.delay)};")
        append("--scheme:${if (ink.dark) "dark" else "light"};--radius-m:14px;--radius-l:20px;}")
    }

    /** The script that puts [css] in the page (replacing an earlier copy), run after each page load. */
    fun script(css: String): String {
        val quoted = org.json.JSONObject.quote(css)
        return "(function(){var s=document.getElementById('publit-skin');" +
            "if(!s){s=document.createElement('style');s.id='publit-skin';document.head.appendChild(s);}" +
            "s.textContent=$quoted;})();"
    }
}
