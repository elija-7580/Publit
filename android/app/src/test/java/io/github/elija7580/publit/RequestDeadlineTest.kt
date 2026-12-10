// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.DeadlineExceededException
import io.github.elija7580.publit.data.HttpDeadline
import io.github.elija7580.publit.data.ApiAnswer
import io.github.elija7580.publit.data.GraphTransport
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.OfflineBoards
import io.github.elija7580.publit.data.OfflinePackSource
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.StopTimesResponse
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.nio.file.Files
import java.time.Instant
import kotlin.concurrent.thread

/** Overall limit for whole requests (Publit#218): an answer that trickles in byte by byte still ends. */
class RequestDeadlineTest {
    /**
     * A local HTTP server. Each connection gets a 200 answer with [body]; with [trickle] the body is sent one byte
     * every [byteDelayMs] ms, so the read timeout (silence) never fires.
     */
    private class LocalServer(private val body: String, var trickle: Boolean, private val byteDelayMs: Long = 50) {
        val socket = ServerSocket(0, 50, InetAddress.getLoopbackAddress())
        val base get() = "http://127.0.0.1:${socket.localPort}"

        init {
            thread(isDaemon = true) {
                while (!socket.isClosed) {
                    val client = runCatching { socket.accept() }.getOrNull() ?: break
                    val slow = trickle
                    thread(isDaemon = true) { serve(client, slow) }
                }
            }
        }

        private fun serve(client: java.net.Socket, slow: Boolean) = runCatching {
            client.use { c ->
                val input = c.getInputStream().bufferedReader()
                while (input.readLine()?.isNotEmpty() == true) Unit
                val bytes = body.toByteArray()
                val out = c.getOutputStream()
                out.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n".toByteArray())
                out.flush()
                if (!slow) { out.write(bytes); out.flush(); return@use }
                for (b in bytes) { out.write(b.toInt()); out.flush(); Thread.sleep(byteDelayMs) }
            }
        }

        fun close() = socket.close()
    }

    private val servers = mutableListOf<LocalServer>()
    private fun server(body: String, trickle: Boolean) = LocalServer(body, trickle).also { servers += it }

    @After fun tearDown() = servers.forEach { it.close() }

    private val board = """{"stopTimes":[],"place":{"name":"Test","lat":48.2,"lon":16.37},"previousPageCursor":"","nextPageCursor":""}"""
    private val near = LatLon(48.2, 16.37)

    /** The map's answers for the nearby board: one station and its departures. Fails as a lost connection when [failing]. */
    private class FakeTransport(var failing: Boolean = false) : GraphTransport {
        override suspend fun get(path: String, query: List<Pair<String, String>>): ApiAnswer {
            if (failing) throw IOException("connection lost")
            return when (path) {
                "stations" -> ApiAnswer(stationList.toByteArray(), emptyMap())
                "stations/7/departures" -> ApiAnswer(board.toByteArray(), mapOf("x-board-timezone" to "Europe/Zagreb"))
                else -> throw IOException("unexpected $path")
            }
        }
        override suspend fun post(path: String, json: String): ApiAnswer = throw IOException("not used here")

        private val stationList = """{"data":[{"id":7,"globalId":"gt-st-test","name":"Test","latitude":48.2,"longitude":16.37}]}"""
        private val board = """[{"tripId":"t1","routeName":"5","direction":"Centar","scheduledDepartureUtc":"2026-12-07T10:00:00Z","routeType":"Bus","isCancelled":false}]"""
    }

    @Test fun limitsMatchIos() {
        assertEquals(90_000L, HttpDeadline.ROUTER_MS)
        assertEquals(20_000L, HttpDeadline.LIVE_MS)
    }

    @Test fun answerInTimeIsUnchanged() {
        val s = server(board, trickle = false)
        val c = URL(s.base).openConnection() as HttpURLConnection
        val text = HttpDeadline.within(c, 2_000) { c.inputStream.bufferedReader().use { it.readText() } }
        assertEquals(board, text)
    }

    @Test fun tricklingAnswerEndsAtTheLimit() {
        // 2 KB at one byte per 50 ms would take 100 s; every byte comes well inside the 5 s read timeout.
        val s = server("x".repeat(2_000), trickle = true)
        val c = (URL(s.base).openConnection() as HttpURLConnection).apply { readTimeout = 5_000; connectTimeout = 5_000 }
        val started = System.nanoTime()
        try {
            HttpDeadline.within(c, 1_000) { c.inputStream.bufferedReader().use { it.readText() } }
            fail("the trickling answer should not complete")
        } catch (e: DeadlineExceededException) {
            assertTrue(e is IOException)
        }
        val tookMs = (System.nanoTime() - started) / 1_000_000
        assertTrue("ended after $tookMs ms", tookMs in 900..4_000)
    }

