// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The sign-in merge of usual routes: the phone keeps its routes, the account's are copied down, and neither side passes ten. */
class UsualRouteMergeTest {
    private val legs = listOf(RouteLeg(mode = "TRAM", isTransit = true, routeShortName = "2", operatorGlobalId = "gt-zet"))
    private fun device(id: String, accountId: Int? = null) = UsualRoute(id, "Route $id", legs, accountId = accountId)
    private fun account(id: Int, clientId: String?, kind: Int = JourneyKind.USUAL) =
        JourneyDto(id = id, clientId = clientId, name = "Account $id", kind = kind, routeLegs = legs,
            usualSchedule = UsualSchedule(UsualRouteRules.WEEKDAYS, "07:30", 60, true))

    private val a = "00000000-0000-0000-0000-00000000000a"
    private val b = "00000000-0000-0000-0000-00000000000b"
    private val c = "00000000-0000-0000-0000-00000000000c"

    @Test fun phoneRoutesTheAccountLacksAreUploaded() {
        val plan = UsualRouteMerge.plan(listOf(device(a), device(b)), listOf(account(7, a)))
        assertEquals(mapOf(a to 7), plan.links)
        assertEquals(listOf(b), plan.upload.map { it.id })
        assertTrue(plan.download.isEmpty())
    }

    @Test fun accountRoutesThePhoneLacksAreDownloadedWithTheirClientId() {
        val plan = UsualRouteMerge.plan(listOf(device(a)), listOf(account(7, a), account(8, c)))
        assertEquals(listOf(c), plan.download.map { it.id })
        assertEquals(8, plan.download[0].accountId)
        assertEquals(UsualRouteRules.WEEKDAYS, plan.download[0].schedule?.days)
    }

    @Test fun anAccountRouteWithoutAClientIdGetsANewPhoneId() {
        val plan = UsualRouteMerge.plan(emptyList(), listOf(account(9, null)), newId = { c })
        assertEquals(listOf(c), plan.download.map { it.id })
    }

    @Test fun aLinkByAccountIdHoldsWhenTheClientIdIsMissing() {
        val plan = UsualRouteMerge.plan(listOf(device(a, accountId = 9)), listOf(account(9, null)))
        assertEquals(mapOf(a to 9), plan.links)
        assertTrue(plan.upload.isEmpty() && plan.download.isEmpty())
    }

    @Test fun datedTripsAreNotUsualRoutes() {
        val plan = UsualRouteMerge.plan(emptyList(), listOf(account(5, c, kind = JourneyKind.DATED)))
        assertTrue(plan.download.isEmpty())
    }

    @Test fun aRouteDeletedOnThePhoneIsNotDownloadedAgain() {
        val plan = UsualRouteMerge.plan(emptyList(), listOf(account(8, c)), pendingDeletes = listOf(8))
        assertTrue(plan.download.isEmpty())
    }

    @Test fun neitherSideGoesPastTen() {
        val ids = (1..10).map { "00000000-0000-0000-0000-0000000001%02d".format(it) }
        val phone = ids.map { device(it) }
        val accountFull = (1..10).map { account(100 + it, "00000000-0000-0000-0000-0000000002%02d".format(it)) }
        val plan = UsualRouteMerge.plan(phone, accountFull)
        assertTrue(plan.upload.isEmpty())
        assertTrue(plan.download.isEmpty())
        assertEquals(10, plan.notUploaded)
        assertEquals(10, plan.notDownloaded)
    }

    @Test fun uploadsFillOnlyTheAccountsRoom() {
        val phone = (1..4).map { device("00000000-0000-0000-0000-0000000001%02d".format(it)) }
        val account = (1..8).map { account(100 + it, "00000000-0000-0000-0000-0000000002%02d".format(it)) }
        val plan = UsualRouteMerge.plan(phone, account)
        assertEquals(2, plan.upload.size)
        assertEquals(2, plan.notUploaded)
        // The phone has room for 6 of the account's 8.
        assertEquals(6, plan.download.size)
        assertEquals(2, plan.notDownloaded)
    }
}
