// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.L10n
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/** Chinese devices report zh-TW, zh-HK or zh-Hant-TW, while the strings are zh-Hans / zh-Hant (as in the iOS catalog). */
class LanguageTagsTest {
    private fun first(tag: String, available: Set<String>) =
        L10n.languageTags(Locale.forLanguageTag(tag)).first { it in available }

    private val available = setOf("en", "de", "zh-Hans", "zh-Hant", "ja", "ko", "ar", "th", "pt-PT")

    @Test fun traditionalChinese() {
        for (tag in listOf("zh-TW", "zh-HK", "zh-MO", "zh-Hant-TW", "zh-Hant-SG")) assertEquals(tag, "zh-Hant", first(tag, available))
    }

    @Test fun simplifiedChinese() {
        for (tag in listOf("zh-CN", "zh-SG", "zh", "zh-Hans-CN", "zh-Hans-HK")) assertEquals(tag, "zh-Hans", first(tag, available))
    }

    @Test fun otherLanguagesUnchanged() {
        assertEquals("ja", first("ja-JP", available))
        assertEquals("ko", first("ko-KR", available))
        assertEquals("ar", first("ar-EG", available))
        assertEquals("th", first("th-TH", available))
        assertEquals("pt-PT", first("pt-PT", available))
        assertEquals("de", first("de-AT", available))
        assertTrue(L10n.languageTags(Locale.forLanguageTag("fr-FR")).none { it.startsWith("zh") })
    }
}
