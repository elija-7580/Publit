// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.*
import io.github.elija7580.publit.offline.OfflineAnswers
import io.github.elija7580.publit.offline.OfflinePack
import io.github.elija7580.publit.offline.OfflineRouter
import java.io.File
import java.nio.ByteBuffer
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

/** Same fixture, station pairs and vehicle grid as JourneyPerformanceTests.swift. */
class JourneyPerformanceTest {
    private fun sample(name: String, expected: Int, work: () -> Int) {
        assertEquals(expected, work())
        if (System.getenv("PUBLIT_PERF") != "1") return
        repeat(150) { assertEquals(expected, work()) }
        val times = List(11) {
            val start = System.nanoTime()
            var total = 0
            repeat(50) { total += work() }
            val elapsed = System.nanoTime() - start
            assertEquals(expected * 50, total)
            elapsed / 50_000_000.0
        }
        println("PERF $name ${times.sorted()[5]} ms ($expected)")
    }

    @Test fun previewRequiresAnExactWarmQuery() = runBlocking {
        var requests = 0
        val client = TransitousClient(transport = {
            requests++
            200 to """[{"type":"STOP","name":"Krems","id":"s1","lat":48.41,"lon":15.6}]"""
        })
        val near = LatLon(48.41, 15.6)
        assertNull(client.cachedGeocode("Krems", near, "de"))
        val matches = client.geocode("Krems", near, "de")
        assertNull(client.cachedGeocode("Krem", near, "de"))
        assertNull(client.cachedGeocode("Krems", null, "de"))
        assertNull(client.cachedGeocode("Krems", near, "en"))
        assertNull(client.cachedGeocode("Krems", near, "de", "STOP"))
        sample("warm-search", 1) { SearchBias.nearFirst(client.cachedGeocode("Krems", near, "de").orEmpty(), near).size }
        assertSame(matches, client.cachedGeocode("Krems", near, "de"))
        assertEquals(1, requests)
    }

    @Test fun offlinePage() {
        val pack = System.getenv("PUBLIT_PERF_PACK")?.let { OfflinePack.open(File(it)) }
            ?: OfflinePack(ByteBuffer.wrap(javaClass.getResourceAsStream("/offline_mini.timetable")!!.use { it.readBytes() }))
        pack.check()
        val router = OfflineRouter(pack)
        fun access(at: LatLon) = pack.stopsNear(at, 800.0).map { OfflineRouter.Access(it.stop, it.metres.toInt(), it.metres) }
        val query = OfflineRouter.Query(access(LatLon(47.0001, 11.0001)), access(LatLon(47.2, 11.3)), 1805698500L)
        val page = router.list(query, count = 4)
        assertEquals(listOf(1805698787L, 1805699087L, 1805702387L, 1805702687L), page.journeys.map { it.departure })
        assertEquals(1805702688L, page.frontier)
        sample("offline", 4) { router.list(query, count = 4).journeys.size }

        val url = "https://api.transitous.org/api/v6/plan?fromPlace=47.0001,11.0001&toPlace=47.2,11.3&minTransferTime=2&numItineraries=4"
        val request = requireNotNull(OfflineAnswers.Request.of(url))
        val answers = OfflineAnswers(pack)
        val now = java.time.Instant.ofEpochSecond(1805698500L)
        sample("offline-plan", 4) { (answers.answer(request, now) as PlanResponse).itineraries.size }

        val station = pack.coordinate(0)
        val other = LatLon(station.lat + 0.0005, station.lon)
        assertTrue(pack.stopsNear(station, 100.0).any { it.stop == 0 && it.metres == 0.0 })
        assertFalse(pack.stopsNear(other, 40.0).any { it.stop == 0 })
        assertTrue(pack.stopsNear(other, 100.0).any { it.stop == 0 && it.metres > 50 })
        repeat(2) { assertEquals(listOf(3), pack.stops("at-valley_S")) }
    }

    @Test fun latePlatformStillContributesModesAfterTheMapLimit() {
        val stops = List(MapStation.MAX_STATIONS + 1) { i ->
            MapStop("$i", "$i", null, 48.0, 16.0, (500 - i).toDouble(), listOf("RAIL"))
        } + MapStop("0", "late", null, 48.0, 16.0, 0.0, listOf("BUS"))
        val pins = MapStation.group(stops)
        assertEquals(MapStation.MAX_STATIONS, pins.size)
        assertEquals(listOf("BUS", "RAIL"), pins.first().modes)
        assertEquals("249", pins.last().id)
    }

    @Test fun dateLineAndPolarBadgesKeepRailPriority() {
        fun vehicle(mode: String, lat: Double, lon: Double) =
            LiveVehicle(mode, mode, mode, "000000", LatLon(lat, lon), null, "X", 0, true)
        for ((lat, a, b) in listOf(Triple(0.0, -179.9999, 179.9999), Triple(89.99999, 0.0, 120.0))) {
            val pair = listOf(vehicle("BUS", lat, a), vehicle("RAIL", lat, b))
            assertEquals(listOf(true, false), LiveMap.declutter(pair, 1.0).map { it.compact })
        }
    }

    @Test fun journey() {
        val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
        val data = javaClass.getResourceAsStream("/plan_arrive_by_slow_direct.json")!!.bufferedReader().use { it.readText() }
        val routes = json.decodeFromString<PlanResponse>(data).itineraries
        sample("routes", 5) { SmartRouting.pruned(routes).size }
        val pages = List(4) { routes }.flatten()
        sample("pages", 5) { SmartRouting.pruned(pages).size }
        val stops = List(2000) { i ->
            MapStop("Bahnhof ${i / 2}", "$i", null, 48.2, 16.37, (i % 50).toDouble(), listOf(if (i % 2 == 0) "BUS" else "RAIL"))
        }
        sample("stations", 250) { MapStation.group(stops).size }
        val vehicles = List(500) { i ->
            val p = LatLon(48 + (i / 25) * 0.002, 16 + (i % 25) * 0.003)
            LiveVehicle("$i", "U", if (i % 2 == 0) "BUS" else "RAIL", "000000", p, null, "X", 0, true)
        }
        sample("badges", 500) { LiveMap.declutter(vehicles, 4.0).count { !it.compact } }
    }
}
