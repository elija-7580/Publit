// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.GeocodeMatch
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.MapStop
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.StopTimesResponse
import io.github.elija7580.publit.offline.OfflineAnswers
import io.github.elija7580.publit.offline.OfflineArea
import io.github.elija7580.publit.offline.OfflineDownload
import io.github.elija7580.publit.offline.OfflineLibrary
import io.github.elija7580.publit.offline.OfflinePack
import io.github.elija7580.publit.offline.OfflineRouter
import io.github.elija7580.publit.offline.OfflinePatience
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.net.URLEncoder
import java.nio.ByteBuffer
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Planning without a network, the same cases as `OfflineTimetableTests` on iOS, on the same made-up valley
 * (tools/offline/tests/make_fixture.py): bus 1 Almdorf → Talstadt hourly, train R 5 on to Bergstadt ten minutes later,
 * bus 9 all the way but slower, a night bus at 24:30.
 */
class OfflineTimetableTest {
    private val bytes = OfflineTimetableTest::class.java.classLoader!!.getResourceAsStream("offline_mini.timetable")!!.readBytes()
    private val pack = OfflinePack(ByteBuffer.wrap(bytes))
    private val answers = OfflineAnswers(pack)
    private val alm = LatLon(47.0001, 11.0001)
    private val berg = LatLon(47.2, 11.3)

    private fun url(path: String, values: Map<String, String>) = "https://api.transitous.org/api/v6/$path?" +
        values.entries.joinToString("&") { it.key + "=" + URLEncoder.encode(it.value, "UTF-8") }

    private fun request(path: String, vararg values: Pair<String, String>) = OfflineAnswers.Request.of(url(path, values.toMap()))!!

    private fun plan(vararg values: Pair<String, String>, from: String = alm.apiValue, to: String = berg.apiValue): PlanResponse {
        val base = mapOf("fromPlace" to from, "toPlace" to to, "arriveBy" to "false", "maxPreTransitTime" to "900",
            "maxPostTransitTime" to "900", "minTransferTime" to "2", "numItineraries" to "3")
        return answers.answer(OfflineAnswers.Request.of(url("plan", base + values))!!) as PlanResponse
    }

    private fun time(s: String) = Instant.parse(s)
    private val format = DateTimeFormatter.ofPattern("E HH:mm", Locale.ENGLISH).withZone(ZoneId.of("Europe/Vienna"))
    private fun clock(t: Instant?) = t?.let(format::format) ?: "-"
    private val morning = "time" to "2027-03-22T06:55:00Z"

    // Reading

    @Test fun readsTheFile() {
        assertEquals(5, pack.stopCount)
        assertTrue(pack.info.partial)
        assertEquals(listOf("Talbus, CC BY 4.0"), pack.info.sources)
        assertEquals("a station stands for its platforms", listOf("2"), pack.stops("at-valley_S").map { pack.string(pack.stopPlatform[it]) })
        assertEquals(0, pack.day(time("2027-03-22T00:30:00Z").epochSecond))
        assertEquals(-1, pack.day(time("2027-03-21T22:30:00Z").epochSecond))
        // Service days count from noon minus twelve hours: on the day the clocks go forward that is 23:00 the evening before.
        assertEquals(time("2027-03-27T22:00:00Z").epochSecond, pack.startOfDay(6))
        assertEquals(time("2027-03-21T23:00:00Z").epochSecond, pack.startOfDay(0))
    }

    @Test fun refusesDamagedAndNewerFiles() {
        assertThrows(OfflinePack.Damaged::class.java) { OfflinePack(ByteBuffer.wrap(bytes.copyOf(bytes.size - 200))) }
        assertThrows(OfflinePack.Damaged::class.java) { OfflinePack(ByteBuffer.wrap("no timetable at all".toByteArray())) }
        assertThrows(OfflinePack.NewerFormat::class.java) { OfflinePack(ByteBuffer.wrap(bytes.copyOf().also { it[8] = 2 })) }
    }

