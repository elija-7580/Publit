// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.CrashChoice
import io.github.elija7580.publit.data.CrashLaunchAction
import io.github.elija7580.publit.data.CrashReportPolicy
import io.github.elija7580.publit.data.CrashReportStore
import io.github.elija7580.publit.data.CrashReportText
import io.github.elija7580.publit.data.Feedback
import io.github.elija7580.publit.data.FeedbackBody
import io.github.elija7580.publit.data.encodeJson
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

/** Crash reports and "Report a problem" to Publit's server: the choice, the text (no identifiers) and the request body. */
class CrashReportsTest {
    private val trace = """
        java.lang.IllegalStateException: request https://api.example.org/plan?fromPlace=45.81234,15.97765&toPlace=lat=45.80123 failed for rider@example.com
        	at io.github.elija7580.publit.data.TransitousClient.plan(TransitousClient.kt:120)
        	at io.github.elija7580.publit.ui.PlanViewModel.search(PlanViewModel.kt:480)
        Caused by: java.io.IOException: id 123e4567-e89b-12d3-a456-426614174000 from 192.168.1.20
    """.trimIndent()

    private fun report() = CrashReportText.compose("1.3.5 (1004005)", "Android 15 (API 35)", "Google Pixel 8", "main", trace)

    @Test fun nothingIsSentBeforeTheRiderChose() {
        assertEquals(CrashLaunchAction.ASK, CrashReportPolicy.onLaunch(CrashChoice.UNASKED, 1))
        assertEquals(CrashLaunchAction.NOTHING, CrashReportPolicy.onLaunch(CrashChoice.UNASKED, 0))
        assertEquals(CrashLaunchAction.SEND, CrashReportPolicy.onLaunch(CrashChoice.SEND, 3))
        assertEquals(CrashLaunchAction.DELETE, CrashReportPolicy.onLaunch(CrashChoice.DONT_SEND, 2))
        assertEquals(CrashLaunchAction.NOTHING, CrashReportPolicy.onLaunch(CrashChoice.SEND, 0))
        assertEquals(CrashLaunchAction.SEND, CrashReportPolicy.afterChoice(CrashChoice.SEND))
        assertEquals(CrashLaunchAction.DELETE, CrashReportPolicy.afterChoice(CrashChoice.DONT_SEND))
        assertEquals(CrashLaunchAction.NOTHING, CrashReportPolicy.afterChoice(CrashChoice.UNASKED))
    }

    @Test fun theChoiceIsReadBack() {
        assertEquals(CrashChoice.UNASKED, CrashChoice.from(null))
        assertEquals(CrashChoice.UNASKED, CrashChoice.from(""))
        assertEquals(CrashChoice.UNASKED, CrashChoice.from("something"))
        assertEquals(CrashChoice.SEND, CrashChoice.from(CrashChoice.SEND.stored))
        assertEquals(CrashChoice.DONT_SEND, CrashChoice.from(CrashChoice.DONT_SEND.stored))
    }

    @Test fun eachReportIsSentOnceAndAFailureKeepsTheRest() = runBlocking {
        val deleted = mutableListOf<String>()
        val sent = CrashReportPolicy.sendEach(listOf("a", "b", "c"), send = { it != "b" }, delete = { deleted += it })
        assertEquals(1, sent)
        assertEquals(listOf("a"), deleted)
        val all = mutableListOf<String>()
        assertEquals(2, CrashReportPolicy.sendEach(listOf("b", "c"), send = { true }, delete = { all += it }))
        assertEquals(listOf("b", "c"), all)
    }

    @Test fun theReportHoldsVersionsAndDeviceButNoPlaceAddressOrId() {
        val text = report()
        assertTrue(text.startsWith("Publit 1.3.5 (1004005) · Android 15 (API 35) · Google Pixel 8\n"))
        assertTrue(text.contains("at io.github.elija7580.publit.data.TransitousClient.plan(TransitousClient.kt:120)"))
        assertTrue(text.contains("https://api.example.org/…"))
        for (secret in listOf("45.81234", "15.97765", "45.80123", "fromPlace=", "rider@example.com", "123e4567", "192.168.1.20")) {
            assertFalse(secret, text.contains(secret))
        }
        assertTrue(text.length <= Feedback.MESSAGE_MAX)
    }

    @Test fun theStepsStayOnThePhone() {
        val saved = CrashReportText.withSteps(report(), listOf("10:00:01 nearby active=true", "10:00:02 plan: 3 routes"))
        assertTrue(saved.contains("plan: 3 routes"))
        val sent = CrashReportText.forSending(saved)
        assertFalse(sent.contains("plan: 3 routes"))
        assertFalse(sent.contains(CrashReportText.STEPS_MARKER))
        assertEquals(report().trim(), sent)
        assertEquals("java.lang.IllegalStateException: request https://api.example.org/… failed for [email]", CrashReportText.subject(sent))
    }

    @Test fun aLongTraceIsCutToTheServersCap() {
        val long = CrashReportText.compose("1.3.5 (1)", "Android 15", "Pixel", "main", "x\n".repeat(10_000))
        assertTrue(long.length <= Feedback.MESSAGE_MAX)
        assertTrue(CrashReportText.subject("Publit\n\n" + "y".repeat(500)).length <= Feedback.SUBJECT_MAX)
    }

    @Test fun atMostFiveReportsAreKeptAndTheOldestGoFirst() {
        val dir = Files.createTempDirectory("crash").toFile()
        try {
            val store = CrashReportStore(dir)
            for (i in 1..7) store.save("report $i", 1_000L + i)
            assertEquals(5, store.count())
            assertEquals(listOf("report 3", "report 4", "report 5", "report 6", "report 7"), store.all().map { store.read(it) })
            store.save("same time", 1_007L)
            assertEquals("same time", store.read(store.newest()!!))
            store.deleteAll()
            assertEquals(0, store.count())
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test fun theCrashBodyIsCategoryCrashWithoutEmailOrStation() {
        val json = Json.parseToJsonElement(encodeJson(Feedback.crash(CrashReportText.withSteps(report(), listOf("step")), "1.3.5 (1004005)"))).jsonObject
        assertEquals(setOf("message", "subject", "category", "appVersion", "platform"), json.keys)
        assertEquals("Crash", json["category"]!!.jsonPrimitive.content)
        assertEquals("Android", json["platform"]!!.jsonPrimitive.content)
        assertEquals("1.3.5 (1004005)", json["appVersion"]!!.jsonPrimitive.content)
        assertFalse(json["message"]!!.jsonPrimitive.content.contains("step"))
    }

    @Test fun aProblemIsTheRidersWordsOnly() {
        assertNull(Feedback.problem("   \n ", "1.3.5 (1)"))
        val body = Feedback.problem("  The map is empty.  ", "1.3.5 (1)")!!
        assertEquals(FeedbackBody(message = "The map is empty.", category = "Problem", appVersion = "1.3.5 (1)", platform = "Android"), body)
        val json = Json.parseToJsonElement(encodeJson(body)).jsonObject
        assertEquals(setOf("message", "category", "appVersion", "platform"), json.keys)
        assertEquals(Feedback.MESSAGE_MAX, Feedback.problem("a".repeat(5000), "1")!!.message.length)
        assertEquals("1.3.5 (1004005)", Feedback.appVersion("1.3.5", 1004005))
    }

    @Test fun aCutNeverSplitsAnEmoji() {
        val text = "a".repeat(3) + "🚋"
        assertEquals("aaa", Feedback.clip(text, 4))
        assertEquals(text, Feedback.clip(text, 5))
    }
}
