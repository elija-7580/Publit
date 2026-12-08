// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.profile

import io.github.elija7580.publit.sherlane.TravellerType
import java.time.LocalDate

/**
 * The saved-traveller form's rules, the server's own (names 1 to 100 characters after trimming, a birth date for a child
 * or an infant, never in the future, at most nine travellers). Pure, so the screen and the tests share them.
 */
object TravellerRules {
    const val NAME_MAX = 100
    const val MAX_TRAVELLERS = 9

    enum class Problem { NAME, BIRTH_DATE_REQUIRED, BIRTH_DATE_IN_FUTURE }

    fun nameOk(name: String): Boolean = name.trim().length in 1..NAME_MAX

    fun needsBirthDate(type: TravellerType): Boolean = type == TravellerType.Child || type == TravellerType.Infant

    /** Every rule the form breaks, empty when the traveller can be saved. [today] is the rider's date. */
    fun problems(givenName: String, familyName: String, type: TravellerType, bornOn: LocalDate?, today: LocalDate): List<Problem> =
        buildList {
            if (!nameOk(givenName) || !nameOk(familyName)) add(Problem.NAME)
            if (bornOn == null && needsBirthDate(type)) add(Problem.BIRTH_DATE_REQUIRED)
            if (bornOn != null && bornOn.isAfter(today)) add(Problem.BIRTH_DATE_IN_FUTURE)
        }

    /** A new traveller can be added while the account has fewer than [MAX_TRAVELLERS]. */
    fun canAdd(count: Int): Boolean = count < MAX_TRAVELLERS
}