    /** Whole by its lengths, but with a number that points nowhere: found before it is installed. */
    @Test fun refusesReferencesToNowhere() {
        pack.check()
        val good = ByteBuffer.wrap(bytes).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        // Text, patterns' calls and trips, stops of calls, profiles, services, calls at stops, changes, search results.
        for (section in listOf(3, 30, 32, 33, 34, 41, 42, 60, 61, 70, 71, 81)) {
            val entry = (0 until good.getInt(12)).map { 16 + 12 * it }.first { good.getInt(it) == section }
            if (good.getInt(entry + 8) == 0) continue
            val bad = ByteBuffer.wrap(bytes.copyOf()).order(java.nio.ByteOrder.LITTLE_ENDIAN)
            bad.putInt(good.getInt(entry + 4), Int.MAX_VALUE)
            assertThrows("section $section", OfflinePack.Damaged::class.java) { OfflinePack(bad).check() }
        }
    }

    // Routes

    /** Modify 32-bit words in a private copy. Sections 40 / 41 are starts / profile offsets, 50 holds the two
     * 14-day calendars (weekday first). The fixture itself stays identical for both apps. */
    private fun variant(vararg changes: Triple<Int, Int, Int>): OfflinePack {
        val data = ByteBuffer.wrap(bytes.copyOf()).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        for ((section, index, value) in changes) {
            val entry = (0 until data.getInt(12)).map { 16 + 12 * it }.first { data.getInt(it) == section }
            data.putInt(data.getInt(entry + 4) + index * 4, value)
        }
        return OfflinePack(data).also { it.check() }
    }

    private fun atStop(stop: Int) = listOf(OfflineRouter.Access(stop, 0, 0.0))

    @Test fun overtakingBetweenServiceDays() {
        // Bus 9: Monday's last bus leaves at 30:00, duration 90 min. Tuesday's first at 06:05 takes only 25.
        val p = variant(Triple(40, 41, 30 * 3600), Triple(41, 28, 6))
        val router = OfflineRouter(p)
        val six = p.startOfDay(1) + 6 * 3600
        val q = OfflineRouter.Query(atStop(0), atStop(4), six, maxTransfers = 0)
        assertEquals(six + 30 * 60, router.search(q).first().arrival)
        assertEquals(six + 5 * 60, router.search(q.copy(arriveBy = true, time = six + 90 * 60)).first().departure)
    }

    @Test fun serviceDayOverlapsAndCalendarGap() {
        val late = variant(Triple(40, 42, 48 * 3600 + 1800))
        val q = OfflineRouter.Query(atStop(0), atStop(2), late.startOfDay(2), maxTransfers = 0)
        assertEquals(0, OfflineRouter(late).search(q).first().rides.first().day)
        // Sunday 00:10 by GTFS is still Saturday in Vienna on the spring transition.
        val early = variant(Triple(40, 42, 600))
        val back = q.copy(time = early.startOfDay(6) + 1800, arriveBy = true)
        assertEquals(6, OfflineRouter(early).search(back).first().rides.first().day)
        // Only Monday buses and Wednesday trains. Advancing the search to Wednesday loses the first leg.
        val gap = variant(Triple(50, 0, 1 or (4 shl 16)))
        val transfer = OfflineRouter.Query(atStop(1), atStop(4), gap.startOfDay(0) + 7 * 3600)
        assertEquals(listOf(0, 2), OfflineRouter(gap).list(transfer, count = 1).journeys.first().rides.map { it.day })
    }

    @Test fun lastNightBusThenExpiry() {
        val places = arrayOf("fromPlace" to "at-valley_alm", "toPlace" to "at-valley_tb")
        val result = answers.answer(request("plan", *places, "time" to "2027-04-04T22:29:00Z")) as PlanResponse
        assertEquals(time("2027-04-04T22:30:00Z"), result.itineraries.first().firstDeparture)
        assertNull(answers.answer(request("plan", *places, "time" to "2027-04-04T22:51:00Z", "arriveBy" to "true")))
    }

    @Test fun walkCannotOverlapTheNextRide() {
        // The first train leaves just 30 seconds after the bus. A walking leg lasts at least a minute.
        val p = variant(Triple(40, 14, 6 * 3600 + 20 * 60 + 30))
        val six = p.startOfDay(0) + 6 * 3600
        val q = OfflineRouter.Query(atStop(0), atStop(4), six, minTransfer = 0, pace = 0.1)
        assertEquals(six + 95 * 60, OfflineRouter(p).search(q).last().arrival)
    }

