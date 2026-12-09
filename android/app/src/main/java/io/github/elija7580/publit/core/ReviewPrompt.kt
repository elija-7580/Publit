// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.core

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.runtime.mutableStateOf
import io.github.elija7580.publit.data.Itinerary
import java.time.Duration
import java.time.Instant

/**
 * When to ask for a rating (as iOS `ReviewPrompt`): a live trip that ended at the destination at most
 * five minutes late counts as a success. From the third on, at most once per app version and every
 * 120 days. Only counters on the device. There are no Google libraries in the app, so the ask is a
 * small dialog of our own that opens the Play Store page, and only for installs from Google Play
 * (GitHub and F-Droid installs are never asked).
 */
object ReviewPrompt {
    const val ARRIVALS_BEFORE_ASKING = 3
    const val MAX_DELAY_MINUTES = 5L
    const val DAYS_BETWEEN_ASKS = 120L
    private const val PREFS = "review"
    private const val PLAY = "com.android.vending"
    const val PLAY_PAGE = "https://play.google.com/store/apps/details?id=io.github.elija7580.publit"

    /** Set when the dialog should show; the app's root shows it, so it survives the trip screen closing. */
    val pending = mutableStateOf(false)

    fun arrivalDelayMinutes(itinerary: Itinerary): Long {
        val last = itinerary.legs.lastOrNull() ?: return 0
        return Math.round(Duration.between(last.scheduledEnd, last.endTime).seconds / 60.0)
    }

    fun shouldAsk(arrivals: Int, lastAsked: Instant?, lastVersion: String?, version: String, now: Instant): Boolean {
        if (arrivals < ARRIVALS_BEFORE_ASKING) return false
        if (lastVersion == version) return false
        if (lastAsked != null && Duration.between(lastAsked, now).toDays() < DAYS_BETWEEN_ASKS) return false
        return true
    }

    /** Counts a trip that reached its destination (once per trip) and sets [pending] when now is the moment to ask. */
    fun recordArrival(ctx: Context, itinerary: Itinerary, tripId: String, now: Instant = Instant.now()) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        // Each trip counts once: the effect also runs when the screen is composed again (rotation,
        // reopening) or when live times make "arrived" flip.
        if (prefs.getString("lastTrip", null) == tripId) return
        prefs.edit().putString("lastTrip", tripId).apply()
        if (arrivalDelayMinutes(itinerary) > MAX_DELAY_MINUTES) return
        val count = prefs.getInt("goodArrivals", 0) + 1
        prefs.edit().putInt("goodArrivals", count).apply()
        if (!fromPlay(ctx)) return
        val version = appVersion(ctx)
        val last = prefs.getLong("askedAt", 0L).takeIf { it > 0 }?.let { Instant.ofEpochMilli(it) }
        if (!shouldAsk(count, last, prefs.getString("askedVersion", null), version, now)) return
        prefs.edit().putLong("askedAt", now.toEpochMilli()).putString("askedVersion", version).apply()
        pending.value = true
    }

    /** The Play Store page: the store app when there is one, else the web page. */
    fun openStore(ctx: Context) {
        val market = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=${ctx.packageName.removeSuffix(".debug")}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { ctx.startActivity(market) }.onFailure {
            runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(PLAY_PAGE)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        }
    }

    private fun fromPlay(ctx: Context): Boolean = runCatching {
        val installer = if (Build.VERSION.SDK_INT >= 30) ctx.packageManager.getInstallSourceInfo(ctx.packageName).installingPackageName
        else @Suppress("DEPRECATION") ctx.packageManager.getInstallerPackageName(ctx.packageName)
        installer == PLAY
    }.getOrDefault(false)

    private fun appVersion(ctx: Context): String = runCatching {
        ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName
    }.getOrNull() ?: "0"
}
