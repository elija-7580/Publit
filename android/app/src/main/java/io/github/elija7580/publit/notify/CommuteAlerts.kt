// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.notify

import android.content.Context
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Commute
import io.github.elija7580.publit.data.CommuteSchedule
import io.github.elija7580.publit.data.CommuteSnapshot
import io.github.elija7580.publit.data.CommuteWatch
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SavedConnection
import java.time.Instant

/**
 * Smart Commute (#444) notifications (iOS `CommuteMonitor`): from 18 hours before a commute's arrival time (the evening
 * before) Publit plans its connection once and sets "Leave at …" ten minutes before leaving; within the last two hours it
 * looks again (at most every two minutes: when the app opens and with the line-alert alarm, about every 15 minutes while
 * there are commutes) and tells when the first ride is late or cancelled, with a better connection when there is one.
 * The plan is kept for the card on Nearby even with notifications off.
 */
object CommuteAlerts {
    fun key(connectionId: String) = "commute|$connectionId"

    fun watched(ctx: Context): List<Pair<SavedConnection, Commute>> {
        val app = ctx.applicationContext as? PublitApplication ?: return emptyList()
        val commutes = app.commutes.commutes()
        return app.favorites.state.value.connections.mapNotNull { c ->
            commutes[c.id]?.takeIf { it.weekdays.isNotEmpty() }?.let { c to it }
        }
    }

    suspend fun check(ctx: Context, now: Instant = Instant.now()): Int {
        val app = ctx.applicationContext as? PublitApplication ?: return 0
        val list = watched(ctx)
        if (list.isEmpty()) return 0
        val allowed = TripNotifications.allowed(ctx)
        var posted = 0
        for ((connection, commute) in list) {
            val target = CommuteSchedule.upcoming(commute, now) ?: continue
            val old = app.commutes.snapshots()[connection.id]
            if (!CommuteSchedule.needsSearch(old, target, now)) continue
            val routes = runCatching { app.client.plan(connection.from, connection.to, target, arriveBy = !commute.departs).itineraries }.getOrNull()
            if (routes.isNullOrEmpty()) continue
            val out = CommuteWatch.decide(old, routes, target, now, commute)
            app.commutes.saveSnapshot(connection.id, out.snapshot?.copy(checked = now))
            val route = out.route?.let { id -> routes.firstOrNull { it.id == id } }
            if (!commute.alerts || !allowed) continue
            val notice = out.notice ?: continue
            post(ctx, notice, connection, old, route, now)
            posted++
        }
        return posted
    }

    private fun post(ctx: Context, notice: CommuteWatch.Notice, c: SavedConnection, old: CommuteSnapshot?, route: Itinerary?, now: Instant) {
        when (notice) {
            is CommuteWatch.Notice.Leave -> {
                route ?: return
                scheduleLeave(ctx, c, route, now, atOnce = true)
                return
            }
            is CommuteWatch.Notice.Late -> TripNotifications.postCommuteNow(ctx, key(c.id) + "|news",
                L10n.f("%@ is %lld min late", old?.line.orEmpty(), notice.minutes), route?.let(::insteadText).orEmpty(), link(c))
            is CommuteWatch.Notice.Cancelled -> TripNotifications.postCommuteNow(ctx, key(c.id) + "|news",
                L10n.f("%@ at %@ is cancelled", old?.line.orEmpty(), old?.let { Fmt.time(it.scheduledDeparture) }.orEmpty()),
                route?.let(::insteadText) ?: L10n.t("No other connection arrives in time."), link(c))
        }
        // The pending "Leave at …" was for the old ride: gone, unless a new connection takes its place.
        cancel(ctx, c.id)
        // "Leave at …" follows the connection to take now.
        if (route != null) scheduleLeave(ctx, c, route, now, atOnce = false)
    }

    private fun scheduleLeave(ctx: Context, c: SavedConnection, route: Itinerary, now: Instant, atOnce: Boolean) {
        val fire = route.startTime.minusSeconds(CommuteSchedule.LEAVE_LEAD_SECONDS)
        if (!atOnce && fire <= now) return
        val title = L10n.f("Leave at %@ for %@", Fmt.time(route.startTime, route.legs.firstOrNull()?.from?.tz), c.toName)
        TripNotifications.scheduleCommute(ctx, key(c.id), maxOf(fire, now.plusSeconds(5)), title, rideText(route), link(c))
    }

    /** Tapping opens the commute's connections from now (like a change at risk). */
    fun link(c: SavedConnection): String = android.net.Uri.Builder().scheme("publit").authority("alternatives")
        .appendQueryParameter("fn", c.fromName).appendQueryParameter("flat", c.fromLat.toString()).appendQueryParameter("flon", c.fromLon.toString())
        .appendQueryParameter("tn", c.toName).appendQueryParameter("tlat", c.toLat.toString()).appendQueryParameter("tlon", c.toLon.toString())
        .build().toString()

    fun rideText(route: Itinerary): String {
        val ride = route.transitLegs.firstOrNull() ?: return L10n.f("Arrive at %@", Fmt.time(route.endTime, route.legs.lastOrNull()?.to?.tz))
        return L10n.f("%@ at %@ from %@, arrive %@.", ride.lineName, Fmt.time(ride.startTime, ride.from.tz), ride.from.name,
            Fmt.time(route.endTime, route.legs.lastOrNull()?.to?.tz))
    }

    fun insteadText(route: Itinerary): String =
        L10n.f("Leave at %@: %@", Fmt.time(route.startTime, route.legs.firstOrNull()?.from?.tz), rideText(route))

    fun cancel(ctx: Context, connectionId: String) = TripNotifications.cancelCommute(ctx, key(connectionId))
}
