// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.ShortLinks
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Only our own short links (publit.eu/r/ + 7 letters or digits) replace the long share link (ShortLinks on iOS). */
class ShortLinksTest {
    @Test fun onlyOwnShortLinks() {
        assertTrue(ShortLinks.isShort("https://publit.eu/r/Ab3xK9q"))
        assertFalse(ShortLinks.isShort("http://publit.eu/r/Ab3xK9q"))
        assertFalse(ShortLinks.isShort("https://evil.example/r/Ab3xK9q"))
        assertFalse(ShortLinks.isShort("https://publit.eu/r/Ab3xK9q/x"))
        assertFalse(ShortLinks.isShort("https://publit.eu/routenplaner/"))
    }
}
