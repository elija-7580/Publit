// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.AppUpdateRules
import io.github.elija7580.publit.data.AppUpdateVerdict
import io.github.elija7580.publit.data.AppVersionInfo
import io.github.elija7580.publit.data.AppVersionService
import io.github.elija7580.publit.data.decodeJson
import io.github.elija7580.publit.sherlane.JourneySuggestion
import io.github.elija7580.publit.sherlane.JourneySuggestionRules
import io.github.elija7580.publit.sherlane.SaveSuggestion
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The update prompt (`GET app/version`): which verdict a build gets, when the check is due, and what the answer reads. */
class AppUpdateTest {
    private fun info(latest: Int, minimum: Int, url: String? = null) =
        AppVersionInfo(platform = "Android", latestBuild = latest, minimumBuild = minimum, latestVersion = "1.5", storeUrl = url)

    @Test fun aBuildBelowTheMinimumIsBlocked() {
        assertEquals(AppUpdateVerdict.Required, AppUpdateRules.verdict(150, info(160, 155), null))
        assertEquals(AppUpdateVerdict.Required, AppUpdateRules.verdict(150, info(160, 155), 160))
        assertEquals(AppUpdateVerdict.Required, AppUpdateRules.verdict(150, info(0, 151), null))
    }

    @Test fun aBuildBelowTheLatestGetsTheNoteOncePerVersion() {
        assertEquals(AppUpdateVerdict.Offer(160), AppUpdateRules.verdict(156, info(160, 100), null))
        assertEquals(AppUpdateVerdict.Offer(160), AppUpdateRules.verdict(156, info(160, 100), 158))
        assertEquals(AppUpdateVerdict.None, AppUpdateRules.verdict(156, info(160, 100), 160))
        assertEquals(AppUpdateVerdict.Offer(161), AppUpdateRules.verdict(156, info(161, 100), 160))
    }

    @Test fun theCurrentBuildSeesNothing() {
        assertEquals(AppUpdateVerdict.None, AppUpdateRules.verdict(160, info(160, 150), null))
        assertEquals(AppUpdateVerdict.None, AppUpdateRules.verdict(170, info(160, 150), null))
        assertEquals(AppUpdateVerdict.None, AppUpdateRules.verdict(160, info(0, 0), null))
    }

    @Test fun aFailedCheckShowsNothingAndNeverBlocks() {
        assertEquals(AppUpdateVerdict.None, AppUpdateRules.verdict(1, null, null))
        assertEquals(AppUpdateVerdict.None, AppUpdateRules.verdict(0, info(160, 155), null))
    }

    @Test fun theCheckIsMadeAtMostOnceADay() {
        val now = 1_800_000_000_000L
        val hour = 3_600_000L
        assertTrue(AppUpdateRules.isDue(null, now, false))
        assertFalse(AppUpdateRules.isDue(now - hour, now, false))
        assertFalse(AppUpdateRules.isDue(now - 23 * hour, now, false))
        assertTrue(AppUpdateRules.isDue(now - 24 * hour, now, false))
        // A blocked build asks again at every launch.
        assertTrue(AppUpdateRules.isDue(now - 60_000, now, true))
        // A last check in the future (the clock moved) is due.
        assertTrue(AppUpdateRules.isDue(now + hour, now, false))
    }

    @Test fun theChannelComesFromTheInstallerWhereItIsKnown() {
        assertEquals("play", AppUpdateRules.channel("com.android.vending", debug = true))
        assertEquals("direct", AppUpdateRules.channel("org.fdroid.fdroid", debug = false))
        assertEquals("play", AppUpdateRules.channel(null, debug = false))
        assertEquals("direct", AppUpdateRules.channel(null, debug = true))
        assertEquals(mapOf("platform" to "android", "channel" to "play"), AppVersionService.query("play"))
    }

    @Test fun theAnswerIsReadAsTheServerWritesIt() {
        val json = """{ "platform": "Android", "latestBuild": 160, "minimumBuild": 150, "latestVersion": "1.5",
            "storeUrl": "https://play.google.com/store/apps/details?id=x", "channel": "play", "messages": { "de": "Bitte aktualisieren." } }"""
        val decoded: AppVersionInfo = decodeJson(json.toByteArray())
        assertEquals(160, decoded.latestBuild)
        assertEquals(150, decoded.minimumBuild)
        assertEquals("Bitte aktualisieren.", decoded.message("de"))
        assertEquals("Bitte aktualisieren.", decoded.message("de-AT"))
        assertNull(decoded.message("fr"))
        assertEquals("https://play.google.com/store/apps/details?id=x", AppUpdateRules.storeUrl(decoded, "p"))
        assertEquals("https://play.google.com/store/apps/details?id=p", AppUpdateRules.storeUrl(info(1, 0, "http://example.org"), "p"))
        assertEquals("https://play.google.com/store/apps/details?id=p", AppUpdateRules.storeUrl(null, "p"))
    }
}

/** Suggested trips (`GET journeys/suggestions`): what is shown, what a dismissal keeps and what a save sends. */
class JourneySuggestionsTest {
    private fun suggestion(imported: List<Int>, name: String = "Zagreb → Split") =
        JourneySuggestion(suggestedName = name, reason = "Back-to-back tickets", importedTicketIds = imported)

    @Test fun theAnswerIsReadLeniently() {
        val json = """[{ "suggestedName": "Zagreb → Split", "reason": "Back-to-back tickets",
            "legs": [{ "id": 1, "isImported": true, "originName": "Zagreb", "destinationName": "Split", "status": "Active" }],
            "importedTicketIds": [2, 1], "ticketIds": [] }]"""
        val list: List<JourneySuggestion> = decodeJson(json.toByteArray())
        assertEquals("Zagreb → Split", list.first().legs.first().title)
        assertEquals("i:1,2|t:", list.first().key)
    }

    @Test fun aDismissedSuggestionStaysAway() {
        val a = suggestion(listOf(1, 2))
        val b = suggestion(listOf(3, 4))
        val dismissed = JourneySuggestionRules.dismissing(a, emptyList())
        assertEquals(listOf(b), JourneySuggestionRules.shown(listOf(a, b), dismissed))
        assertEquals(emptyList<JourneySuggestion>(), JourneySuggestionRules.shown(listOf(suggestion(listOf(2, 1))), dismissed))
        assertEquals(emptyList<JourneySuggestion>(), JourneySuggestionRules.shown(listOf(suggestion(emptyList())), emptyList()))
        assertEquals(dismissed, JourneySuggestionRules.parse(JourneySuggestionRules.format(dismissed)))
    }

    @Test fun dismissalsAreCapped() {
        var dismissed = emptyList<String>()
        repeat(JourneySuggestionRules.DISMISSED_LIMIT + 10) { dismissed = JourneySuggestionRules.dismissing(suggestion(listOf(it)), dismissed) }
        assertEquals(JourneySuggestionRules.DISMISSED_LIMIT, dismissed.size)
    }

    @Test fun aSaveSendsTheNameAndTheTicketIds() {
        assertEquals(SaveSuggestion("Trip from your tickets", listOf(5, 6), emptyList()),
            JourneySuggestionRules.request(suggestion(listOf(5, 6), name = "  "), "Trip from your tickets"))
        assertEquals(JourneySuggestionRules.NAME_LIMIT,
            JourneySuggestionRules.request(suggestion(listOf(5), name = "x".repeat(300)), "x").name.length)
    }
}
