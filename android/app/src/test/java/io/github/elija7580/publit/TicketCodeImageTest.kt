// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.tickets.TicketPass
import io.github.elija7580.publit.tickets.TicketRecognizer
import org.junit.Assert.assertSame
import org.junit.Test

class TicketCodeImageTest {
    /** WatchCodeImageTests.testACodeThatCannotBeDrawnAgainHasNoPictureWithoutTheOriginal. */
    @Test fun ean13WithoutOriginalFinishesWithoutAnImage() {
        val code = TicketPass.Barcode(TicketPass.Barcode.Format.EAN13, message = "4006381333931")
        val image = TicketRecognizer.codeImage(TicketPass(barcode = code), original = null, width = 352)
        assertSame(TicketRecognizer.CodeImage.Unavailable, image)
    }

    @Test fun unreadableRedrawnCodeAlsoFinishes() {
        val code = TicketPass.Barcode(TicketPass.Barcode.Format.QR)
        val image = TicketRecognizer.codeImage(TicketPass(barcode = code), original = null, width = 800)
        assertSame(TicketRecognizer.CodeImage.Unavailable, image)
    }
}
