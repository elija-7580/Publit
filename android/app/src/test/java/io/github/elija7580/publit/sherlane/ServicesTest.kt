// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShopParseTest {
    @Test
    fun onlyResultsLinesGiveOffers() {
        val ndjson = """
            {"type":"seller","seller":"s1","name":"Seller","status":"Ok","offers":[]}
            {"type":"results","results":[{"offer":{"offerRef":"of_1","sellerName":"X","price":{"amount":2.5,"currency":"EUR"}}}],"withheldCount":0}
            not json
            {"type":"end","finishedAtUtc":"2026-12-07T10:00:00Z","sellers":1,"results":1}
        """.trimIndent()
        val offers = SherlaneShop.parseResults(ndjson)
        assertEquals(1, offers.size)
        assertEquals("of_1", offers[0].offerRef)
        assertEquals(2.5, offers[0].price!!.amount, 0.0001)
    }

    @Test
    fun orderStatesNameTheKnownNumbers() {
        assertEquals("Issued", ShopOrderStates.label(4))
        assertEquals("In progress", ShopOrderStates.label(3))
    }
}

class TicketUploadTest {
    @Test
    fun multipartBodyCarriesTheFileAndItsBoundary() {
        val body = TicketImport.multipartBody("b1", "ticket\"x.pdf", "application/pdf", byteArrayOf(1, 2, 3)).toString(Charsets.ISO_8859_1)
        assertTrue(body.startsWith("--b1\r\n"))
        assertTrue(body.contains("name=\"file\"; filename=\"ticket_x.pdf\""))
        assertTrue(body.contains("Content-Type: application/pdf"))
        assertTrue(body.endsWith("--b1--\r\n"))
    }
}

class UsualRouteTextTest {
    @Test
    fun aMissingLineSaysSoAndStops() {
        val status = UsualStatusResponse(legs = listOf(UsualLegStatus(lineState = "NotFound", alertsChecked = true)))
        val lines = UsualRouteText.lines(status, listOf("tram 2"))
        assertEquals(1, lines.size)
        assertTrue(lines[0].warning)
        assertTrue(lines[0].text.contains("tram 2"))
    }

    @Test
    fun cleanLegWithCheckedAlertsSaysNoChanges() {
        val status = UsualStatusResponse(legs = listOf(UsualLegStatus(lineState = "Found", alertsChecked = true)))
        val lines = UsualRouteText.changes(status, listOf("bus 3"))
        assertTrue(lines.isEmpty())
    }

    @Test
    fun uncheckedAlertsAreNeverNoChanges() {
        val status = UsualStatusResponse(legs = listOf(UsualLegStatus(lineState = "Found", alertsChecked = false)))
        val lines = UsualRouteText.lines(status, listOf("bus 3"))
        assertTrue(lines.any { it.warning })
        assertFalse(lines.any { !it.warning })
    }
}
