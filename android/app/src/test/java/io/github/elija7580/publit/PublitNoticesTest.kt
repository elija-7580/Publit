// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.PublitNotices
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

/** Notices from Publit to everyone (publit.eu/hinweise/hinweise.json), as on iOS (PublitNoticesTests). */
class PublitNoticesTest {
    private val json = """
    {"notices":[
      {"id":"old","from":"2026-11-01","until":"2026-11-30","title":{"en":"Old"},"text":{"en":"Gone"}},
      {"id":"all","from":"2026-12-01","until":"2026-12-31","title":{"en":"Hello","de":"Hallo"},"text":{"en":"For all"}},
      {"id":"fahrplanwechsel-2026-12","from":"2026-12-13","until":"2026-12-27","countries":["AT"],"symbol":"calendar",
       "title":{"de":"Neuer Fahrplan","en":"New timetable"},"text":{"de":"Seit 13. Dezember","en":"Since 13 December"},
       "url":"https://publit.eu/fahrplanwechsel/","link":{"de":"Was sich ändert","en":"What changes"}}
    ]}
    """.trimIndent()

    private val now = Instant.parse("2026-12-14T08:00:00Z")

    @Test fun picksNewestFittingNoticeForRegion() {
        val feed = PublitNotices.parse(json)
        assertEquals("fahrplanwechsel-2026-12", PublitNotices.current(feed, now, "AT", emptySet())?.id)
        assertEquals("fahrplanwechsel-2026-12", PublitNotices.current(feed, now, "at", emptySet())?.id)
        assertEquals("all", PublitNotices.current(feed, now, "DE", emptySet())?.id)
        assertEquals("all", PublitNotices.current(feed, now, null, emptySet())?.id)
    }

    @Test fun dismissedAndExpiredAreHidden() {
        val feed = PublitNotices.parse(json)
        assertEquals("all", PublitNotices.current(feed, now, "AT", setOf("fahrplanwechsel-2026-12"))?.id)
        assertNull(PublitNotices.current(feed, now, "AT", setOf("fahrplanwechsel-2026-12", "all")))
        // Days count in Vienna: 23:30 UTC on 31 Dec is already 1 Jan there.
        assertNull(PublitNotices.current(feed, Instant.parse("2026-12-31T23:30:00Z"), "DE", emptySet()))
        assertEquals("all", PublitNotices.current(feed, Instant.parse("2026-12-31T22:30:00Z"), "DE", emptySet())?.id)
    }

    @Test fun linksOnlyToPublitOverHttps() {
        val feed = PublitNotices.parse(json)!!
        assertEquals("https://publit.eu/fahrplanwechsel/", feed.notices[2].linkUrl)
        assertNull(PublitNotices.Notice(id = "x", url = "https://example.com/").linkUrl)
        assertNull(PublitNotices.Notice(id = "x", url = "http://publit.eu/").linkUrl)
    }

    @Test fun brokenFileIsIgnored() {
        assertNull(PublitNotices.parse("<html>"))
    }
}
