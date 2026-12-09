package io.github.elija7580.publit

import io.github.elija7580.publit.data.Support
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Support products (same rules as iOS); What's new: ReleaseNotesTest. */
class CommunityTest {
    @Test fun supportIdsMatchIos() {
        assertEquals("io.github.elija7580.publit.support.monthly.150", Support.monthlyId(150))
        assertEquals(listOf(150, 300, 500, 1000, 2000, 5000), Support.monthlyCents)
        assertEquals(Support.Kind.ONE_TIME to 500, Support.parse(Support.oneTimeId(500)))
        assertNull(Support.parse("io.github.elija7580.publit.support.monthly.123"))
        val ids = listOf(Support.monthlyId(5000), Support.oneTimeId(300), Support.monthlyId(150))
        assertEquals(listOf(Support.monthlyId(150), Support.monthlyId(5000)), Support.sorted(ids, { it }, Support.Kind.MONTHLY))
    }
}
