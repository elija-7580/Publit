// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.notify

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.data.ChangeWatch
import io.github.elija7580.publit.data.DelayWatch
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.ui.TripSession
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.time.Instant

/**
 * "Your train is N min late" (#509) for saved trips and the started one (iOS `DelayNotifier`): `DelayWatch` decides
 * after each live refresh of a trip, this shows, updates and takes back the notifications. Only when notifications
 * are already allowed (this never asks) and Settings → Notifications → "Delays on your trips" is not off.
 * Saved trips that begin soon are looked at by an inexact alarm of their own. Nothing leaves the device.
 */
object DelayAlerts {
    private const val TOLD = "delayAlertsTold"
    private const val LAST = "delayAlerts.lastCheck"
    private const val REQUEST = 7310
    /** A trip refreshed this recently (its screen is open) is not asked for again. */
    private const val FRESH_SECONDS = 120L
    private val json = Json { ignoreUnknownKeys = true }
    private val serializer = MapSerializer(String.serializer(), DelayWatch.Told.serializer())

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("publit", Context.MODE_PRIVATE)
    private fun manager(ctx: Context) = ctx.getSystemService(NotificationManager::class.java)

    fun threshold(ctx: Context): Int = prefs(ctx).let { p ->
        DelayWatch.threshold(if (p.contains(DelayWatch.KEY)) p.getInt(DelayWatch.KEY, DelayWatch.DEFAULT_MINUTES) else null)
    }

    fun allowed(ctx: Context) = TripNotifications.allowed(ctx) && manager(ctx).areNotificationsEnabled()

    fun setThreshold(ctx: Context, minutes: Int) {
        prefs(ctx).edit().putInt(DelayWatch.KEY, minutes).apply()
        tidy(ctx)
        schedule(ctx)
    }

    // Which trips

    private fun windows(app: PublitApplication): List<DelayWatch.Window> = app.trips.state.value.let { s ->
        s.trips.map { DelayWatch.Window(it.id, it.startTime, it.endTime, endedByHand = it.followLive == false && s.activeId != it.id) }
    }

    /** For the life of the app: trips saved, moved, ended or deleted set the next look and take old messages back. */
    suspend fun observe(app: PublitApplication) {
        app.trips.state.map { s -> s.trips.map { listOf(it.id, it.startTime, it.endTime, it.followLive) } to s.activeId }
            .distinctUntilChanged().collect { runCatching { tidy(app); schedule(app) } }
    }

