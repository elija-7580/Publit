// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.core

import android.content.Context
import java.time.Duration
import java.time.Instant

/**
 * When to show the quiet "Support Publit" card in Saved (as iOS `SupportNudge`): only after Publit has
 * helped for a while. From the tenth live trip that reached its destination, never during a trip and
 * never as a pop-up; put away, it stays away for half a year. Only counters on the device. The app has
 * no purchases (no Google libraries), so the card opens publit.eu.
 */
object SupportNudge {
    const val ARRIVALS_BEFORE_SHOWING = 10
    const val DAYS_AFTER_DISMISSAL = 180L
    const val PAGE = "https://publit.eu/unterstuetzen/"
    private const val PREFS = "supportNudge"

    /**
     * Off until the owner decides (review of #415, 11.12.2026): Google Play has rejected apps that ask for
     * donations with a link to a payment page outside Play (payments policy). The counters keep running,
     * so the card can appear the moment this is switched on.
     */
    const val ENABLED = false

    fun shouldShow(arrivals: Int, dismissedAt: Instant?, now: Instant): Boolean {
        if (arrivals < ARRIVALS_BEFORE_SHOWING) return false
        if (dismissedAt != null && Duration.between(dismissedAt, now).toDays() < DAYS_AFTER_DISMISSAL) return false
        return true
    }

    fun shouldShow(ctx: Context, now: Instant = Instant.now()): Boolean {
        if (!ENABLED) return false
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val dismissed = prefs.getLong("dismissedAt", 0L).takeIf { it > 0 }?.let { Instant.ofEpochMilli(it) }
        return shouldShow(prefs.getInt("arrivals", 0), dismissed, now)
    }

    /** Counts a trip that reached its destination, each trip once (the effect runs again on rotation or reopening). */
    fun recordArrival(ctx: Context, tripId: String) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getString("lastTrip", null) == tripId) return
        prefs.edit().putString("lastTrip", tripId).putInt("arrivals", prefs.getInt("arrivals", 0) + 1).apply()
    }

    fun dismiss(ctx: Context, now: Instant = Instant.now()) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putLong("dismissedAt", now.toEpochMilli()).apply()
    }
}
