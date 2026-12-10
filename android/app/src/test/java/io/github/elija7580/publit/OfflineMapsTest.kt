// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.InstalledPack
import io.github.elija7580.publit.data.MapPackEntry
import io.github.elija7580.publit.data.MapPackValidation
import io.github.elija7580.publit.data.MapPacks
import io.github.elija7580.publit.data.OfflineDecision
import io.github.elija7580.publit.data.OfflineMapStyle
import io.github.elija7580.publit.data.PackCheck
import io.github.elija7580.publit.data.PackPart
import io.github.elija7580.publit.data.PackStatus
import io.github.elija7580.publit.data.ScheduleBoard
import io.github.elija7580.publit.data.ScheduleBoarding
import io.github.elija7580.publit.data.SchedulePackMeta
import io.github.elija7580.publit.data.ScheduleService
import io.github.elija7580.publit.data.ScheduleState
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Offline maps (10.12.2026): the catalogue, updates, download checks, the offline decision, the timetable and the style. */
class OfflineMapsTest {
    private val catalogue = """[
      {"id":"hr","displayName":"Croatia","sizeBytes":1000,"builtUtc":"2026-12-01T03:00:00","packVersion":1,"mapEnabled":true,
       "hasRouting":true,"scheduleEnabled":true,"scheduleSizeBytes":200,"scheduleBuiltUtc":"2026-12-02T04:00:00Z",
       "scheduleSha256":"ABCDEF","countryId":3,"somethingNew":1},
      {"id":"si","displayName":"Slovenia","sizeBytes":0,"builtUtc":"0001-01-01T00:00:00","packVersion":1,"mapEnabled":true,
       "scheduleEnabled":false,"scheduleSizeBytes":null,"scheduleBuiltUtc":null,"scheduleSha256":""},
      {"id":"at","displayName":"Austria","sizeBytes":5,"builtUtc":"2026-12-01T00:00:00Z","packVersion":2,"mapEnabled":true},
      {"id":"../x","displayName":"Bad","sizeBytes":5,"builtUtc":"2026-12-01T00:00:00Z","packVersion":1,"mapEnabled":true}
    ]"""

    @Test fun catalogueParsesLeniently() {
        val list = MapPacks.parseCatalogue(catalogue)
        assertEquals(listOf("hr", "si", "at"), list.map { it.id })
        val hr = list[0]
        // No zone means UTC; the year 1 is "never built".
        assertEquals(Instant.parse("2026-12-01T03:00:00Z"), hr.mapBuilt)
        assertEquals(Instant.parse("2026-12-02T04:00:00Z"), hr.scheduleBuilt)
        assertTrue(hr.mapDownloadable && hr.scheduleDownloadable)
        assertNull(list[1].mapBuilt)
        assertFalse(list[1].mapDownloadable)
        assertFalse(list[1].scheduleDownloadable)
        // A container version this build cannot read is not offered.
        assertFalse(list[2].mapDownloadable)
    }

    private fun entry(mapBuilt: String = "2026-12-01T00:00:00Z", scheduleBuilt: String = "2026-12-01T00:00:00Z", sha: String? = "aa") =
        MapPackEntry("hr", "Croatia", 1000, mapBuilt, 1, true, true, true, 200, scheduleBuilt, sha, 3)

    @Test fun updatesFollowTheCatalogue() {
        val e = entry()
        assertEquals(setOf(PackPart.MAP, PackPart.SCHEDULE), MapPacks.partsToDownload(e, null))
        assertEquals(PackStatus.AVAILABLE, MapPacks.status(e, null))
        val have = MapPacks.installed(e, null, setOf(PackPart.MAP, PackPart.SCHEDULE), null)
        assertEquals(emptySet<PackPart>(), MapPacks.partsToDownload(e, have))
        assertEquals(PackStatus.INSTALLED, MapPacks.status(e, have))
        // A newer map build: only the map.
        assertEquals(setOf(PackPart.MAP), MapPacks.partsToDownload(entry(mapBuilt = "2026-12-05T00:00:00Z"), have))
        // Another timetable hash (case ignored when equal): only the timetable.
        assertEquals(setOf(PackPart.SCHEDULE), MapPacks.partsToDownload(entry(sha = "bb"), have))
        assertEquals(emptySet<PackPart>(), MapPacks.partsToDownload(entry(sha = "AA"), have))
        // Without hashes, a later build date decides.
        val noHash = MapPacks.installed(entry(sha = null), null, setOf(PackPart.SCHEDULE), null)
        assertEquals(setOf(PackPart.SCHEDULE), MapPacks.partsToDownload(entry(scheduleBuilt = "2026-12-03T00:00:00Z", sha = null), noHash).intersect(setOf(PackPart.SCHEDULE)))
        assertEquals(PackStatus.UPDATE_AVAILABLE, MapPacks.status(entry(mapBuilt = "2026-12-05T00:00:00Z"), have))
        // A platform without maps (iPhone) asks only for the timetable.
        assertEquals(setOf(PackPart.SCHEDULE), MapPacks.partsToDownload(e, null, wantsMap = false))
        // A pack the catalogue no longer lists stays installed (and can be deleted).
        assertEquals(PackStatus.INSTALLED, MapPacks.status(null, have))
    }