    /** One alarm for the next look (Android may move it to save battery); none without a trip ahead. */
    fun schedule(ctx: Context, now: Instant = Instant.now()) {
        val app = ctx.applicationContext as? PublitApplication ?: return
        val am = ctx.getSystemService(AlarmManager::class.java)
        val pi = PendingIntent.getBroadcast(ctx, REQUEST, Intent(ctx, DelayAlertReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val last = prefs(ctx).getLong(LAST, 0).takeIf { it > 0 && it <= now.epochSecond }?.let(Instant::ofEpochSecond)
        val at = if (threshold(ctx) > 0 && allowed(ctx)) DelayWatch.nextCheck(windows(app), last, now) else null
        if (at == null) am.cancel(pi) else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.toEpochMilli(), pi)
    }

    /** The alarm: one live refresh for each trip that is due; `TripSession.refresh` then calls `follow`. */
    suspend fun check(ctx: Context, now: Instant = Instant.now()) {
        val app = ctx.applicationContext as? PublitApplication ?: return
        prefs(ctx).edit().putLong(LAST, now.epochSecond).apply()
        // Set before the requests: a failed one (a tunnel) must not end the looks.
        schedule(ctx, now)
        tidy(ctx, now)
        if (threshold(ctx) == 0 || !allowed(ctx)) return
        for (w in DelayWatch.due(windows(app), now)) {
            val trip = app.trips.trip(w.id) ?: continue
            if (trip.refreshedAt?.let { it > now.minusSeconds(FRESH_SECONDS) } == true) {
                // Loaded by someone who may not have told a delay (a followed departure): no new request needed.
                follow(ctx, trip, now)
                continue
            }
            TripSession.refresh(ctx, app.client, app.trips, trip)
        }
    }

    // Messages

    /** After a live refresh of `trip` was stored. Decided and noted in one step: two refreshes at the same time never tell the same delay twice. */
    @Synchronized fun follow(ctx: Context, trip: SavedTrip, now: Instant = Instant.now()) {
        val app = ctx.applicationContext as? PublitApplication ?: return
        if (!allowed(ctx) || windows(app).none { it.id == trip.id && it.isOn(now) }) return
        val changes = SmartRouting.changes(trip.itinerary, now)
        // Change alerts and other ways are only looked for on a trip that is followed.
        val followed = trip.followLive == true || app.trips.state.value.activeId == trip.id
        val snapshots = app.commutes.snapshots()
        val commutes = CommuteAlerts.watched(ctx).filter { it.second.alerts }.mapNotNull { snapshots[it.first.id] }
        val taken = DelayWatch.taken(trip.itinerary, changes, followed && SmartRouting.isEnabled && ChangeWatch.isEnabled,
            RerouteStore.suggestions.value[trip.id]?.reason, commutes, now)
        val out = DelayWatch.decide(trip.id, trip.itinerary, threshold(ctx), told(ctx), taken, DelayWatch.throughRuns(changes), now)
        remember(ctx, out.memory)
        show(ctx, out.actions, trip, now)
    }

    /** Takes back what is shown about trips that were deleted, are over or were ended. */
    @Synchronized fun tidy(ctx: Context, now: Instant = Instant.now()) {
        val app = ctx.applicationContext as? PublitApplication ?: return
        val old = told(ctx)
        if (old.isEmpty()) return
        val keep = if (threshold(ctx) > 0) windows(app).filter { it.isOn(now) }.map { it.id }.toSet() else emptySet()
        val out = DelayWatch.forget(keep, old)
        if (out.memory == old) return
        remember(ctx, out.memory)
        show(ctx, out.actions, null, now)
    }

    private fun show(ctx: Context, actions: List<DelayWatch.Action>, trip: SavedTrip?, now: Instant) {
        val nm = manager(ctx)
        for (a in actions) when (a) {
            is DelayWatch.Action.Remove -> nm.cancel(a.key.hashCode())
            is DelayWatch.Action.Alert -> post(ctx, a.key, a.notice, trip, quiet = false, now)
            // Swiped away: it stays away until there is news.
            is DelayWatch.Action.Update -> if (nm.activeNotifications.any { it.id == a.key.hashCode() }) post(ctx, a.key, a.notice, trip, quiet = true, now)
        }
    }

    private fun post(ctx: Context, key: String, notice: DelayWatch.Notice, trip: SavedTrip?, quiet: Boolean, now: Instant) {
        val leg = trip?.itinerary?.transitLegs?.firstOrNull { DelayWatch.key(trip.id, it) == key } ?: return
        val n = TripNotifications.builder(ctx, "reminders", DelayWatch.title(notice, leg), DelayWatch.body(notice, leg), trip.id)
            .setOnlyAlertOnce(quiet)
            // Gone with the trip, also when no look comes after its end.
            .setTimeoutAfter(maxOf(1_000L, trip.endTime.toEpochMilli() - now.toEpochMilli()))
            .build()
        runCatching { manager(ctx).notify(key.hashCode(), n) }
    }

    // State

    private fun told(ctx: Context): Map<String, DelayWatch.Told> =
        prefs(ctx).getString(TOLD, null)?.let { runCatching { json.decodeFromString(serializer, it) }.getOrNull() }.orEmpty()

    private fun remember(ctx: Context, memory: Map<String, DelayWatch.Told>) =
        prefs(ctx).edit().putString(TOLD, json.encodeToString(serializer, memory)).apply()
}

class DelayAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val done = goAsync()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        // A failure in the check must not take the app down.
        val check = scope.launch { try { DelayAlerts.check(context) } catch (_: Exception) {} }
        // The broadcast is handed back in time, the check itself runs on to its end (like `LineAlertReceiver`).
        scope.launch { try { withTimeoutOrNull(8_000) { check.join() } } finally { done.finish() } }
    }
}
