// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import io.github.elija7580.publit.sherlane.TravellerType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate

class TravellerRulesTest {
    private val today = LocalDate.of(2026, 12, 8)

    @Test fun childNeedsBirthDate() {
        assertEquals(listOf(TravellerRules.Problem.BIRTH_DATE_REQUIRED),
            TravellerRules.problems("Ana", "Kovač", TravellerType.Child, null, today))
    }

    @Test fun infantNeedsBirthDate() {
        assertEquals(listOf(TravellerRules.Problem.BIRTH_DATE_REQUIRED),
            TravellerRules.problems("Ana", "Kovač", TravellerType.Infant, null, today))
    }

    @Test fun adultNeedsNoBirthDate() {
        assertTrue(TravellerRules.problems("Ana", "Kovač", TravellerType.Adult, null, today).isEmpty())
        assertTrue(TravellerRules.problems("Ana", "Kovač", TravellerType.Senior, null, today).isEmpty())
        assertTrue(TravellerRules.problems("Ana", "Kovač", TravellerType.Youth, null, today).isEmpty())
    }

    @Test fun birthDateNeverInTheFuture() {
        assertEquals(listOf(TravellerRules.Problem.BIRTH_DATE_IN_FUTURE),
            TravellerRules.problems("Ana", "Kovač", TravellerType.Adult, LocalDate.of(2026, 12, 9), today))
    }

    @Test fun todayIsAllowed() {
        assertTrue(TravellerRules.problems("Ana", "Kovač", TravellerType.Child, today, today).isEmpty())
    }

    @Test fun namesAreOneToHundredCharactersAfterTrimming() {
        assertFalse(TravellerRules.nameOk(""))
        assertFalse(TravellerRules.nameOk("   "))
        assertTrue(TravellerRules.nameOk(" a "))
        assertTrue(TravellerRules.nameOk("x".repeat(100)))
        assertFalse(TravellerRules.nameOk("x".repeat(101)))
        assertTrue(TravellerRules.nameOk("  " + "x".repeat(100) + "  "))
    }

    @Test fun eitherNameBreaksTheNameRule() {
        assertEquals(listOf(TravellerRules.Problem.NAME), TravellerRules.problems("", "Kovač", TravellerType.Adult, null, today))
        assertEquals(listOf(TravellerRules.Problem.NAME), TravellerRules.problems("Ana", "x".repeat(101), TravellerType.Adult, null, today))
    }

    @Test fun atMostNineTravellers() {
        assertTrue(TravellerRules.canAdd(8))
        assertFalse(TravellerRules.canAdd(9))
        assertEquals(9, TravellerRules.MAX_TRAVELLERS)
    }

    @Test fun onlyChildAndInfantNeedADate() {
        assertTrue(TravellerRules.needsBirthDate(TravellerType.Child))
        assertTrue(TravellerRules.needsBirthDate(TravellerType.Infant))
        assertFalse(TravellerRules.needsBirthDate(TravellerType.Adult))
        assertFalse(TravellerRules.needsBirthDate(TravellerType.Senior))
        assertFalse(TravellerRules.needsBirthDate(TravellerType.Youth))
    }
}
