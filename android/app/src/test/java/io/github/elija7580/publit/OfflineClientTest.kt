// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.offline.OfflineArea
import io.github.elija7580.publit.offline.OfflineLibrary
import io.github.elija7580.publit.offline.OfflinePack
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.nio.ByteBuffer
import java.nio.file.Files
import java.time.Instant
import kotlin.concurrent.thread

/** The client asks the downloaded timetable when the server cannot be reached (as `testClientPlansWithoutTheServer` on iOS). */
class OfflineClientTest {
    private val alm = LatLon(47.0001, 11.0001)
    private val berg = LatLon(47.2, 11.3)
    private val morning = Instant.parse("2027-03-22T06:55:00Z")

    private fun library(): OfflineLibrary {
        val bytes = javaClass.classLoader!!.getResourceAsStream("offline_mini.timetable")!!.readBytes()
        val folder = Files.createTempDirectory("offline").toFile()
        val area = OfflinePack(ByteBuffer.wrap(bytes)).info.run {
            OfflineArea(id, country, name, timezone, firstDay, days, validUntil, built, stops, lines, trips, sources, partial, box, "xx.pot", 1, 1, bytes.size.toLong(), "")
        }
        return OfflineLibrary(File(folder, "timetables")).also { it.install(area, File(folder, "download").apply { writeBytes(bytes) }) }
    }

    @Test fun plansWithoutTheServer() = runBlocking {
        val client = TransitousClient(base = "http://127.0.0.1:9", offline = library())
        val res = client.plan(alm, berg, morning, arriveBy = false)
        assertEquals("1", res.itineraries.first().transitLegs.first().routeShortName)
        assertEquals("xx", client.offlineArea.value?.id)
        assertNull(client.offlineFrom.value)
        val again = client.refresh(res.itineraries.first().id)
        assertEquals(res.itineraries.first().routeKey, again.routeKey)
        val later = client.plan(alm, berg, morning, arriveBy = false, pageCursor = res.nextPageCursor)
        assertTrue(later.itineraries.first().startTime > res.itineraries.first().startTime)
        try {
            client.trip("offline:xx:20200101000000:1.1")
            fail("a vehicle of an older file is not known any more")
        } catch (e: ApiException) { }
    }

    @Test fun failsAsBeforeWhereNoTimetableKnowsTheWay() = runBlocking {
        val client = TransitousClient(base = "http://127.0.0.1:9", offline = library())
        try {
            client.plan(LatLon(52.5, 13.4), LatLon(52.6, 13.5), morning, arriveBy = false)
            fail("not in this timetable")
        } catch (e: IOException) { assertFalse(e is ApiException) }
        assertNull(client.offlineArea.value)
    }

    /** One bar in a valley: the server takes the request and says nothing. */
    @Test fun aSilentServerIsNotWaitedForForever() = runBlocking {
        ServerSocket(0, 50, InetAddress.getLoopbackAddress()).use { socket ->
            thread(isDaemon = true) { val open = ArrayList<java.net.Socket>(); while (true) open += runCatching { socket.accept() }.getOrNull() ?: break }
            val client = TransitousClient(base = "http://127.0.0.1:${socket.localPort}", offline = library())
            val started = System.nanoTime()
            val res = client.plan(alm, berg, morning, arriveBy = false)
            val seconds = (System.nanoTime() - started) / 1e9
            assertEquals("1", res.itineraries.first().transitLegs.first().routeShortName)
            assertTrue("$seconds s", seconds in 9.0..15.0)
        }
    }
}
