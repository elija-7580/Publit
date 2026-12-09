// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.retryOnceAfter401
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

class ApiRetryTest {
    @Test
    fun problemReadsCodeAndTitleFromTheEnvelope() {
        val p = ApiProblem.from(401, """{"status":401,"title":"Sign in again","code":"NOT_FOUND","traceId":"x"}""")
        assertEquals(401, p.status)
        assertEquals("NOT_FOUND", p.code)
        assertEquals("Sign in again", p.title)
    }

    @Test
    fun problemFromANonJsonBodyHasNoCodeOrTitle() {
        val p = ApiProblem.from(502, "<html>bad gateway</html>")
        assertEquals(502, p.status)
        assertNull(p.code)
        assertNull(p.title)
    }

    @Test
    fun problemIgnoresBlankAndNonTextFields() {
        val p = ApiProblem.from(400, """{"code":"  ","title":42}""")
        assertNull(p.code)
        assertNull(p.title)
    }

    @Test
    fun a401RefreshesOnceAndRetriesWithTheNewToken() = runBlocking {
        var current = "old"
        val seen = mutableListOf<String?>()
        var refusedToken: String? = "unset"
        val result = retryOnceAfter401(
            token = { current },
            refresh = { rejected -> refusedToken = rejected; current = "new"; true },
            call = { token ->
                seen += token
                if (token == "old") throw ApiProblem(401, null, null)
                "done"
            },
        )
        assertEquals("done", result)
        assertEquals("old", refusedToken)
        assertEquals(listOf<String?>("old", "new"), seen)
    }

    @Test
    fun a401ThatCannotBeRefreshedIsThrown() {
        var calls = 0
        assertThrows(ApiProblem::class.java) {
            runBlocking {
                retryOnceAfter401(
                    token = { "t" },
                    refresh = { false },
                    call = { calls++; throw ApiProblem(401, null, null) },
                )
            }
        }
        assertEquals(1, calls)
    }

    @Test
    fun nonAuthFailuresDoNotRefresh() {
        var refreshes = 0
        assertThrows(ApiProblem::class.java) {
            runBlocking {
                retryOnceAfter401(
                    token = { "t" },
                    refresh = { refreshes++; true },
                    call = { throw ApiProblem(403, "FORBIDDEN", null) },
                )
            }
        }
        assertEquals(0, refreshes)
    }
}
