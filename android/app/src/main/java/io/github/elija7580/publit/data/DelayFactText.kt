// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n

/**
 * The lines a planned transit leg shows from its delay facts. Each line names its source (the recorded runs). Pure apart
 * from the translation lookup: no chance and no percentage is ever written here.
 */
object DelayFactText {
    /**
     * The lines for one leg. [fact] is the leg's fact, or null when the answer has none for it. Nothing is shown when the
     * server gave no fact and its read did not say "no data"; with no data the leg says "Not enough history yet".
     */
    fun lines(badge: String?, fact: LegDelayFact?): List<String> {
        val out = ArrayList<String>()
        if (fact != null) {
            val word = when (fact.delay) {
                "Late" -> L10n.t("late")
                "Early" -> L10n.t("early")
                else -> null
            }
            val runs = fact.observations
            if (word != null && runs != null && runs > 0) {
                val low = fact.minutesLow
                val high = fact.minutesHigh
                out += if (low != null && high != null) {
                    L10n.f("Usually %@ min %@ at the boarding stop, from %lld recorded runs", "$low–$high", word, runs)
                } else {
                    L10n.f("Usually %@ at the boarding stop, from %lld recorded runs", word, runs)
                }
            }
            fact.notRunOneIn?.let { out += L10n.f("About one run in %lld was not seen in the live data", it.toLong()) }
            fact.cancelledOneIn?.let { out += L10n.f("About one run in %lld was cancelled, from the recorded history", it.toLong()) }
        }
        if (out.isEmpty() && badge == "NoData") out += L10n.t("Not enough history yet")
        return out
    }
}