    @Test fun refreshRejectsBrokenChainsAndTripsOnDaysOff() {
        val route = plan(morning, from = "at-valley_alm", to = "at-valley_bh").itineraries.first { it.transfers == 1 }
        val trip = route.transitLegs.first().tripId!!
        assertNull("Saturday has no bus", answers.answer(request("trip", "tripId" to trip.dropLast(1) + "5")))
        val parts = route.id.split(';').toMutableList()
        val rides = parts[1].split('_')
        for (chain in listOf(rides[0] + "_broken_" + rides[1], rides[0].replace(".0.0.2", ".5.0.2") + "_" + rides[1],
            rides[0].replace(".0.0.2", ".1.0.2") + "_" + rides[1])) {
            parts[1] = chain
            assertNull(answers.answer(request("refresh-itinerary", "itineraryId" to parts.joinToString(";"))))
        }
    }

    @Test fun plansWithAChange() {
        val res = plan(morning)
        val first = res.itineraries.first()
        assertEquals(listOf("WALK", "BUS", "WALK", "REGIONAL_RAIL", "WALK"), first.legs.map { it.mode })
        assertEquals(listOf("Mon 08:00", "Mon 08:30"), first.transitLegs.map { clock(it.startTime) })
        assertEquals("Mon 08:55", clock(first.transitLegs[1].endTime))
        assertEquals(1, first.transfers)
        val train = first.transitLegs[1]
        assertEquals("R 5", train.routeShortName)
        assertEquals("R 108", train.tripShortName)
        assertEquals("E2002A", train.routeColor)
        assertEquals("2", train.from.track)
        assertEquals("Talbus", train.agencyName)
        assertFalse(train.realTime)
        assertEquals("without a headsign the last stop says where it goes", "Talstadt Bahnhof", first.transitLegs[0].headsign)
        assertEquals(listOf("Mühle"), first.transitLegs[0].intermediateStops?.map { it.name })
        assertEquals("the line runs through its stops", 3, first.transitLegs[0].legGeometry?.length)
        // Bus 9 needs 90 minutes, but no change: both belong in the list.
        assertTrue(res.itineraries.any { it.transitLegs.map { l -> l.routeShortName } == listOf("9") })
        assertEquals(res.itineraries.map { it.startTime }.sorted(), res.itineraries.map { it.startTime })
    }

    @Test fun arriveBy() {
        val res = plan("time" to "2027-03-22T10:00:00Z", "arriveBy" to "true")
        assertEquals(listOf("Mon 10:00", "Mon 10:30"), res.itineraries.last().transitLegs.map { clock(it.startTime) })
        assertTrue(res.itineraries.all { it.endTime <= time("2027-03-22T10:00:00Z") })
    }

    @Test fun pagesFollowOnWithoutGapsOrRepeats() {
        val first = plan(morning)
        val later = plan(morning, "pageCursor" to first.nextPageCursor!!)
        val earlier = plan(morning, "pageCursor" to first.previousPageCursor!!)
        fun rides(r: PlanResponse) = r.itineraries.filter { it.transfers == 1 }.map { clock(it.firstDeparture) }
        val all = rides(earlier) + rides(first) + rides(later)
        assertEquals(all.distinct(), all)
        assertEquals("Mon 07:00", rides(earlier).last())
        val hours = (rides(first) + rides(later)).map { it.substring(4, 6).toInt() }
        assertEquals((8 until 8 + hours.size).toList(), hours)
        assertTrue(later.direct.isEmpty())
    }

    /** Across a large country a page ends early rather than keep somebody waiting; the next one goes on from there. */
    @Test fun shortPagesAddUpToTheLongOne() {
        val router = OfflineRouter(pack)
        fun access(at: LatLon) = pack.stopsNear(at, 800.0).map { OfflineRouter.Access(it.stop, it.metres.toInt(), it.metres) }
        var q = OfflineRouter.Query(access(alm), access(berg), time("2027-03-22T06:55:00Z").epochSecond)
        val long = router.list(q, count = 4, patience = 60_000)
        assertTrue(long.journeys.size >= 4)
        val short = ArrayList<Long>()
        while (q.time < long.frontier) {
            val page = router.list(q, count = 4, patience = 0)
            assertTrue(page.journeys.size in 1..3)
            short += page.journeys.map { it.departure }
            assertTrue("the search moves on", page.frontier > q.time)
            q = q.copy(time = page.frontier)
        }
        assertEquals(long.journeys.map { it.departure }, short)
    }

