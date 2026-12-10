// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.LostTime
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.TravelLog
import io.github.elija7580.publit.data.TravelStats
import io.github.elija7580.publit.data.TripStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneOffset

/** "Your statistics" (iOS TravelStatsTests): the user's own trips summed on the device. */
class TravelStatsTest {
    private val t0: Instant = Instant.parse("2026-12-06T00:00:00Z")   // a Sunday
    private fun at(min: Double): Instant = t0.plusSeconds((min * 60).toLong())

    private fun leg(line: String, mode: String, start: Double, end: Double, realTime: Boolean = true, distance: Double? = null,
                    stop: String = "at-Wiener-Linien_1") =
        Leg(mode = mode, from = Place(name = "A", stopId = stop, lat = 48.2, lon = 16.37), to = Place(name = "B", lat = 48.3, lon = 16.37),
            startTime = at(start), endTime = at(end), scheduledStartTime = at(start), scheduledEndTime = at(end),
            realTime = realTime, distance = distance, routeShortName = line, tripId = "$line-1")

    private fun trip(id: String, legs: List<Leg>) =
        SavedTrip(id, Itinerary(id = "r-$id", duration = 0, startTime = legs.first().startTime, endTime = legs.last().endTime, legs = legs),
            "A", "B", at(-100.0))

    @Test fun entryKeepsRidesDistanceAndCountry() {
        val t = trip("t", listOf(leg("U6", "SUBWAY", 0.0, 10.0, distance = 5000.0), leg("RJ", "LONG_DISTANCE", 15.0, 75.0, stop = "de-DELFI_x")))
        assertNull(TravelLog.entry(t, at(30.0)))
        val e = TravelLog.entry(t, at(80.0))!!
        assertEquals(5000.0, e.rides[0].meters, 0.1)
        assertEquals(11_120.0, e.rides[1].meters, 50.0)
        assertEquals(listOf("at", "de"), e.rides.map { it.country })
        assertEquals(70 * 60.0, e.rideSeconds, 0.1)
    }

    @Test fun tripsWithoutLiveTimesCountToo() {
        val t = trip("t", listOf(leg("13A", "BUS", 0.0, 10.0, realTime = false)))
        assertNotNull(TravelLog.entry(t, at(20.0)))
        assertNull(LostTime.entry(t, at(20.0)))
    }

    @Test fun co2AgainstTheCar() {
        fun ride(mode: String) = TravelLog.Ride(LostTime.Ride(mode = mode), 10_000.0, 600.0)
        assertEquals((154 - 29) * 10.0, TravelStats.savedGrams(ride("LONG_DISTANCE")), 0.01)
        assertEquals((154 - 83) * 10.0, TravelStats.savedGrams(ride("BUS")), 0.01)
        assertEquals((154 - 54) * 10.0, TravelStats.savedGrams(ride("SUBWAY")), 0.01)
        assertEquals(0.0, TravelStats.savedGrams(ride("FERRY")), 0.0)
    }

    @Test fun summaryForTheYear() {
        fun e(id: String, line: String, mode: String, m: Double) =
            TravelLog.entry(trip(id, listOf(leg(line, mode, m, m + 20, distance = 8000.0))), at(m + 60))!!
        val log = listOf(e("old", "RJ", "LONG_DISTANCE", -60.0 * 24 * 400), e("nov", "S45", "SUBURBAN", -60.0 * 24 * 35),
            e("a", "U6", "SUBWAY", 60.0 * 24 + 450), e("b", "U6", "SUBWAY", 60.0 * 48 + 1020))
        val lost = listOf(LostTime.Entry("a", "", at(60.0 * 24 + 470), at(60.0 * 24 + 474)),
            LostTime.Entry("b", "", at(60.0 * 48 + 1040), at(60.0 * 48 + 1040)))
        val now = at(60.0 * 72)
        val y = TravelStats.summary(log, lost, TravelStats.Period.YEAR, now, ZoneOffset.UTC)
        assertEquals(3, y.trips)
        assertEquals(24_000.0, y.meters, 0.1)
        assertEquals(TravelStats.Punctuality(1, 1, 0), y.punctuality)
        assertEquals(240L, y.lostSeconds)
        assertEquals(12, y.bars.size)
        assertEquals(1, y.bars[10].trips)
        assertEquals(2, y.bars[11].trips)
        assertTrue(y.bars[11].isCurrent)
        assertEquals("U6", y.lines.first().ride.lineName)
        assertNull(y.lines.first().punctuality)
        assertEquals(1, y.heat[0][0])
        assertEquals(1, y.heat[2][1])
        assertEquals(listOf(ModeGroup.SUBURBAN, ModeGroup.SUBWAY), y.modes.map { it.group })
        assertEquals(listOf(TravelStats.CountryCount("at", 3)), y.countries)
        assertEquals(2, TravelStats.summary(log, lost, TravelStats.Period.MONTH, now, ZoneOffset.UTC).trips)
        assertEquals(listOf(2025, 2026), TravelStats.summary(log, lost, TravelStats.Period.ALL, now, ZoneOffset.UTC).bars.map { it.index })
        assertEquals("🇦🇹", TravelStats.flag("at"))
    }

    @Test fun logStaysWhenTheTripIsDeletedAndResetClearsIt() {
        val dir = Files.createTempDirectory("stats").toFile()
        val now = Instant.now()
        val start = (now.epochSecond - t0.epochSecond) / 60.0 - 90
        val store = TripStore(dir)
        val saved = store.save(trip("x", listOf(leg("U6", "SUBWAY", start, start + 20, realTime = false))).itinerary, "A", "B")
        store.recordLostTime()
        assertEquals(1, store.travelLog.size)
        store.remove(saved.id)
        assertEquals(1, store.travelLog.size)
        assertEquals(1, TripStore(dir).travelLog.size)
        store.resetStatistics()
        assertEquals(0, store.travelLog.size)
        dir.deleteRecursively()
    }
}
