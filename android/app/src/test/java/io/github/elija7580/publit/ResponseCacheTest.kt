// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.ui.NearbyRefresh
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Deterministic replies, including two requests completing in reverse order. */
class ResponseCacheTest {
    private val cache = Files.createTempDirectory("boards").toFile()
    private val here = LatLon(48.2, 16.37)
    private fun board(id: String) = 200 to """{"stopTimes":[{"mode":"BUS","tripId":"$id",
        "place":{"name":"Stop","lat":48.2,"lon":16.37,"departure":"2027-01-03T08:30:00Z"}}]}"""
    private var answer = board("first")
    private fun client() = TransitousClient(cacheDir = cache, transport = { answer })
    private suspend fun TransitousClient.load(maxAge: Long = 15) =
        departures("station", count = 10, maxAge = maxAge, overlay = false).stopTimes.single().tripId

    @After fun cleanup() { cache.deleteRecursively() }

    @Test fun warmBoardReusesDecodedRowsAndForcedRefreshStillReplacesThem() = runBlocking {
        var requests = 0
        val c = TransitousClient(transport = { board((++requests).toString()) })
        suspend fun read(age: Long) = c.departures("station", count = 10, maxAge = age, overlay = false)
        val first = read(15)
        assertSame(first, read(15))
        val fresh = read(0)
        assertEquals("2", fresh.stopTimes.single().tripId)
        assertSame(fresh, read(15))
        assertEquals(2, requests)
    }

    @Test fun failedLiveRefreshAndMalformedReplacementPreserveTheGoodBoard() = runBlocking {
        val c = client()
        assertEquals("first", c.load())
        answer = 500 to ""
        assertTrue(runCatching { c.load(0) }.exceptionOrNull() is ApiException)
        answer = 200 to """{"stopTimes":"invalid"}"""
        assertTrue(runCatching { client().load() }.isFailure)
        answer = 500 to ""
        val restarted = client()
        assertEquals("first", restarted.load())
        assertNotNull(restarted.offlineFrom.value)
    }

    @Test fun successStatusWithAnErrorObjectIsNotAnEmptyBoard() = runBlocking {
        assertEquals("first", client().load())
        answer = 200 to """{"error":"unavailable"}"""
        assertTrue(runCatching { client().departures("station", count = 10, overlay = false) }.isFailure)
        answer = 500 to ""
        assertEquals("first", client().load())
    }

    @Test fun staleBoardIsNotAValidOfflineCopyAfterADay() = runBlocking {
        assertEquals("first", client().load())
        val old = System.currentTimeMillis() - 25 * 3600_000L
        assertTrue(File(cache, "responses").listFiles()!!.single().setLastModified(old))
        answer = 500 to ""
        val restarted = client()
        assertTrue(runCatching { restarted.load() }.exceptionOrNull() is ApiException)
        assertNull(restarted.offlineFrom.value)
    }

    @Test fun offlineFallbackDoesNotDateTheLastNearbyBoardAsFresh() = runBlocking {
        client().departures(here, 500, 10, overlay = false)
        val nearby = File(cache, "responses").listFiles()!!.single()
        val earlier = System.currentTimeMillis() - 3_600_000
        assertTrue(nearby.setLastModified(earlier))
        val modified = nearby.lastModified()
        answer = 500 to ""
        val restarted = client()
        val copy = restarted.departures(here, 500, 10, overlay = false)
        assertEquals("first", copy.stopTimes.single().tripId)
        assertNotNull(restarted.offlineFrom.value)
        assertEquals(modified, nearby.lastModified())
    }

    @Test fun aDelayedNearbyBoardDoesNotReplaceANewerLocation() = runBlocking {
        val started = CountDownLatch(1)
        val release = CountDownLatch(1)
        val c = TransitousClient(cacheDir = cache, transport = { url ->
            if ("radius=500" in url) {
                started.countDown()
                check(release.await(5, TimeUnit.SECONDS))
                board("first")
            } else board("second")
        })
        val first = async(Dispatchers.IO) { c.departures(here, 500, 10, overlay = false) }
        val there = LatLon(48.5, 15.5)
        try {
            assertTrue(started.await(5, TimeUnit.SECONDS))
            c.departures(there, 1500, 10, overlay = false)
        } finally { release.countDown() }
        first.await()
        val (board, center) = c.lastNearby(60, null)!!
        assertEquals(there, center)
        assertEquals("second", board.stopTimes.single().tripId)
    }

    @Test fun delayedBoardDoesNotOverwriteANewerForcedRefresh() = runBlocking {
        val started = CountDownLatch(1)
        val release = CountDownLatch(1)
        val c = TransitousClient(cacheDir = cache, transport = {
            if (started.count > 0) {
                started.countDown()
                check(release.await(5, TimeUnit.SECONDS))
                board("first")
            } else board("second")
        })
        val first = async(Dispatchers.IO) { c.load() }
        try {
            assertTrue(started.await(5, TimeUnit.SECONDS))
            assertEquals("second", c.load(0))
        } finally { release.countDown() }
        first.await()
        assertEquals("second", c.load())
    }

    @Test fun boardWithOnlyBrokenRowsDoesNotReplaceTheGoodCopy() = runBlocking {
        assertEquals("first", client().load())
        answer = 200 to """{"stopTimes":[{"mode":"BUS"}]}"""
        assertTrue(runCatching { client().departures("station", count = 10, overlay = false) }.isFailure)
        answer = 500 to ""
        assertEquals("first", client().load())
    }

    @Test fun noReadableRouteIsAnErrorButEmptyResultsAreValid() = runBlocking {
        suspend fun routes() = client().plan(here, LatLon(48.3, 16.4), null, false, overlay = false)
        answer = 200 to """{"itineraries":[], "direct":[]}"""
        assertTrue(routes().itineraries.isEmpty())
        answer = 200 to """{"itineraries":[{"duration":400}]}"""
        assertTrue(runCatching { routes() }.isFailure)
        answer = 200 to """{"itineraries":[], "direct":[{"duration":400}]}"""
        assertTrue(runCatching { routes() }.isFailure)
        answer = 500 to ""
        assertTrue(routes().itineraries.isEmpty())
    }

    @Test fun forcedNearbyRefreshSupersedesAnOlderLiveStageWithoutStoppingThePoller() = runBlocking {
        val refresh = NearbyRefresh()
        val firstStage = CompletableDeferred<Unit>()
        val lateStage = CompletableDeferred<Unit>()
        val shown = mutableListOf<String>()
        val poller = async {
            refresh.run {
                shown += client().load()
                firstStage.complete(Unit)
                lateStage.await()
                shown += "old board with live data"
            }
            "still running"
        }
        firstStage.await()
        answer = board("second")
        refresh.run { shown += client().load() }
        lateStage.complete(Unit)
        assertEquals("still running", poller.await())
        assertEquals(listOf("first", "second"), shown)
    }
}