    @Test fun modesChangesAndDirectWalk() {
        val bus = plan(morning, "transitModes" to "BUS,COACH")
        assertTrue(bus.itineraries.isNotEmpty() && bus.itineraries.all { it.transitLegs.map { l -> l.routeShortName } == listOf("9") })
        assertTrue(plan(morning, "maxTransfers" to "0").itineraries.all { it.transfers == 0 })
        // Eleven minutes for the change instead of two: the train ten minutes later is out of reach.
        assertFalse(plan(morning, "additionalTransferTime" to "9").itineraries.any {
            it.transitLegs.size == 2 && it.transitLegs[1].startTime.epochSecond - it.transitLegs[0].endTime.epochSecond < 660
        })
        val near = plan(morning, "maxDirectTime" to "3600", to = "47.02,11.03")
        assertEquals(listOf("WALK"), near.direct.first().legs.map { it.mode })
        assertEquals("END", near.direct.first().legs.first().to.name)
    }

    @Test fun weekendHolidayAndClockChange() {
        // Saturday to Easter Monday no bus to the valley but the night bus: the next is on Tuesday.
        assertEquals("Tue 06:00", clock(plan("time" to "2027-03-27T08:00:00Z", "transitModes" to "BUS", to = "47.02,11.03").itineraries.first().firstDeparture))
        // The night bus of Saturday leaves at 24:30, before the clocks go forward.
        assertEquals(time("2027-03-27T23:30:00Z"), plan("time" to "2027-03-27T20:00:00Z", to = "47.04,11.06").itineraries.first().firstDeparture)
        assertNull("after the last packed day the file knows nothing",
            answers.answer(request("plan", "fromPlace" to alm.apiValue, "toPlace" to berg.apiValue, "time" to "2027-06-01T08:00:00Z")))
    }

    @Test fun routeFromAStopHasNoWalkAndComesBackByItsId() {
        val route = plan(morning, from = "at-valley_alm", to = "at-valley_bh").itineraries.first { it.transfers == 1 }
        assertEquals(listOf("BUS", "WALK", "REGIONAL_RAIL"), route.legs.map { it.mode })
        val again = answers.answer(request("refresh-itinerary", "itineraryId" to route.id)) as Itinerary
        assertEquals(route.routeKey, again.routeKey)
        assertEquals(route.id, again.id)
        assertNull("from an older file", answers.answer(request("refresh-itinerary", "itineraryId" to "offline:xx:20200101000000:1;2;3;4")))
        val stamp = route.id.substringBeforeLast(':') + ":"
        for (broken in listOf("", ";;;", "1;2;3;4", "47.0,11.0,99999,0;0.0.0.0.1;47.0,11.0,0,0;1000", "47.0,11.0,0,0;0.0.0.5.9;47.0,11.0,0,0;1000")) {
            assertNull(broken, answers.answer(request("refresh-itinerary", "itineraryId" to stamp + broken)))
        }
        val trip = answers.answer(request("trip", "tripId" to route.transitLegs[0].tripId!!)) as Itinerary
        assertEquals(listOf("Almdorf Straßenweg", "Mühle", "Talstadt Bahnhof"), trip.legs[0].allStops.map { it.name })
    }

    @Test fun doesNotAnswerWhatATimetableCannotKnow() {
        val places = arrayOf("fromPlace" to alm.apiValue, "toPlace" to berg.apiValue)
        for (extra in listOf("pedestrianProfile" to "WHEELCHAIR", "requireBikeTransport" to "true", "via" to "x", "preTransitModes" to "CAR",
            "transitModes" to "", "pageCursor" to "LATER|1")) assertFalse("$extra", request("plan", *places, extra).isAnswerable)
        assertTrue(request("plan", *places).isAnswerable)
        assertFalse(request("geocode", "text" to "Berg", "type" to "ADDRESS").isAnswerable)
        assertFalse(request("trip", "tripId" to "20270322_08:00_at-valley_b8").isAnswerable)
        assertNull(OfflineAnswers.Request.of("https://api.transitous.org/api/v1/rentals?min=1,1"))
    }

