// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.LostTime
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.TravelLog
import io.github.elija7580.publit.data.YearReview
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneOffset

/** "Your year in review" (iOS YearReviewTests): the year of "Your statistics" as a story. */
class YearReviewTest {
    private val utc = ZoneOffset.UTC
    private fun day(y: Int, m: Int, d: Int, h: Int = 8): Instant = java.time.LocalDateTime.of(y, m, d, h, 0).toInstant(utc)

    private fun entry(id: String, start: Instant, mode: String = "SUBWAY", name: String = "U6", km: Double = 6.0, country: String? = "at") =
        TravelLog.Entry(id, start, start.plusSeconds(1200),
            listOf(TravelLog.Ride(LostTime.Ride(mode = mode, routeShortName = name), km * 1000, 1200.0, country)))

    @Test fun whichYear() {
        val log = listOf(entry("a", day(2026, 3, 2)), entry("b", day(2026, 3, 3)), entry("c", day(2026, 11, 4)))
        assertEquals(2026, YearReview.year(log, day(2026, 12, 11), utc))
        assertEquals("January looks back on the year that ended", 2026, YearReview.year(log, day(2027, 1, 20), utc))
        assertNull(YearReview.year(log, day(2027, 2, 1), utc))
        assertNull(YearReview.year(log.take(2), day(2026, 12, 11), utc))
    }

    @Test fun factsOfTheYear() {
        val log = listOf(entry("old", day(2025, 6, 1)), entry("a", day(2026, 3, 2)), entry("b", day(2026, 3, 9)),
            entry("c", day(2026, 5, 16, 18), "LONG_DISTANCE", "RJ", km = 300.0, country = "de"))
        val lost = listOf(LostTime.Entry("a", "", day(2026, 3, 2), day(2026, 3, 2)),
            LostTime.Entry("b", "", day(2026, 3, 9), day(2026, 3, 9).plusSeconds(300)),
            LostTime.Entry("c", "", day(2026, 5, 16), day(2026, 5, 16)))
        val r = YearReview.make(log, lost, 2026, day(2027, 1, 5), utc)
        assertEquals(3, r.summary.trips)
        assertEquals(365, r.days.size)
        assertEquals("1 January 2026 is a Thursday", 3, r.firstWeekday)
        assertEquals(1, r.days[31 + 28 + 1])
        assertEquals(3, r.daysWithTrips)
        assertEquals(300_000.0, r.longestMeters, 0.001)
        assertEquals(3, r.busiestMonth?.index)
        assertEquals(2, r.busiestMonth?.trips)
        assertEquals(ModeGroup.TRAIN, r.topMode?.first?.group)
        assertEquals(0, r.favouriteWeekday)
        assertEquals(0, r.favouritePart)
        assertEquals(YearReview.Page.entries.toList(), r.pages)
    }

    @Test fun pagesWithLittleToSay() {
        val log = (2..4).map { entry("f$it", day(2026, 3, it), "FERRY", "F1", km = 0.5, country = null) }
        val r = YearReview.make(log, emptyList(), 2026, day(2026, 12, 11), utc)
        assertEquals(listOf(YearReview.Page.INTRO, YearReview.Page.DISTANCE, YearReview.Page.TIME, YearReview.Page.MONTHS,
            YearReview.Page.LINES, YearReview.Page.MODES, YearReview.Page.WHEN, YearReview.Page.SHARE), r.pages)
    }

    @Test fun firstMaxKeepsTheEarlierOnATie() {
        assertEquals(1, YearReview.firstMax(listOf(1, 3, 3, 0)))
        assertEquals(0, YearReview.firstMax(listOf(0, 0)))
    }
}
