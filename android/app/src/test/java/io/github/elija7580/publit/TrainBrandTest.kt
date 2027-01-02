// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.LiveMap
import io.github.elija7580.publit.data.ModeStyle
import io.github.elija7580.publit.data.RouteStyled
import io.github.elija7580.publit.data.TrainBrand
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Trains without colours in their feed get their operator's own (5.12.2026, same cases as iOS TrainBrandTests). */
class TrainBrandTest {
    private data class Ride(
        override val mode: String = "SUBURBAN",
        override val routeColor: String? = null,
        override val routeTextColor: String? = null,
        override val routeShortName: String? = null,
        override val displayName: String? = null,
        override val brandAgency: String? = "OEBB Personenverkehr AG Kundenservice",
        override val brandTripId: String? = "20261205_10:12_at-Railway-Current-Reference-Data-2026_220.TA.1-S3-W-j26-1.55.H",
    ) : RouteStyled

    @Test fun viennaSBahnIsBlueAndS45Green() {
        assertEquals(TrainBrand.AUSTRIAN_S_BAHN, Ride(routeShortName = "S3").lineColors.background)
        assertEquals(TrainBrand.VIENNA_S45, Ride(routeShortName = "S45").lineColors.background)
        assertEquals(TrainBrand.AUSTRIAN_S_BAHN, Ride(mode = "REGIONAL_RAIL", routeShortName = "S2").lineColors.background)
    }

    @Test fun railjetIsOebbRedAndNightjetBlue() {
        assertEquals(TrainBrand.OEBB_RED, Ride(mode = "HIGHSPEED_RAIL", routeShortName = "RJX 165").lineColors.background)
        assertEquals(TrainBrand.NIGHTJET, Ride(mode = "NIGHT_RAIL", routeShortName = "NJ 40466").lineColors.background)
        assertEquals("17707F", Ride(mode = "REGIONAL_RAIL", routeShortName = "REX 2514").lineColors.background)
    }

    /** 12.12.2026: the Austrian feed for the 2027 timetable has no line colours; every U-Bahn line was purple. */
    @Test fun viennaUBahnKeepsItsColoursWithoutFeedColours() {
        val trip = "20261212_14:56_at-PTA-Eastern-Region-Flex-2026_426.T2.21-U1-j26-10.12.R"
        for ((line, hex) in mapOf("U1" to "E3000F", "U2" to "A862A4", "U3" to "EF7C00", "U4" to "319F49", "U6" to "9D6830")) {
            assertEquals(line, hex, Ride(mode = "SUBWAY", routeShortName = line, brandAgency = "Wiener Linien GmbH & Co KG", brandTripId = trip).lineColors.background)
        }
        val wl = "Wiener Linien GmbH & Co KG"
        assertEquals("C00808", Ride(mode = "TRAM", routeShortName = "D", brandAgency = wl, brandTripId = trip).lineColors.background)
        assertEquals("0A295D", Ride(mode = "BUS", routeShortName = "13A", brandAgency = wl, brandTripId = trip).lineColors.background)
        assertEquals(ModeStyle.defaultHex("BUS"), Ride(mode = "BUS", routeShortName = "N25", brandAgency = wl, brandTripId = trip).lineColors.background)
        assertEquals("0A295D", Ride(mode = "TRAM", routeShortName = "BB", brandAgency = "Wiener Lokalbahnen GmbH", brandTripId = trip).lineColors.background)
        assertEquals("0065AE", Ride(mode = "SUBWAY", routeColor = "0065ae", routeShortName = "U6", brandTripId = trip).lineColors.background)
        assertEquals(ModeStyle.defaultHex("SUBWAY"), Ride(mode = "SUBWAY", routeShortName = "U1", brandTripId = "20261212_10:12_de-DELFI_1").lineColors.background)
    }

    @Test fun feedColourAlwaysWinsAndOthersUnchanged() {
        assertEquals("E3000F", Ride(routeColor = "e3000f", routeShortName = "S3").lineColors.background)
        val german = Ride(routeShortName = "S1", brandAgency = "DB Regio AG", brandTripId = "20261205_10:12_de-DELFI_123")
        assertEquals(TrainBrand.GERMAN_S_BAHN, german.lineColors.background)
        val swiss = Ride(routeShortName = "S12", brandAgency = "SBB", brandTripId = "20261205_10:12_ch-opentransportdata_1")
        assertEquals(ModeStyle.defaultHex("SUBURBAN"), swiss.lineColors.background)
        assertNull(TrainBrand.hex("BUS", "S3", null, null, "ÖBB-Postbus"))
    }

