// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.AgencyNoticeItemDto
import io.github.elija7580.publit.data.AgencyNoticesDto
import io.github.elija7580.publit.data.RideNote
import io.github.elija7580.publit.data.TransitGraphMapping
import org.junit.Assert.assertEquals
import org.junit.Test

class StopNoticesMappingTest {
    @Test
    fun noticesWithNeitherHeaderNorDescriptionAndEmptyAgenciesAreLeftOut() {
        val groups = TransitGraphMapping.stopNotices(listOf(
            AgencyNoticesDto(operatorGlobalId = "gt-a", operatorName = "Agency A", items = listOf(
                AgencyNoticeItemDto(header = "  Stop closed  ", description = "", noticeUrl = " ", ai = true),
                AgencyNoticeItemDto(header = null, description = null),
            )),
            AgencyNoticesDto(operatorGlobalId = "gt-b", operatorName = "Agency B", items = listOf(AgencyNoticeItemDto(header = " "))),
        ))
        assertEquals(1, groups.size)
        val notice = groups.single().notices.single()
        assertEquals(RideNote.NOTICE, notice.kind)
        assertEquals("Stop closed", notice.title)
        assertEquals(null, notice.url)
        assertEquals(true, notice.ai)
    }
}
