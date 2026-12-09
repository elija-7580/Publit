// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Duration
import java.time.Instant

/** Each change of a usual route is notified once (and again only after it was forgotten, 14 days on). */
class UsualNotifiedTest {
    private val now = Instant.parse("2026-12-09T06:30:00Z")
    private val route = "00000000-0000-0000-0000-00000000000a"

    @Test fun aNewItemIsUnseenOnce() {
        val first = UsualNotifiedRules.unseen(emptyMap(), route, listOf("warn|Detour", "warn|Detour"), now)
        assertEquals(listOf("warn|Detour"), first)
        val seen = UsualNotifiedRules.remember(emptyMap(), route, first, now)
        assertTrue(UsualNotifiedRules.unseen(seen, route, listOf("warn|Detour"), now.plusSeconds(3600)).isEmpty())
    }

    @Test fun anotherRoutesItemIsItsOwn() {
        val seen = UsualNotifiedRules.remember(emptyMap(), route, listOf("warn|Detour"), now)
        assertEquals(listOf("warn|Detour"), UsualNotifiedRules.unseen(seen, "other", listOf("warn|Detour"), now))
    }

    @Test fun anItemIsForgottenAfterFourteenDays() {
        val seen = UsualNotifiedRules.remember(emptyMap(), route, listOf("warn|Detour"), now)
        val later = now.plus(Duration.ofDays(15))
        assertEquals(listOf("warn|Detour"), UsualNotifiedRules.unseen(seen, route, listOf("warn|Detour"), later))
        // Remembering again prunes the forgotten one and keeps the new day.
        val again = UsualNotifiedRules.remember(seen, route, listOf("warn|Detour"), later)
        assertEquals(later, again[UsualNotifiedRules.key(route, "warn|Detour")])
    }

    @Test fun aSeenItemKeepsTheDayItWasFirstSeen() {
        val seen = UsualNotifiedRules.remember(emptyMap(), route, listOf("cancel|tram 2|2026-12-09"), now)
        val again = UsualNotifiedRules.remember(seen, route, listOf("cancel|tram 2|2026-12-09"), now.plus(Duration.ofDays(3)))
        assertEquals(now, again[UsualNotifiedRules.key(route, "cancel|tram 2|2026-12-09")])
    }

    @Test fun theStoreRoundTripsItsMap() {
        val seen = mapOf(UsualNotifiedRules.key(route, "warn|x") to now)
        assertEquals(seen, UsualRouteNotified.decode(UsualRouteNotified.encode(seen)))
        assertTrue(UsualRouteNotified.decode("not json").isEmpty())
    }
}
