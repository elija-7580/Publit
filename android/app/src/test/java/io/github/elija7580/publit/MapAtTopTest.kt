// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import android.content.SharedPreferences
import io.github.elija7580.publit.data.MapAtTop
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The map at the top of a list can be hidden and brought back (#510, same cases as iOS MapAtTopTests). */
class MapAtTopTest {
    private val stored = mutableMapOf<String, Any?>()

    private val editor: SharedPreferences.Editor = Proxy.newProxyInstance(javaClass.classLoader,
        arrayOf(SharedPreferences.Editor::class.java)) { proxy, method, args ->
        when (method.name) {
            "putBoolean" -> { stored[args[0] as String] = args[1]; proxy }
            "apply" -> null
            else -> error(method.name)
        }
    } as SharedPreferences.Editor

    private val prefs: SharedPreferences = Proxy.newProxyInstance(javaClass.classLoader,
        arrayOf(SharedPreferences::class.java)) { _, method, args ->
        when (method.name) {
            "getBoolean" -> stored[args[0] as String] ?: args[1]
            "edit" -> editor
            else -> error(method.name)
        }
    } as SharedPreferences

    @Test fun mapIsShownUntilSomeoneHidesIt() = assertTrue(MapAtTop(prefs).shown)

    @Test fun choiceIsRememberedBothWays() {
        MapAtTop(prefs).shown = false
        assertFalse(MapAtTop(prefs).shown)
        MapAtTop(prefs).shown = true
        assertTrue(MapAtTop(prefs).shown)
    }

    @Test fun hiddenMapLeavesTheKeyThatBringsItBack() {
        assertEquals(MapAtTop.Slot.MAP, MapAtTop.slot(hasMap = true, shown = true))
        assertEquals(MapAtTop.Slot.SHOW_KEY, MapAtTop.slot(hasMap = true, shown = false))
    }

    /** Nearby with its own map switched off, or without a location: no key either. */
    @Test fun screenWithoutAMapGetsNoKey() {
        assertEquals(MapAtTop.Slot.NONE, MapAtTop.slot(hasMap = false, shown = true))
        assertEquals(MapAtTop.Slot.NONE, MapAtTop.slot(hasMap = false, shown = false))
    }
}
