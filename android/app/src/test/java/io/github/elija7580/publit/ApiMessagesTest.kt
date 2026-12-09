// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.DeadlineExceededException
import kotlinx.coroutines.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.IOException
import java.net.UnknownHostException

class ApiMessagesTest {
    private val generic = "Something went wrong. Please try again."
    private val network = "Can't reach the server. Check your connection and try again."

    @Test
    fun knownCodeBecomesItsSentence() {
        assertEquals("We couldn't find what you were looking for.", ApiMessages.text("NOT_FOUND", "No such station"))
        assertEquals(
            "That took too long. Please try again.",
            ApiMessages.of(ApiProblem.from(408, """{"code":"TIMEOUT","title":"Request timed out"}""")),
        )
    }

    @Test
    fun unknownCodeShowsTheServersHumanTitle() {
        val p = ApiProblem.from(409, """{"code":"SOMETHING_NEW","title":"That seat is taken."}""")
        assertEquals("That seat is taken.", ApiMessages.of(p))
    }

    @Test
    fun codeShapedTitleBecomesTheGenericSentence() {
        assertEquals(generic, ApiMessages.text("SOMETHING_NEW", "SOMETHING_NEW"))
        assertEquals(generic, ApiMessages.of(ApiProblem.from(400, """{"title":"EMAIL_TAKEN"}""")))
        assertEquals(generic, ApiMessages.text(null, null))
    }

    @Test
    fun internalErrorIsAlwaysGenericAndTheTraceIdIsNeverShown() {
        assertEquals(generic, ApiMessages.text("INTERNAL_ERROR", "An unexpected error occurred."))
        val p = ApiProblem.from(500, """{"code":"INTERNAL_ERROR","title":"Error","detail":"Reference abc123","traceId":"abc123"}""")
        assertEquals(generic, ApiMessages.of(p))
        val noTitle = ApiProblem.from(500, """{"detail":"Reference abc123","traceId":"abc123"}""")
        assertEquals("abc123", noTitle.traceId)
        assertEquals(generic, ApiMessages.of(noTitle))
    }

    @Test
    fun transportFailuresAreTheNetworkSentence() {
        assertEquals(network, ApiMessages.of(IOException("socket closed")))
        assertEquals(network, ApiMessages.of(UnknownHostException("api.example")))
        assertEquals(network, ApiMessages.of(DeadlineExceededException(30_000)))
        assertEquals(network, ApiMessages.of(IOException("x"), "Could not load the connections. Try again in a moment."))
    }

    @Test
    fun appRefusalsKeepTheirOwnSentenceAndOtherFailuresAreGeneric() {
        assertEquals("Routing for this region is not available yet.", ApiMessages.of(ApiException("Routing for this region is not available yet.")))
        assertEquals(generic, ApiMessages.of(IllegalStateException("java.lang.Something happened")))
    }

    @Test
    fun screenWordingIsKeptUnlessTheCodeIsKnown() {
        val screen = "Could not load the connections. Try again in a moment."
        assertEquals("Too many attempts. Please wait a moment and try again.", ApiMessages.of(ApiProblem(429, "RATE_LIMITED", "Limit"), screen))
        assertEquals(screen, ApiMessages.of(ApiProblem(400, "SOMETHING_NEW", "Server English"), screen))
        assertEquals(screen, ApiMessages.of(ApiProblem(500, "INTERNAL_ERROR", "Error"), screen))
        assertEquals(screen, ApiMessages.textOr(null, screen))
        assertEquals(screen, ApiMessages.of(IllegalStateException("x"), screen))
    }

    @Test
    fun cancellationIsRethrownNeverShown() {
        assertThrows(CancellationException::class.java) { ApiMessages.of(CancellationException("gone")) }
        assertThrows(CancellationException::class.java) { ApiMessages.of(CancellationException("gone"), "screen") }
    }

    @Test
    fun aBareStringBodyIsTheTitle() {
        val p = ApiProblem.from(429, "\"Too many requests, slow down.\"")
        assertNull(p.code)
        assertEquals("Too many requests, slow down.", p.title)
        assertEquals("Too many requests, slow down.", ApiMessages.of(p))
    }

    @Test
    fun titleFallsBackToMessageThenError() {
        val m = ApiProblem.from(400, """{"message":"Your name is too long."}""")
        assertEquals("Your name is too long.", m.title)
        val e = ApiProblem.from(400, """{"error":"Bad request body."}""")
        assertEquals("Bad request body.", e.title)
        val both = ApiProblem.from(400, """{"title":"From the title.","message":"From the message.","detail":"More."}""")
        assertEquals("From the title.", both.title)
        assertEquals("More.", both.detail)
    }

    @Test
    fun aCodeIsNeverTakenFromATitle() {
        val p = ApiProblem.from(400, """{"message":"EMAIL_ALREADY_IN_USE"}""")
        assertNull(p.code)
        assertEquals(generic, ApiMessages.of(p))
    }
}