    @Test fun downloadsAreChecked() {
        assertEquals(PackCheck.OK, MapPackValidation.size(1000, 1000))
        assertEquals(PackCheck.INCOMPLETE, MapPackValidation.size(999, 1000))
        val hash = MapPackValidation.hex(MessageDigest.getInstance("SHA-256").digest("hello".toByteArray()))
        assertEquals("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824", hash)
        assertEquals(PackCheck.OK, MapPackValidation.sha256(hash, hash.uppercase()))
        assertEquals(PackCheck.DAMAGED, MapPackValidation.sha256(hash, "00"))
        assertEquals(PackCheck.OK, MapPackValidation.sha256(hash, ""))
    }

    private fun header(minLon: Double, minLat: Double, maxLon: Double, maxLat: Double, version: Int = 3): ByteArray {
        val b = ByteBuffer.allocate(127).order(ByteOrder.LITTLE_ENDIAN)
        b.put("PMTiles".toByteArray()); b.put(version.toByte())
        b.position(100); b.put(0); b.put(14)
        b.putInt((minLon * 1e7).toInt()); b.putInt((minLat * 1e7).toInt()); b.putInt((maxLon * 1e7).toInt()); b.putInt((maxLat * 1e7).toInt())
        return b.array()
    }

    @Test fun pmtilesHeaderGivesTheBox() {
        val box = MapPackValidation.pmtilesHeader(header(13.4, 42.3, 19.5, 46.6))
        assertNotNull(box)
        assertEquals(42.3, box!!.minLat, 1e-6)
        assertEquals(19.5, box.maxLon, 1e-6)
        assertEquals(14, box.maxZoom)
        assertNull(MapPackValidation.pmtilesHeader(header(13.4, 42.3, 19.5, 46.6, version = 2)))
        assertNull(MapPackValidation.pmtilesHeader(ByteArray(20)))
        assertNull(MapPackValidation.pmtilesHeader(header(19.5, 42.3, 13.4, 46.6)))
    }

    @Test fun offlineOnlyWhenReallyOffline() {
        assertEquals(OfflineDecision.Board.SHOW_ERROR, OfflineDecision.board(failedWithoutAnswer = true, deviceOffline = false, packHolds = true))
        assertEquals(OfflineDecision.Board.SHOW_ERROR, OfflineDecision.board(failedWithoutAnswer = false, deviceOffline = true, packHolds = true))
        assertEquals(OfflineDecision.Board.USE_PACK, OfflineDecision.board(failedWithoutAnswer = true, deviceOffline = true, packHolds = true))
        assertEquals(OfflineDecision.Board.NO_PACK, OfflineDecision.board(failedWithoutAnswer = true, deviceOffline = true, packHolds = false))
        val pack = InstalledPack("hr", "Croatia", mapSizeBytes = 10, minLat = 42.3, minLon = 13.4, maxLat = 46.6, maxLon = 19.5)
        assertEquals(pack, OfflineDecision.covering(listOf(pack), LatLon(45.81, 15.98)))
        assertNull(OfflineDecision.covering(listOf(pack), LatLon(48.2, 16.37)))
        assertFalse(OfflineDecision.useOfflineMap(false, listOf(pack)))
        assertTrue(OfflineDecision.useOfflineMap(true, listOf(pack)))
    }

    private val zagreb = ZoneId.of("Europe/Zagreb")

    private fun boarding(trip: Long, start: Int, dep: Int = 0, seq: Int = 0, first: Int = 0, last: Int = 3, service: Long = 1,
                         loop: Boolean = false, exact: Boolean = true) =
        ScheduleBoarding(trip, service, start, dep, seq, first, last, "6", "Črnomerec – Sopot", 0, "Sopot", "Črnomerec", "Sopot", loop, exact)

    @Test fun timetableBoardInThePlacesZone() {
        // Wednesday 9 Dec 2026, 22:30 in Zagreb.
        val from = Instant.parse("2026-12-09T21:30:00Z")
        val weekdays = ScheduleService(1, 0b0011111, 20261201, 20261231)
        val boardings = listOf(
            boarding(1, 22 * 3600 + 40 * 60),           // 22:40 today
            boarding(2, 24 * 3600 + 30 * 60),           // 00:30, after midnight on today's service day
            boarding(3, 22 * 3600 + 45 * 60, seq = 3),  // the pattern's last stop: nobody boards there
            boarding(4, 10 * 3600),                     // this morning: gone
        )
        val out = ScheduleBoard.departures(boardings, mapOf(1L to weekdays), emptyMap(), zagreb, from, from.plusSeconds(4 * 3600), 10)
        assertEquals(listOf(1L, 2L), out.map { it.tripId })
        assertEquals(Instant.parse("2026-12-09T21:40:00Z"), out[0].at)
        assertEquals(Instant.parse("2026-12-09T23:30:00Z"), out[1].at)
        assertEquals("Črnomerec → Sopot", out[0].direction)
        assertEquals("6", out[0].routeName)
    }

