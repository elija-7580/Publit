// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppPreferencesTest {
    @Test fun storedAppearanceReadsBackAndDefaultsToThePhone() {
        assertEquals(AppearanceChoice.DARK, AppearanceChoice.fromRaw("dark"))
        assertEquals(AppearanceChoice.LIGHT, AppearanceChoice.fromRaw("light"))
        assertEquals(AppearanceChoice.SYSTEM, AppearanceChoice.fromRaw("system"))
        assertEquals(AppearanceChoice.SYSTEM, AppearanceChoice.fromRaw(null))
        assertEquals(AppearanceChoice.SYSTEM, AppearanceChoice.fromRaw("purple"))
    }

    @Test fun appearanceDecidesDarkColours() {
        assertTrue(AppearanceChoice.DARK.isDark(systemDark = false))
        assertFalse(AppearanceChoice.LIGHT.isDark(systemDark = true))
        assertTrue(AppearanceChoice.SYSTEM.isDark(systemDark = true))
        assertFalse(AppearanceChoice.SYSTEM.isDark(systemDark = false))
    }

    @Test fun everyChoiceKeepsItsRawValue() {
        AppearanceChoice.entries.forEach { assertEquals(it, AppearanceChoice.fromRaw(it.raw)) }
    }

    @Test fun languagesAreTheFifteenAppLanguages() {
        assertEquals(15, AppLanguages.all.size)
        assertEquals(15, AppLanguages.all.map { it.tag }.toSet().size)
        assertTrue(AppLanguages.all.any { it.tag == "pt-PT" })
    }

    @Test fun storedLanguageMustBeOneOfPublitsOwn() {
        assertEquals("de", AppLanguages.tagOrNull("de"))
        assertNull(AppLanguages.tagOrNull("xx"))
        assertNull(AppLanguages.tagOrNull(null))
    }

    @Test fun localeOfALanguageAndSameAsPhone() {
        val pt = AppLanguages.localeFor("pt-PT")!!
        assertEquals("pt", pt.language)
        assertEquals("PT", pt.country)
        assertNull(AppLanguages.localeFor(null))
        assertNull(AppLanguages.localeFor("xx"))
    }
}