    // Boards and stops

    @Test fun departures() {
        val res = answers.answer(request("stoptimes", "stopId" to "at-valley_alm", "n" to "3", "time" to "2027-03-22T07:01:00Z")) as StopTimesResponse
        assertEquals(listOf("Mon 08:05", "Mon 09:00", "Mon 09:05"), res.stopTimes.map { clock(it.place.departure) })
        assertEquals(listOf("9", "1", "9"), res.stopTimes.map { it.routeShortName })
        assertEquals("Talstadt Bahnhof", res.stopTimes[1].tripTo?.name)
        assertTrue(res.isFromOfflineTimetable)
        val trains = answers.answer(request("stoptimes", "center" to "47.0405,11.0605", "radius" to "300", "n" to "2",
            "time" to "2027-03-27T07:00:00Z", "mode" to "REGIONAL_RAIL")) as StopTimesResponse
        assertEquals("once each, though two feeds carry the train", listOf("Sat 08:30", "Sat 09:30"), trains.stopTimes.map { clock(it.place.departure) })
        val day = answers.answer(request("stoptimes", "stopId" to "at-valley_tz", "n" to "1", "window" to "86400", "time" to "2027-03-22T00:00:00Z")) as StopTimesResponse
        assertEquals(14, day.stopTimes.size)
    }

    @Test fun stopSearch() {
        fun names(text: String) = (answers.answer(request("geocode", "text" to text)) as List<*>).map { (it as GeocodeMatch).name }
        assertEquals(listOf("Mühle"), names("muhle"))
        assertEquals(listOf("Almdorf Straßenweg"), names("almdorf strassenw"))
        assertEquals(listOf("Bergstadt Hbf"), names("Hbf Berg"))
        assertEquals(setOf("Talstadt", "Talstadt Bahnhof"), names("tal").toSet())
        assertEquals("words are searched from their start", emptyList<String>(), names("stadt"))
        val match = (answers.answer(request("geocode", "text" to "Talstadt")) as List<*>).first() as GeocodeMatch
        assertEquals("the station, not one of its platforms", "at-valley_S", match.id)
        assertEquals("strassgang lodz ottakringer str", OfflinePack.fold("Straßgang Łódź, Ottakringer Straße"))
        val map = answers.answer(request("map/stops", "min" to "47.03,11.05", "max" to "47.05,11.07", "zoom" to "15")) as List<*>
        assertEquals(setOf("Talstadt", "Talstadt Bahnhof"), map.map { (it as MapStop).name }.toSet())
    }

    // On the phone

    private val area = pack.info.run {
        OfflineArea(id, country, name, timezone, firstDay, days, validUntil, built, stops, lines, trips, sources, partial, box, "xx.pot", 1, 1, bytes.size.toLong(), "")
    }

    private fun library(): OfflineLibrary {
        val folder = Files.createTempDirectory("offline").toFile().also { it.deleteOnExit() }
        val copy = File(folder, "download").also { it.writeBytes(bytes) }
        return OfflineLibrary(File(folder, "timetables")).also { it.install(area, copy) }
    }

    @Test fun libraryInstallsAnswersAndRemoves() {
        val library = library()
        assertEquals(listOf("xx"), library.installed.map { it.id })
        assertEquals("still there after a restart", library.installed, OfflineLibrary(library.directory).installed)
        val url = url("plan", mapOf("fromPlace" to alm.apiValue, "toPlace" to berg.apiValue, morning))
        val request = library.request(url)!!
        val answer = library.answer(request)!!
        assertEquals("xx", answer.area.id)
        // As text and back: the client's callers read it like the server's answer.
        val read = Json { ignoreUnknownKeys = true }.decodeFromString(PlanResponse.serializer(), answer.body(request.kind))
        assertEquals(answer.value, read)
        assertTrue(read.itineraries.isNotEmpty())
        library.remove("xx")
        assertTrue(library.installed.isEmpty())
        assertNull(library.request(url))
    }