    @Test fun calendarExceptionsAndWeekdays() {
        val weekdays = ScheduleService(1, 0b0011111, 20261201, 20261231)
        val sat = LocalDate.of(2026, 12, 12)
        val fri = LocalDate.of(2026, 12, 25)
        assertFalse(ScheduleBoard.runsOn(weekdays, sat, emptyMap()))
        assertTrue(ScheduleBoard.runsOn(weekdays, sat, mapOf((1L to 20261212) to true)))
        assertFalse(ScheduleBoard.runsOn(weekdays, fri, mapOf((1L to 20261225) to false)))
        assertFalse(ScheduleBoard.runsOn(weekdays, LocalDate.of(2027, 1, 4), emptyMap()))
    }

    @Test fun serviceDayAcrossTheClockChange() {
        // 29 Mar 2026: clocks go forward at 02:00 in Zagreb; the service day starts at noon (summer time) less 12 h, which is
        // 22:00 UTC the day before (23:00 on the wall clock), not midnight.
        assertEquals(Instant.parse("2026-03-28T22:00:00Z"),ScheduleBoard.serviceDayStart(LocalDate.of(2026, 3, 29), zagreb))
        // A 08:00 departure is 08:00 on the wall clock (06:00 UTC, summer time).
        val start = ScheduleBoard.serviceDayStart(LocalDate.of(2026, 3, 29), zagreb).plusSeconds(8 * 3600)
        assertEquals(Instant.parse("2026-03-29T06:00:00Z"), start)
    }

    @Test fun directionsAndLoops() {
        assertEquals("Črnomerec ↻", ScheduleBoard.direction(boarding(1, 0, loop = true)))
        assertEquals("Sopot", ScheduleBoard.direction(boarding(1, 0, first = 0, last = 0)))
        assertTrue(ScheduleBoard.boardable(boarding(1, 0, seq = 0, first = 0, last = 0)))
        assertTrue(ScheduleBoard.departures(listOf(boarding(9, 3600, exact = false)), mapOf(1L to ScheduleService(1, 0x7f, 20260101, 20271231)),
            emptyMap(), zagreb, Instant.parse("2026-12-09T23:30:00Z"), Instant.parse("2026-12-10T02:00:00Z"), 5).single().approximate)
    }

    @Test fun packStates() {
        val meta = SchedulePackMeta("1", "HR", null, LocalDate.of(2026, 12, 1), LocalDate.of(2026, 12, 31), "Europe/Zagreb")
        assertEquals(ScheduleState.OK, ScheduleBoard.state(meta, LocalDate.of(2027, 1, 1)))
        assertEquals(ScheduleState.EXPIRED, ScheduleBoard.state(meta, LocalDate.of(2027, 1, 2)))
        assertEquals(ScheduleState.NEEDS_UPDATE, ScheduleBoard.state(meta.copy(timeZone = null), LocalDate.of(2026, 12, 9)))
        assertEquals(ScheduleState.UNREADABLE, ScheduleBoard.state(meta.copy(schemaVersion = "2"), LocalDate.of(2026, 12, 9)))
        assertEquals(ScheduleState.UNREADABLE, ScheduleBoard.state(null, null))
    }

    @Test fun offlineStyleKeepsTheLookOnThePack() {
        val online = """{"version":8,"glyphs":"https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf",
          "sources":{"openmaptiles":{"type":"vector","url":"https://tiles.openfreemap.org/planet"},
                     "ne2_shaded":{"type":"raster","tiles":["https://tiles.openfreemap.org/natural_earth/{z}/{x}/{y}.png"]}},
          "layers":[{"id":"bg","type":"background"},{"id":"relief","type":"raster","source":"ne2_shaded"},
                    {"id":"water","type":"fill","source":"openmaptiles","source-layer":"water"}]}"""
        val out = Json.parseToJsonElement(OfflineMapStyle.offline(online, "pmtiles://file:///data/hr/hr.pmtiles")!!).jsonObject
        val sources = out["sources"]!!.jsonObject
        assertEquals(setOf("openmaptiles"), sources.keys)
        assertEquals("pmtiles://file:///data/hr/hr.pmtiles", sources["openmaptiles"]!!.jsonObject["url"]!!.jsonPrimitive.content)
        assertEquals(listOf("bg", "water"), out["layers"]!!.jsonArray.map { it.jsonObject["id"]!!.jsonPrimitive.content })
        assertNull(OfflineMapStyle.offline("""{"sources":{"other":{}}}""", "pmtiles://file:///x"))
        val plain = Json.parseToJsonElement(OfflineMapStyle.plain("pmtiles://file:///x", dark = false)).jsonObject
        assertEquals(setOf("openmaptiles"), plain["sources"]!!.jsonObject.keys)
    }
}
