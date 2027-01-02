// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.content.SharedPreferences

/**
 * The map at the top of a list (`MapHero`, and the map behind the board on Nearby) can be hidden and brought
 * back (#510, iOS `MapAtTop`): one choice for every screen that has one, kept between launches. The full maps
 * (station map, live trip) do not depend on it.
 */
class MapAtTop(private val prefs: SharedPreferences) {
    /** Shown until someone hides it. */
    var shown: Boolean
        get() = prefs.getBoolean(KEY, true)
        set(value) = prefs.edit().putBoolean(KEY, value).apply()

    /** What the top of a list holds: no map on this screen, only the "Show map" key, or the map. */
    enum class Slot { NONE, SHOW_KEY, MAP }

    companion object {
        const val KEY = "mapAtTop"

        fun slot(hasMap: Boolean, shown: Boolean): Slot = when {
            !hasMap -> Slot.NONE
            shown -> Slot.MAP
            else -> Slot.SHOW_KEY
        }
    }
}