    @Test fun routerWithoutCopyFailsLikeAnyLostConnection() = runBlocking {
        val client = TransitousClient(cacheDir = Files.createTempDirectory("deadline").toFile(), transport = FakeTransport(failing = true))
        val started = System.nanoTime()
        try {
            client.departures(near, radius = 300, count = 10)
            fail("a lost connection with no copy should not answer")
        } catch (e: IOException) {
            assertTrue(e !is DeadlineExceededException)
        }
        assertTrue((System.nanoTime() - started) / 1_000_000 < 4_000)
    }

    /** The downloaded timetables, as a test sets them: whether the phone is offline and what the pack holds. */
    private class FakeOffline(val offline: Boolean, val holds: Boolean) : OfflineBoards {
        var asked = 0
        override fun deviceOffline() = offline
        private fun answer(): StopTimesResponse? {
            asked++
            if (!holds) return null
            val place = Place(name = "Test", stopId = "7", lat = 48.2, lon = 16.37, tz = "Europe/Zagreb")
            val at = Instant.parse("2026-12-07T10:00:00Z")
            return StopTimesResponse(
                stopTimes = listOf(StopTime(place = place.copy(departure = at, scheduledDeparture = at), mode = "BUS", tripId = "offline:1")),
                offlinePack = OfflinePackSource("Croatia", Instant.parse("2026-12-01T00:00:00Z")),
            )
        }
        override suspend fun board(stopId: String, from: Instant, count: Int, windowSeconds: Int?) = answer()
        override suspend fun nearby(near: LatLon, radius: Int, count: Int) = answer()
    }

    @Test fun boardsKeepNoCopyOnDisk() = runBlocking {
        val cache = Files.createTempDirectory("deadline").toFile()
        // A first, good answer used to leave an offline copy of the board on disk (until 10.12.2026).
        TransitousClient(cacheDir = cache, transport = FakeTransport()).departures(near, radius = 300, count = 10)
        // A new client (empty memory, as after a restart) finds the connection lost: no old board comes back.
        val client = TransitousClient(cacheDir = cache, transport = FakeTransport(failing = true))
        try {
            client.departures(near, radius = 300, count = 10)
            fail("an old board must not come back as the answer")
        } catch (e: IOException) {
            assertNull(client.offlineFrom.value)
        }
    }

    @Test fun offlinePhoneReadsTheDownloadedTimetable() = runBlocking {
        val client = TransitousClient(transport = FakeTransport(failing = true), offline = FakeOffline(offline = true, holds = true))
        val res = client.departures("7", count = 10)
        assertEquals(1, res.stopTimes.size)
        assertFalse(res.stopTimes.single().realTime)
        assertNotNull(res.offlinePack)
    }

    @Test fun onlinePhoneShowsTheFailureNotThePack() = runBlocking {
        val packs = FakeOffline(offline = false, holds = true)
        val client = TransitousClient(transport = FakeTransport(failing = true), offline = packs)
        try {
            client.departures(near, radius = 300, count = 10)
            fail("a failed request with the phone online is not proof of being offline")
        } catch (e: IOException) {
            assertTrue(e !is ApiException)
            assertEquals(0, packs.asked)
        }
    }

    @Test fun offlineWithoutPackSaysSo() = runBlocking {
        val client = TransitousClient(transport = FakeTransport(failing = true), offline = FakeOffline(offline = true, holds = false))
        try {
            client.departures("7", count = 10)
            fail("no pack must not be an empty board")
        } catch (e: ApiException) {
            assertEquals(L10n.t("No offline map for this area. Download one in Settings → Data → Offline maps."), e.message)
        }
    }

    @Test fun refusedAnswerIsNeverReplacedByThePack() = runBlocking {
        val packs = FakeOffline(offline = true, holds = true)
        val refusing = object : GraphTransport {
            override suspend fun get(path: String, query: List<Pair<String, String>>): ApiAnswer = throw ApiProblem(404, "NOT_FOUND", "Not found")
            override suspend fun post(path: String, json: String): ApiAnswer = throw IOException("not used")
        }
        try {
            TransitousClient(transport = refusing, offline = packs).departures("7", count = 10)
            fail("the server answered: its answer stands")
        } catch (e: ApiException) {
            assertEquals(0, packs.asked)
        }
    }
}
