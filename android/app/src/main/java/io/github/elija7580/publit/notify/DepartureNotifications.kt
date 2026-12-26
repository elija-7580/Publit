// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.notify

import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.data.DepartureFollow
import io.github.elija7580.publit.data.SavedTrip
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Instant

/** A board departure (#458) has a notification tag and an alarm of its own. No navigation service,
 * watch session, get-off or leave alarm is started by following it. */
object DepartureNotifications {
    const val TICK = "io.github.elija7580.publit.DEPARTURE_TICK"
    const val STOP = "io.github.elija7580.publit.DEPARTURE_STOP"

    fun enabled(ctx: Context): Boolean {
        if (!TripNotifications.allowed(ctx)) return false
        val manager = ctx.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < 26 ||
            manager.getNotificationChannel(TripNotifications.LIVE)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun intent(ctx: Context, action: String, id: String) = Intent(ctx, ReminderReceiver::class.java)
        .setAction(action).setData(Uri.Builder().scheme("publit").authority("departure").appendPath(id).build())

    fun stopIntent(ctx: Context, id: String): PendingIntent = PendingIntent.getBroadcast(ctx, 0,
        intent(ctx, STOP, id), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun cancel(ctx: Context, id: String) {
        ctx.getSystemService(NotificationManager::class.java).cancel(id, TripNotifications.LIVE_ID)
        val tick = PendingIntent.getBroadcast(ctx, id.hashCode(), intent(ctx, TICK, id),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
        if (tick != null) ctx.getSystemService(AlarmManager::class.java).cancel(tick)
    }

    /** Restore on process start, and remove immediately on delete, unfollow or start as active trip. */
    suspend fun observe(app: PublitApplication) {
        var previous = emptyMap<String, SavedTrip>()
        app.trips.state.map { DepartureFollow.pending(it, Instant.now()).associateBy { t -> t.id } }
            .distinctUntilChanged().collect { current ->
                for (id in previous.keys - current.keys) cancel(app, id)
                for ((id, trip) in current) if (previous[id] != trip) present(app, id)
                previous = current
            }
    }

    private fun current(app: PublitApplication, id: String, now: Instant) =
        DepartureFollow.pending(app.trips.state.value, now).firstOrNull { it.id == id }

    /** Re-check ownership after a network request or an alarm delivered late. */
    @Synchronized private fun present(app: PublitApplication, id: String) {
        val now = Instant.now()
        val trip = current(app, id, now)
        if (trip == null || !enabled(app)) return cancel(app, id)
        TripNotifications.alarm(app, id, DepartureFollow.nextTick(trip, now), intent(app, TICK, id))
        if (DepartureFollow.startsLater(trip, now)) {
            app.getSystemService(NotificationManager::class.java).cancel(id, TripNotifications.LIVE_ID)
        } else TripNotifications.showLive(app, trip, now, departure = true)
    }

    fun stop(app: PublitApplication, id: String) {
        app.trips.stopFollowing(id)
        cancel(app, id)
    }

    /** The phone may be locked with no trip running. Fetch only /trip, never a new route.
     * On timeout/offline continue counting down from the saved timetable. */
    suspend fun tick(app: PublitApplication, id: String) {
        val now = Instant.now()
        val trip = current(app, id, now) ?: return cancel(app, id)
        present(app, id)
        if (!enabled(app) || DepartureFollow.startsLater(trip, now) || trip.endTime <= now ||
            trip.refreshedAt?.isAfter(now.minusSeconds(30)) == true) return
        val fresh = try {
            withTimeoutOrNull(6_000) { app.client.refresh(trip.itinerary.id) }
        } catch (e: CancellationException) { throw e } catch (_: Exception) { null } ?: return
        synchronized(app.trips) {
            if (current(app, id, Instant.now()) != trip) return
            app.trips.updateIfCurrent(id, trip.itinerary.id, fresh)
        }
        TripChangeAlert.follow(app, id, trip.itinerary, fresh)
        TripNotifications.followLeave(app, trip, trip.copy(itinerary = fresh))
        TripNotifications.followGetOff(app, trip.itinerary, fresh, id)
        present(app, id)
    }
}
