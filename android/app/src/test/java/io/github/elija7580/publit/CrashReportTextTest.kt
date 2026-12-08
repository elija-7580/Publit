// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.CrashReportText
import org.junit.Assert.assertEquals
import org.junit.Test

/** What a crash report loses before it is shown or sent (CrashReportText.clean). */
class CrashReportTextTest {
    @Test fun webAddressesAreCutToTheHost() {
        assertEquals("see example.com now", CrashReportText.clean("see https://example.com/a?b=1 now"))
    }

    @Test fun userInfoOfAnAddressIsDropped() {
        assertEquals("host example.org ok", CrashReportText.clean("host https://user:pw@example.org:8080/x ok"))
    }

    @Test fun emailAddressesBecomeEmail() {
        assertEquals("mail me at [email] please", CrashReportText.clean("mail me at rider.name+x@example.org please"))
    }

    @Test fun commaSeparatedCoordinatesBecomeCoordinates() {
        assertEquals("at [coordinates] now", CrashReportText.clean("at 45.8150, 15.9819 now"))
    }

    @Test fun spaceSeparatedCoordinatesBecomeCoordinates() {
        assertEquals("at [coordinates]", CrashReportText.clean("at 45.8150 15.98191234"))
    }

    @Test fun shortDecimalsAreKept() {
        assertEquals("version 1.2 and 3.14", CrashReportText.clean("version 1.2 and 3.14"))
    }

    @Test fun unixPathsBecomePath() {
        assertEquals("file [path] failed", CrashReportText.clean("file /data/user/0/app/files/x.db failed"))
        assertEquals("[path] and [path]", CrashReportText.clean("/storage/emulated/0/a.txt and /sdcard/b.txt"))
    }

    @Test fun windowsPathsBecomePath() {
        assertEquals("open [path] now", CrashReportText.clean("open C:\\Users\\rider\\a.txt now"))
    }

    @Test fun uuidsBecomeId() {
        assertEquals("id [id]", CrashReportText.clean("id 123e4567-e89b-12d3-a456-426614174000"))
    }

    @Test fun longHexBecomesId() {
        assertEquals("token [id]", CrashReportText.clean("token 0123456789abcdef0123456789abcdef"))
    }

    @Test fun shortHexIsKept() {
        assertEquals("hash 0123456789abcdef", CrashReportText.clean("hash 0123456789abcdef"))
    }

    @Test fun exceptionsAndStackFramesStayReadable() {
        val trace = "java.lang.IllegalStateException: boom\n\tat io.github.elija7580.publit.ui.Foo.bar(Foo.kt:42)"
        assertEquals(trace, CrashReportText.clean(trace))
    }

    @Test fun messageIsCappedAt4000Characters() {
        val cleaned = CrashReportText.clean("x".repeat(5000))
        assertEquals(4000, cleaned.length)
        assertEquals("x".repeat(4000), cleaned)
    }

    @Test fun shortMessageIsNotCut() {
        assertEquals("short", CrashReportText.clean("short"))
    }
}
