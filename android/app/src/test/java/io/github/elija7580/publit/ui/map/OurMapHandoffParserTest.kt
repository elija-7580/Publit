// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui.map

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OurMapHandoffParserTest {
    private val base = "https://map.example.test"
    private val parser = OurMapHandoffParser

    @Test
    fun journeyFromTheMapIsHandedOverAsSent() {
        val legs = "[{\"mode\":\"Bus\"}]"
        val url = "$base/__gtapp/journey?legs=" + parser.encode(legs)
        assertEquals(MapNavigation.Handoff(OurMapHandoff.Journey(legs)), parser.classify(url, base))
    }

    @Test
    fun oversizedJourneyIsRefusedNotOpened() {
        val big = "x".repeat(OurMapHandoffParser.MAX_PAYLOAD_CHARS + 1)
        assertEquals(OurMapHandoff.Refused("journey"), parser.parseHandoff("journey", "legs=$big"))
    }

    @Test
    fun sentinelFromAnotherOriginIsBlocked() {
        assertEquals(MapNavigation.Block, parser.classify("https://evil.example/__gtapp/session?reason=expired", base))
        // The same host on another port is another origin.
        assertEquals(MapNavigation.Block, parser.classify("https://map.example.test:8443/__gtapp/session", base))
    }

    @Test
    fun mapPagesAndBlankPageAreInternal() {
        assertEquals(MapNavigation.Internal, parser.classify("$base/map/public.html?host=app", base))
        assertEquals(MapNavigation.Internal, parser.classify("about:blank", base))
    }

    @Test
    fun foreignLinksOpenOnlyOverHttps() {
        assertEquals(MapNavigation.External("https://other.example/notice"), parser.classify("https://other.example/notice", base))
        assertEquals(MapNavigation.Block, parser.classify("http://other.example/notice", base))
        assertEquals(MapNavigation.Block, parser.classify("intent://scan#Intent;end", base))
        assertEquals(MapNavigation.Block, parser.classify(null, base))
    }

    @Test
    fun legacySchemeIsBlocked() {
        assertEquals(MapNavigation.Block, parser.classify("gtapp://stop?id=12&onestop=abc&name=Trg%20Bana", base))
    }

    @Test
    fun dockStarNeedsADockKey() {
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("stop", "id=12&onestop=stop:1&name=X&kind=dock"))
        assertEquals(
            OurMapHandoff.Stop(12, "dock:9", "X", true),
            parser.parseHandoff("stop", "id=12&onestop=dock:9&name=X&kind=dock"),
        )
    }

    @Test
    fun unknownSentinelIsIgnored() {
        assertEquals(MapNavigation.Handoff(OurMapHandoff.Ignored), parser.classify("$base/__gtapp/whatever?x=1", base))
    }

    @Test
    fun sessionAndLocationKinds() {
        assertEquals(OurMapHandoff.Session, parser.parseHandoff("session", "reason=expired"))
        assertEquals(OurMapHandoff.Location, parser.parseHandoff("location", "reason=denied"))
    }

    @Test
    fun reportNeedsAPositiveStationId() {
        assertEquals(OurMapHandoff.Report(7, "abc", "Trg"), parser.parseHandoff("report", "id=7&onestop=abc&name=Trg"))
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("report", "id=0"))
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("report", "id=+7"))
    }

    @Test
    fun removedCompareAndOfflineBoardAreIgnored() {
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("compare", "itins=%5B%5D"))
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("offlineboard", "id=7"))
    }

    @Test
    fun plusStaysPlusAndUtf8Decodes() {
        assertEquals(OurMapHandoff.Filters("a+b+cé"), parser.parseHandoff("filters", "state=a%2Bb+c%C3%A9"))
    }

    @Test
    fun pricesTimesBecomeUtcInstants() {
        val itins = "[[{\"startTime\":\"2026-12-07T10:05:00+01:00\",\"endTime\":\"2026-12-07T11:00:00+01:00\",\"mode\":\"Train\"}]]"
        val handoff = parser.parseHandoff("prices", "req=abc-1&keys=0&itins=" + parser.encode(itins))
        val prices = handoff as OurMapHandoff.Prices
        assertEquals(listOf(0), prices.keys)
        val text = prices.itineraries.toString()
        assertTrue(text, text.contains("\"startTime\":\"2026-12-07T09:05:00Z\""))
        assertTrue(text, text.contains("\"endTime\":\"2026-12-07T10:00:00Z\""))
    }

    @Test
    fun pricesWithABadShapeAreIgnored() {
        val itins = "[[{\"startTime\":\"2026-12-07T10:05:00+01:00\"}]]"
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("prices", "req=ABC&keys=0&itins=" + parser.encode(itins)))
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("prices", "req=abc-1&keys=0,0&itins=" + parser.encode(itins)))
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("prices", "req=abc-1&keys=20&itins=" + parser.encode(itins)))
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("prices", "req=abc-1&keys=0,1&itins=" + parser.encode(itins)))
        val noOffset = "[[{\"startTime\":\"2026-12-07 10:05\"}]]"
        assertEquals(OurMapHandoff.Ignored, parser.parseHandoff("prices", "req=abc-1&keys=0&itins=" + parser.encode(noOffset)))
    }

    @Test
    fun sessionRenewalIsAtMostTwiceAMinute() {
        val limiter = OurMapHandoffParser.SessionRenewLimiter()
        assertTrue(limiter.tryBegin(0L))
        assertTrue(limiter.tryBegin(1_000L))
        assertFalse(limiter.tryBegin(2_000L))
        assertTrue(limiter.tryBegin(60_000L))
    }

    @Test
    fun summaryTakesLookupFailuresOutOfUnknown() {
        val price = JourneyPricePart(
            totals = listOf(PriceTotalPart("EUR", 2.5)),
            tickets = listOf(PriceTicketPart("LookupFailed")),
            unknownPriceCount = 2,
        )
        val text = OurMapHandoffParser.summarize(3, price).toString()
        assertTrue(text, text.contains("\"key\":3"))
        assertTrue(text, text.contains("\"unknown\":1"))
        assertTrue(text, text.contains("\"unchecked\":1"))
        assertTrue(text, text.contains("\"failed\":false"))
    }

    @Test
    fun invalidCurrencyIsDropped() {
        val price = JourneyPricePart(totals = listOf(PriceTotalPart("eur", 2.5)))
        assertTrue(OurMapHandoffParser.summarize(0, price).toString().contains("\"totals\":[]"))
    }

    @Test
    fun answerScriptIsTheOnlyInjectionShape() {
        val script = OurMapHandoffParser.answerScript("abc-1", listOf(OurMapHandoffParser.failedItem(0)))
        assertTrue(script, script.startsWith("window.gtSetPrices&&window.gtSetPrices("))
        assertTrue(script, script.contains("\"req\":\"abc-1\""))
        assertTrue(script, script.contains("\"failed\":true"))
        assertTrue(script, script.endsWith(")"))
    }

    @Test
    fun entryUrlCarriesTheTicketAndTheMapPage() {
        val url = OurMapHandoffParser.entryUrl("t+1/2", "https://m.example/", "hr")
        assertTrue(url, url.startsWith("https://m.example/app/session/web?"))
        assertTrue(url, url.contains("ticket=t%2B1%2F2"))
        assertTrue(url, url.endsWith("next=%2Fmap%2Fpublic.html%3Flang%3Dhr%26host%3Dapp%26askloc%3D1%26prices%3D1"))
    }
}
