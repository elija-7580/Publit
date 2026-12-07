// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException
import java.net.SocketTimeoutException

/** A busy Transitous (HTTP 429, Android 1.3.3 test 07.12.2026): one retry, then words instead of a status code. */
class BusyServerTest {
    @Suppress("UNCHECKED_CAST")
    private fun answers(vararg steps: Any): Pair<suspend () -> Pair<Int, String>, () -> Int> {
        var i = 0
        val op: suspend () -> Pair<Int, String> = {
            val s = steps[i++]
            if (s is Throwable) throw s
            s as Pair<Int, String>
        }
        return op to { i }
    }

    @Test fun busyIsAskedOnceMore() = runBlocking {
        val (op, calls) = answers(429 to "", 200 to "ok")
        assertEquals(200 to "ok", TransitousClient.withRetry(op))
        assertEquals(2, calls())
    }

    @Test fun gatewayErrorIsAskedOnceMore() = runBlocking {
        val (op, calls) = answers(503 to "", 200 to "ok")
        assertEquals(200, TransitousClient.withRetry(op).first)
        assertEquals(2, calls())
    }

    @Test fun droppedConnectionIsAskedOnceMore() = runBlocking {
        val (op, calls) = answers(IOException("reset"), 200 to "ok")
        assertEquals(200, TransitousClient.withRetry(op).first)
        assertEquals(2, calls())
    }

    @Test fun onlyOneRetry() = runBlocking {
        val (op, calls) = answers(429 to "", 429 to "")
        assertEquals(429, TransitousClient.withRetry(op).first)
        assertEquals(2, calls())
    }

    @Test fun otherAnswersAreNotRepeated() = runBlocking {
        val (op, calls) = answers(400 to "bad")
        assertEquals(400, TransitousClient.withRetry(op).first)
        assertEquals(1, calls())
    }

    @Test fun timeoutIsNotRepeated() = runBlocking {
        val (op, calls) = answers(SocketTimeoutException("timeout"), 200 to "ok")
        try { TransitousClient.withRetry(op); fail("expected timeout") } catch (e: SocketTimeoutException) { assertEquals("timeout", e.message) }
        assertEquals(1, calls())
    }

    @Test fun screenShowsWordsNotTimeout() {
        assertEquals("Try later", TransitousClient.message(SocketTimeoutException("timeout"), "Try later"))
        assertEquals("No route", TransitousClient.message(ApiException("No route"), "Try later"))
    }
}
