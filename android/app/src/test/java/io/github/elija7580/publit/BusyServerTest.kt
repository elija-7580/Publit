// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.TransitousClient
import org.junit.Assert.assertEquals
import org.junit.Test
import java.net.SocketTimeoutException

/**
 * A busy or failing server (Android 1.3.3 test 07.12.2026): words instead of a status code. The map's calls are made once
 * (no retry since the switch to TransitGraph, 09.12.2026); a busy answer is said as one.
 */
class BusyServerTest {
    @Test fun screenShowsWordsNotTimeout() {
        assertEquals("Can't reach the server. Check your connection and try again.", TransitousClient.message(SocketTimeoutException("timeout"), "Try later"))
        assertEquals("No route", TransitousClient.message(ApiException("No route"), "Try later"))
    }

    @Test fun busyServerIsSaidAsBusy() {
        assertEquals("Too many attempts. Please wait a moment and try again.", TransitousClient.message(ApiProblem(429, "RATE_LIMITED", "Too many requests"), "Try later"))
        // A refusal with no known code keeps the screen's own sentence, never the server's code or status.
        assertEquals("Try later", TransitousClient.message(ApiProblem(503, null, null), "Try later"))
    }
}