    @Test fun damagedDownloadKeepsTheOldTimetable() {
        val library = library()
        val bad = File(library.directory, "bad").also { it.writeText("nonsense, cut off") }
        assertThrows(OfflinePack.Damaged::class.java) { library.install(library.installed[0], bad) }
        assertEquals(1, library.installed.size)
        assertNotNull(library.answer(library.request(url("geocode", mapOf("text" to "muhle")))!!))
    }

    /** Deleted while its new edition was being unpacked: that one must not bring it back. */
    @Test fun cancelledDownloadIsNotInstalled() {
        val library = library()
        library.remove("xx")
        val copy = File(library.directory, "download").also { it.writeBytes(bytes) }
        assertThrows(java.util.concurrent.CancellationException::class.java) { library.install(area, copy) { false } }
        assertTrue(library.installed.isEmpty())
    }

    /** The download comes as raw DEFLATE and is checked while it is unpacked. */
    @Test fun unpacksAndChecksADownload() {
        val packed = java.io.ByteArrayOutputStream().also { out ->
            java.util.zip.DeflaterOutputStream(out, java.util.zip.Deflater(9, true)).use { it.write(bytes) }
        }.toByteArray()
        val sha = java.security.MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        val file = File.createTempFile("offline", null).also { it.deleteOnExit() }
        var received = 0L
        OfflineDownload.unpack(packed.inputStream(), file, bytes.size.toLong(), sha) { received = it }
        assertArrayEquals(bytes, file.readBytes())
        assertEquals(packed.size.toLong(), received)
        fun refused(data: ByteArray, size: Int = bytes.size, sum: String = sha) =
            assertThrows(OfflinePack.Damaged::class.java) { OfflineDownload.unpack(data.inputStream(), file, size.toLong(), sum) }
        refused(packed.copyOf(packed.size / 2))
        refused(packed, size = bytes.size - 1)
        refused(packed, sum = "00")
        refused("<html>not found</html>".toByteArray())
    }

    /** #487: country ids have two letters, and the file a download goes to must still be made, next to the others. */
    @Test fun downloadFileForATwoLetterCountry() {
        val dir = Files.createTempDirectory("offline-part").toFile().also { it.deleteOnExit() }
        val first = OfflineDownload.partFile(dir, "al")
        val second = OfflineDownload.partFile(dir, "al")
        assertEquals(dir, first.parentFile)
        assertEquals("part", first.extension)
        assertTrue(first.name.startsWith("al-"))
        assertNotEquals(first, second)
        first.delete(); second.delete()
    }

    @Test fun catalogueEntry() {
        val text = """{"id":"at","name":"Austria","country":"AT","timezone":"Europe/Vienna","firstDay":"2026-12-20","days":92,"validUntil":"2027-03-21","built":"2026-12-21T21:08:23Z","stops":5,"lines":4,"trips":3,"sources":["A"],"partial":false,"box":[46.5,9.4,50.2,16.9],"file":"at-20261221.pot","format":1,"bytes":10,"unpacked":20,"sha256":"ab"}"""
        val at = Json.decodeFromString(OfflineArea.serializer(), text)
        assertEquals("Österreich", at.title(Locale.GERMAN))
        assertTrue(at.info.covers(LatLon(48.2, 16.37)))
        assertFalse(at.info.covers(LatLon(52.5, 13.4)))
        assertFalse(at.hasExpired(time("2027-03-21T22:00:00Z")))
        assertTrue(at.hasExpired(time("2027-03-22T00:00:00Z")))
        // Names from the list become part of a path and an address.
        assertTrue(at.isUsable)
        for (other in listOf(at.copy(id = "../at"), at.copy(file = "https://example.org/at.pot"), at.copy(file = "../at.pot"), at.copy(format = 2))) {
            assertFalse("$other", other.isUsable)
        }
    }

    @Test fun patienceIsShortAfterASlowAnswer() {
        var now = 0L
        val patience = OfflinePatience { now }
        assertEquals(OfflinePatience.USUAL_MS, patience.currentMs)
        patience.ranOut()
        assertEquals(OfflinePatience.SHORT_MS, patience.currentMs)
        now = OfflinePatience.REMEMBERED_MS
        assertEquals(OfflinePatience.USUAL_MS, patience.currentMs)
        patience.ranOut(); patience.reached()
        assertEquals(OfflinePatience.USUAL_MS, patience.currentMs)
    }
}
