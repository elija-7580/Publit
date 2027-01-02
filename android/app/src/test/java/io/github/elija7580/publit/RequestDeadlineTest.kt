// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.TransitousClient.NearbyQuery
import io.github.elija7580.publit.data.DeadlineExceededException
import io.github.elija7580.publit.data.HttpDeadline
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.live.LiveHTTP
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.nio.file.Files
import kotlin.concurrent.thread

/** Overall limit for whole requests (Publit#218): an answer that trickles in byte by byte still ends. */
class RequestDeadlineTest {
    /**
     * A local HTTP server. Each connection gets [status] and [body]; with [trickle] the body is sent one byte
     * every [byteDelayMs] ms, so the read timeout (silence) never fires.
     */
    private class LocalServer(@Volatile var body: String, var trickle: Boolean, private val byteDelayMs: Long = 50) {
        @Volatile var status = "200 OK"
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
                out.write("HTTP/1.1 $status\r\nContent-Type: application/json\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n".toByteArray())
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

    @Test fun failedLiveRefreshDoesNotReplayAnUnmarkedBoard() = runBlocking {
        val s = server(board, trickle = false)
        val client = TransitousClient(base = s.base)
        suspend fun refresh() = client.departures("station", count = 10, maxAge = 0, overlay = false)
        assertEquals("Test", refresh().place?.name)
        s.status = "500 Internal Server Error"
        val failure = runCatching { refresh() }.exceptionOrNull()
        assertTrue("A failed live refresh must not silently return the previous answer", failure is ApiException)
    }

    @Test fun unreadableBoardDoesNotReplaceTheLastGoodOfflineCopy() = runBlocking {
        val s = server(board, trickle = false)
        val cache = Files.createTempDirectory("boards").toFile()
        try {
            // Separate clients, as after a restart, so neither the memory hit nor the write throttle can mask the error.
            suspend fun load() = TransitousClient(base = s.base, cacheDir = cache)
                .departures("station", count = 10, overlay = false)
            assertEquals("Test", load().place?.name)
            s.body = """{"stopTimes":"invalid"}"""
            assertTrue(runCatching { load() }.isFailure)
            s.status = "500 Internal Server Error"
            assertEquals("Test", load().place?.name)
        } finally {
            cache.deleteRecursively()
        }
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

    @Test fun liveSourceEndsAtItsLimit() = runBlocking {
        val s = server("y".repeat(2_000), trickle = true)
        val started = System.nanoTime()
        try {
            LiveHTTP.text(s.base, limitMs = 1_000)
            fail("the trickling answer should not complete")
        } catch (e: IOException) {
            assertTrue(e is DeadlineExceededException)
        }
        assertTrue((System.nanoTime() - started) / 1_000_000 < 4_000)
    }

    @Test fun routerWithoutCopyFailsLikeAnyLostConnection() = runBlocking {
        val s = server(board, trickle = true)
        val client = TransitousClient(base = s.base, cacheDir = Files.createTempDirectory("deadline").toFile(), deadlineMs = 1_000)
        val started = System.nanoTime()
        try {
            client.departures(near, radius = 300, count = 10)
            fail("the trickling answer should not complete")
        } catch (e: IOException) {
            assertTrue(e is DeadlineExceededException)
        }
        assertTrue((System.nanoTime() - started) / 1_000_000 < 4_000)
    }

    @Test fun routerFallsBackToTheOfflineCopy() = runBlocking {
        val s = server(board, trickle = false)
        val cache = Files.createTempDirectory("deadline").toFile()
        // A first, quick answer leaves the offline copy on disk.
        TransitousClient(base = s.base, cacheDir = cache, deadlineMs = 1_000).departures(near, radius = 300, count = 10)
        s.trickle = true
        // A new client (empty memory, as after a restart) gets a trickling answer: the copy comes back, with its note.
        val client = TransitousClient(base = s.base, cacheDir = cache, deadlineMs = 1_000)
        val res = client.departures(near, radius = 300, count = 10)
        assertEquals("Test", res.place?.name)
        assertNotNull(client.offlineFrom.value)
    }

    /** OfflineLinksTests and StabilityRegressionTests use the same centers and filter changes. */
    @Test fun nearbyHasDifferentLimitsForFreshAndOfflineCopies() {
        val saved = NearbyQuery("48.137,11.575", 500, 40, "TRAM")
        assertTrue(saved.copy(center = "48.1371,11.5751").matches(saved, offline = false))
        assertFalse(saved.copy(center = "48.14,11.58").matches(saved, offline = false))
        assertFalse(saved.copy(modes = "BUS").matches(saved, offline = false))
        assertFalse(saved.copy(radius = 1500).matches(saved, offline = false))
        assertFalse(saved.copy(count = 80).matches(saved, offline = false))
        val next = saved.copy(center = "48.138,11.575")
        assertTrue(next.matches(saved, offline = true))
        assertFalse(saved.copy(center = "41.1,16.9").matches(saved, offline = true))
        assertFalse(next.matches(null, offline = true))
        assertFalse(next.copy(modes = "BUS").matches(saved, offline = true))
    }

    @Test fun noOfflineDataForCancellationTlsOrExpiredCopies() {
        assertTrue(TransitousClient.isOffline(java.net.ConnectException()))
        assertFalse(TransitousClient.isOffline(kotlinx.coroutines.CancellationException("cancelled")))
        assertFalse(TransitousClient.isOffline(javax.net.ssl.SSLHandshakeException("failed")))
        val day = 86_400_000L
        assertTrue(TransitousClient.canServeOffline(20, day))
        assertFalse(TransitousClient.canServeOffline(20, day + 1))
        assertTrue(TransitousClient.canServeOffline(3600, day * 7))
        assertFalse(TransitousClient.canServeOffline(3600, day * 7 + 1))
        assertFalse(TransitousClient.canServeOffline(0, 0))
    }

    @Test fun aServerFailureMarksTheOriginalButRateLimitingDoesNotServeIt() = runBlocking {
        // An empty board is never shown as the last one, so this one has a departure.
        val row = """{"mode":"BUS","tripId":"T","place":{"name":"Test","lat":48.2,"lon":16.37,"departure":"2027-01-03T08:30:00Z"}}"""
        val s = server(board.replace("[]", "[$row]"), trickle = false)
        val cache = Files.createTempDirectory("nearby").toFile()
        try {
            val client = TransitousClient(base = s.base, cacheDir = cache)
            client.departures(near, 500, 40, overlay = false)
            val moved = LatLon(48.202, 16.37)
            s.status = "500 Internal Server Error"
            assertEquals("Test", client.departures(moved, 500, 40, overlay = false).place?.name)
            val original = client.offlineFrom.value
            assertNotNull(original)
            assertEquals(near, client.lastNearby(1800, modes = null)?.second)
            val restarted = TransitousClient(base = s.base, cacheDir = cache)
            s.status = "429 Too Many Requests"
            try {
                restarted.departures(near, 500, 40, overlay = false)
                fail("HTTP 429 must not reuse a departure board")
            } catch (e: ApiException) {
                assertEquals(L10n.t("Transitous is busy right now. Try again in a moment."), e.message)
            }
            assertNull(restarted.offlineFrom.value)
            s.status = "500 Internal Server Error"
            assertEquals("Test", restarted.departures(moved, 500, 40, overlay = false).place?.name)
            assertEquals(original, restarted.offlineFrom.value)
        } finally { cache.deleteRecursively() }
    }
}