    @Test fun countryFromFeedIds() {
        assertEquals("at", TrainBrand.country("at-Railway-Current-Reference-Data-2026_3-R44-N", null))
        assertEquals("de", TrainBrand.country(null, "20261205_01:42_de-DELFI_x"))
        assertNull(TrainBrand.country("12345", null))
        assertTrue(TrainBrand.isOebb("ÖBB-Personenverkehr AG"))
        assertTrue(TrainBrand.isSLine("S45"))
        assertFalse(TrainBrand.isSLine("SZ"))
        assertFalse(TrainBrand.isSLine("SBAHN"))
    }

    @Test fun mapUsesTheSameColours() {
        val at = "20261205_10:12_at-Railway-Current-Reference-Data-2026_1"
        assertEquals(TrainBrand.VIENNA_S45, LiveMap.colorHex(null, "SUBURBAN", LiveMap.Tier.CITY, "S45", at))
        assertEquals(TrainBrand.AUSTRIAN_S_BAHN, LiveMap.colorHex(null, "SUBURBAN", LiveMap.Tier.DETAIL, "S7", at))
        assertEquals(TrainBrand.OEBB_RED, LiveMap.colorHex(null, "HIGHSPEED_RAIL", LiveMap.Tier.OVERVIEW, "RJ 252", at))
        assertEquals("17707F", LiveMap.colorHex(null, "REGIONAL_RAIL", LiveMap.Tier.CITY, "R 5", "x_it-trenord_1"))
        assertEquals("1D3F8F", LiveMap.colorHex(null, "REGIONAL_RAIL", LiveMap.Tier.DETAIL, "IC 3037", "x_nl-ns_1"))
        assertNotEquals("trams keep their colour over a city (Dec 2026)", LiveMap.CITY_GREY_HEX, LiveMap.colorHex(null, "TRAM", LiveMap.Tier.CITY, "S1", at))
    }

    /** #434: the live map has no operator; Vienna trams and city buses get their colours by area there (iOS same test). */
    @Test fun viennaNetworkOnTheLiveMapWithoutOperator() {
        val at = "20261221_10:12_at-PTA-Flex-2026_1"
        val karlsplatz = io.github.elija7580.publit.core.LatLon(48.2007, 16.3700)
        val graz = io.github.elija7580.publit.core.LatLon(47.0707, 15.4395)
        assertEquals(TrainBrand.VIENNA_TRAM, LiveMap.colorHex(null, "TRAM", LiveMap.Tier.DETAIL, "D", at, karlsplatz))
        assertEquals(TrainBrand.VIENNA_BUS, LiveMap.colorHex(null, "BUS", LiveMap.Tier.DETAIL, "13A", at, karlsplatz))
        assertNotEquals(TrainBrand.VIENNA_BUS, LiveMap.colorHex(null, "BUS", LiveMap.Tier.DETAIL, "200", at, karlsplatz))
        assertNotEquals(TrainBrand.VIENNA_TRAM, LiveMap.colorHex(null, "TRAM", LiveMap.Tier.DETAIL, "1", at, graz))
        assertEquals(TrainBrand.VIENNA_BUS, LiveMap.colorHex(null, "TRAM", LiveMap.Tier.DETAIL, "WLB", at, io.github.elija7580.publit.core.LatLon(48.0, 16.23)))
        assertNotEquals(TrainBrand.VIENNA_TRAM, LiveMap.colorHex(null, "TRAM", LiveMap.Tier.DETAIL, "D", "x_de-DELFI_1", karlsplatz))
        assertNull(TrainBrand.cityNetwork("BUS", "N25", "Wiener Linien"))
        assertEquals(TrainBrand.VIENNA_BUS, TrainBrand.cityNetwork("BUS", "200", "Wiener Linien GmbH & Co KG"))
    }

