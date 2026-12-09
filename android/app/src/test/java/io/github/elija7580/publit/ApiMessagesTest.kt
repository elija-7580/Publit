// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.AppProblem
import io.github.elija7580.publit.data.DeadlineExceededException
import io.github.elija7580.publit.data.SignInCancelled
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.io.IOException
import java.net.UnknownHostException

class ApiMessagesTest {
    private val generic = "Something went wrong. Please try again."
    private val network = "Can't reach the server. Check your connection and try again."

    @Test
    fun knownCodeBecomesItsSentence() {
        assertEquals("Invalid credentials.", ApiMessages.text("INVALID_CREDENTIALS", "Wrong email or password"))
        assertEquals(
            "Couldn't verify this app with Google Play. Check your connection and try again.",
            ApiMessages.of(ApiProblem.from(401, """{"code":"APP_SESSION_REQUIRED","title":"App session required"}""")),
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
        assertEquals(network, ApiMessages.of(IOException("x"), "Couldn't save this usual route. Try again."))
    }

    @Test
    fun appRefusalsKeepTheirOwnSentenceAndOtherFailuresAreGeneric() {
        assertEquals("Routing for this region is not available yet.", ApiMessages.of(ApiException("Routing for this region is not available yet.")))
        assertEquals(generic, ApiMessages.of(IllegalStateException("java.lang.Something happened")))
        assertEquals("Couldn't sign in with Google. Please try again.", ApiMessages.of(AppProblem("GOOGLE_SIGNIN_NOT_CONFIGURED")))
        assertEquals("Couldn't sign in with Apple. Please try again.", ApiMessages.of(AppProblem("APPLE_SIGNIN_NOT_CONFIGURED")))
        assertEquals("", ApiMessages.of(SignInCancelled()))
    }

    @Test
    fun screenWordingIsKeptUnlessTheCodeIsKnown() {
        val screen = "Couldn't save this usual route. Try again."
        assertEquals("You can keep up to 10 usual routes", ApiMessages.of(ApiProblem(409, "USUAL_ROUTE_LIMIT", "Limit"), screen))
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

    @Test
    fun everySentenceIsInTheStringCatalogue() {
        val catalogue = File("../../ios/Sources/Shared/Localizable.xcstrings")
        val keys = (Json.parseToJsonElement(catalogue.readText()).jsonObject["strings"] as JsonObject).keys
        val missing = ApiMessages.allSentences.filter { it !in keys }
        assertTrue("Not in Localizable.xcstrings: $missing", missing.isEmpty())
    }
}
