// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.tickets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class WalletRulesTest {
    private val now = Instant.parse("2026-12-08T10:00:00Z")

    private fun pass(
        title: String,
        symbol: TicketPass.Symbol = TicketPass.Symbol.TICKET,
        from: Instant? = null,
        until: Instant? = null,
        added: Instant = now,
        operator: String? = null,
        archived: Boolean = false,
    ) = TicketPass(title = title, symbol = symbol, validFrom = from, validUntil = until, createdAt = added,
        operatorName = operator, archivedAt = if (archived) now else null)

    @Test
    fun searchUsesTheArchiveRuleAndIgnoresCaseAndAccents() {
        val passes = listOf(pass("Zagreb Split", operator = "Flixbus"), pass("Čakovec"), pass("Vienna"))
        assertEquals(listOf("Zagreb Split"), WalletRules.filtered(passes, "split flix", null, now).map { it.title })
        assertEquals(listOf("Čakovec"), WalletRules.filtered(passes, "cakovec", null, now).map { it.title })
        assertEquals(3, WalletRules.filtered(passes, "  ", null, now).size)
    }

    @Test
    fun theKindKeepsOnlyThatSymbol() {
        val passes = listOf(pass("Bus ticket", TicketPass.Symbol.BUS), pass("Train ticket", TicketPass.Symbol.TRAIN))
        assertEquals(listOf("Bus ticket"), WalletRules.filtered(passes, "", TicketPass.Symbol.BUS, now).map { it.title })
    }

    @Test
    fun archivedTicketsAreNotInTheWallet() {
        val passes = listOf(pass("Old", archived = true), pass("Current"))
        assertEquals(listOf("Current"), WalletRules.filtered(passes, "", null, now).map { it.title })
    }

    @Test
    fun theKindsAreOnlyTheSymbolsOnTheWalletInTheirOrder() {
        val passes = listOf(pass("b", TicketPass.Symbol.BUS), pass("t", TicketPass.Symbol.TRAIN), pass("x", TicketPass.Symbol.BUS, archived = true))
        assertEquals(listOf(TicketPass.Symbol.TRAIN, TicketPass.Symbol.BUS), WalletRules.kinds(passes, now))
    }

    @Test
    fun validFromPutsUndatedTicketsLast() {
        val undated = pass("undated")
        val later = pass("later", from = now.plusSeconds(7200))
        val earlier = pass("earlier", from = now.plusSeconds(600))
        assertEquals(listOf("earlier", "later", "undated"),
            WalletRules.sorted(listOf(undated, later, earlier), WalletSort.VALID_FROM).map { it.title })
    }

    @Test
    fun dateAddedShowsTheNewestFirst() {
        val old = pass("old", added = now.minusSeconds(86_400))
        val new = pass("new", added = now)
        assertEquals(listOf("new", "old"), WalletRules.sorted(listOf(old, new), WalletSort.DATE_ADDED).map { it.title })
    }

    @Test
    fun nameIsSortedWithoutCase() {
        val passes = listOf(pass("beta"), pass("Alpha"), pass("gamma"))
        assertEquals(listOf("Alpha", "beta", "gamma"), WalletRules.sorted(passes, WalletSort.NAME).map { it.title })
    }

    @Test
    fun aSearchThatMatchesNothingGivesNoGroups() {
        val passes = listOf(pass("Zagreb Split", from = now.minusSeconds(3600), until = now.plusSeconds(3600)))
        assertTrue(WalletRules.groups(passes, "wien", null, WalletSort.VALID_FROM, now).isEmpty())
        assertEquals(1, WalletRules.groups(passes, "split", null, WalletSort.VALID_FROM, now).size)
    }

    @Test
    fun theDefaultViewIsNotFilteredAndAKindOrOtherOrderIs() {
        assertFalse(WalletView().isFiltered)
        assertTrue(WalletView(kind = TicketPass.Symbol.BUS).isFiltered)
        assertTrue(WalletView(sort = WalletSort.NAME).isFiltered)
    }
}