    /** #434: agency and line names as Transitous returns them on 02.01.2027, colours as the operators state them (iOS same test). */
    @Test fun linzInnsbruckAndKlagenfurtHaveTheirOwnLineColours() {
        val at = "20270104_08:00_at-PTA-Flex-2027_1"
        fun bg(mode: String, line: String, agency: String) = Ride(mode = mode, routeShortName = line, brandAgency = agency, brandTripId = at).lineColors.background
        val linz = "Linz Linien GmbH"; val ivb = "IVB und Stubaitalbahn GmbH"; val kmg = "KMG Klagenfurt Mobil GmbH"
        assertEquals("E52F75", bg("TRAM", "1", linz)); assertEquals("008035", bg("TRAM", "50", linz))
        assertEquals("C40453", bg("TRAM", "N84", linz)); assertEquals("0095DA", bg("BUS", "N83", linz))
        assertEquals("D09DA4", bg("BUS", "33a", linz)); assertEquals("E0B229", bg("BUS", "192", linz))
        assertEquals("EDACAF", bg("TRAM", "1", ivb)); assertEquals("640016", bg("TRAM", "STB", ivb)); assertEquals("EE88BA", bg("FUNICULAR", "HBB", ivb)); assertEquals("EE6700", bg("BUS", "R", ivb))
        assertEquals("1D724A", bg("BUS", "A", kmg)); assertEquals("3491AC", bg("BUS", "20", kmg))
        // Lines the source does not name, other operators in the same feeds, and Salzburg stay neutral.
        for ((line, agency) in listOf("999" to linz, "670" to "Österreichische Postbus AG", "1" to "Salzburg AG (OBus)", "1" to "Albus"))
            assertEquals(agency, ModeStyle.defaultHex("BUS"), bg("BUS", line, agency))
    }

    /** Graz: the 2027 feed has colours again (trams 939300, buses 008232); they win, nothing is added. */
    @Test fun grazKeepsItsFeedColours() {
        assertEquals("939300", Ride(mode = "TRAM", routeColor = "939300", routeTextColor = "ffffff", routeShortName = "1", brandAgency = "Graz Linien").lineColors.background)
        assertNull(TrainBrand.cityNetwork("TRAM", "1", "Graz Linien"))
    }

    @Test fun everyCityLineIsReadableOnItsColour() {
        fun luminance(hex: String) = listOf(0.2126, 0.7152, 0.0722).withIndex().sumOf { (i, w) ->
            val c = hex.substring(i * 2, i * 2 + 2).toInt(16) / 255.0
            w * if (c <= 0.03928) c / 12.92 else Math.pow((c + 0.055) / 1.055, 2.4)
        }
        val all = TrainBrand.LINZ_LINES.map { Triple("TRAM", it, "Linz Linien GmbH") } + TrainBrand.INNSBRUCK_LINES.map { Triple("TRAM", it, "IVB und Stubaitalbahn GmbH") } +
            TrainBrand.KLAGENFURT_LINES.map { Triple("BUS", it, "KMG Klagenfurt Mobil GmbH") }
        for ((mode, entry, agency) in all) {
            val pair = Ride(mode = mode, routeShortName = entry.key, brandAgency = agency).lineColors
            assertEquals(entry.key, entry.value, pair.background)
            val a = luminance(pair.background); val b = luminance(pair.text)
            assertTrue(agency + " " + entry.key, (maxOf(a, b) + 0.05) / (minOf(a, b) + 0.05) >= 4.5)
        }
    }

    @Test fun cityLinesOnTheLiveMapWithoutOperator() {
        val at = "20270104_08:00_at-PTA-Flex-2027_1"
        fun hex(mode: String, line: String, lat: Double, lon: Double) =
            LiveMap.colorHex(null, mode, LiveMap.Tier.DETAIL, line, at, io.github.elija7580.publit.core.LatLon(lat, lon))
        assertEquals("A5027D", hex("TRAM", "3", 48.3040, 14.2865))
        assertEquals("89CEEA", hex("BUS", "C", 47.2633, 11.4008))
        assertEquals("E6331C", hex("BUS", "C", 46.6250, 14.3050))
        assertEquals("regional bus", LiveMap.colorHex(null, "BUS", LiveMap.Tier.DETAIL, "670", at), hex("BUS", "670", 48.3040, 14.2865))
    }
}
