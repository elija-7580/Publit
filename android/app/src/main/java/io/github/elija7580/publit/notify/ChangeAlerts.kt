package io.github.elija7580.publit.notify

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.location.Location
import android.net.Uri
import io.github.elija7580.publit.MainActivity
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ChangeWatch
import io.github.elija7580.publit.data.DelayHistory
import io.github.elija7580.publit.data.DelayHistoryStore
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.PlanBudget
import io.github.elija7580.publit.data.PlatformWord
import io.github.elija7580.publit.data.Reroute
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.TripChanges
import io.github.elija7580.publit.data.TripLearning
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import java.time.Instant

/** Local notices for a newly announced platform or cancellation, even on a trip without a transfer. */
object TripChangeAlert {
    fun follow(ctx: Context, tripId: String, old: Itinerary, new: Itinerary) {
        val changes = TripChanges.between(old, new)
        if (changes.isEmpty() || !TripNotifications.allowed(ctx)) return
        for (c in changes) {
            val title: String
            val body: String
            val key: String
            when (c) {
                is TripChanges.Change.Platform -> {
                    val mode = new.legs[c.legIndex].mode
                    title = PlatformWord.fit(L10n.t("Platform changed"), mode)
                    body = PlatformWord.f(mode, "%@ now leaves from platform %@ (instead of %@).", c.line, c.change.now, c.change.scheduled)
                    key = "change|$tripId|${c.legIndex}|pl|${c.change.now}"
                }
                is TripChanges.Change.Cancelled -> {
                    title = L10n.t("Connection cancelled")
                    body = L10n.f("%@ from %@ does not run.", c.line, c.stop)
                    key = "change|$tripId|${c.legIndex}|x"
                }
            }
            runCatching {
                val n = TripNotifications.builder(ctx, "reminders", title, body, tripId).build()
                ctx.getSystemService(NotificationManager::class.java).notify(key.hashCode(), n)
            }
        }
    }
}

/**
 * "Your connection at … is unlikely" (port of iOS `ChangeRiskNotifier`): when a change of a started or
 * followed trip drops below "likely" or its connection is cancelled. Tapping opens routes from the change
 * stop (still on the feeder) or from here, to the destination, leaving now. On the device only.
 */
object ChangeRiskNotifier {
    /** `skip`: changes that already got a concrete offer of another way (#446, `RerouteNotifier`). */
    fun follow(ctx: Context, trip: SavedTrip, here: LatLon? = null, speed: Double? = null, now: Instant = Instant.now(), skip: Set<String> = emptySet()) {
        if (!SmartRouting.isEnabled || !ChangeWatch.isEnabled) return
        for (c in ChangeWatch.due(changes(trip, here, speed, now), ChangeWatch.warned(), now)) {
            ChangeWatch.markWarned(c)
            if (ChangeWatch.key(c) in skip) continue
            post(ctx, c, trip, here, now)
        }
    }

    /** The trip's changes with live data; on foot with the chance from where the user is. */
    fun changes(trip: SavedTrip, here: LatLon?, speed: Double?, now: Instant): List<SmartRouting.Change> {
        var changes = SmartRouting.changes(trip.itinerary, now)
        if (here != null) {
            val pace = speed ?: SmartRouting.prefs?.getFloat(SmartRouting.MEASURED_SPEED, 0f)?.toDouble()?.takeIf { it > 0.3 } ?: 1.3
            changes = changes.map { c ->
                val table = DelayHistoryStore.table(DelayHistory.country(c.outgoing.routeId))
                ChangeWatch.onFoot(c, here, now, pace, table)?.let { p -> c.copy(chance = minOf(c.chance, p), onFoot = p < ChangeWatch.THRESHOLD) } ?: c
            }
        }
        return changes
    }

    private fun post(ctx: Context, c: SmartRouting.Change, trip: SavedTrip, here: LatLon?, now: Instant) {
        if (!TripNotifications.allowed(ctx)) return
        val end = trip.itinerary.legs.lastOrNull()?.to ?: return
        val link = Uri.Builder().scheme("publit").authority("alternatives")
            .appendQueryParameter("tn", trip.toName).appendQueryParameter("tlat", end.lat.toString()).appendQueryParameter("tlon", end.lon.toString())
        val fromHere = here != null && now >= c.incoming.endTime.minusSeconds(60)
        if (!fromHere) {
            val s = c.incoming.to
            link.appendQueryParameter("fn", s.name).appendQueryParameter("flat", s.lat.toString()).appendQueryParameter("flon", s.lon.toString())
        }
        val open = Intent(Intent.ACTION_VIEW, link.build(), ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val key = ChangeWatch.key(c)
        val tap = PendingIntent.getActivity(ctx, key.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = TripNotifications.builder(ctx, "reminders", L10n.t("Change at risk"), ChangeWatch.message(c), trip.id).setContentIntent(tap).build()
        runCatching { ctx.getSystemService(NotificationManager::class.java).notify(("changerisk|$key").hashCode(), n) }
    }
}

/** Offers of another way for running trips (#446), while the app runs: the live trip shows the current one. */
object RerouteStore {
    private val shown = kotlinx.coroutines.flow.MutableStateFlow<Map<String, Reroute.Suggestion>>(emptyMap())
    val suggestions: kotlinx.coroutines.flow.StateFlow<Map<String, Reroute.Suggestion>> = shown

    /** The offer for a trip while its first ride can still be caught. */
    fun current(map: Map<String, Reroute.Suggestion>, tripId: String, now: Instant = Instant.now()): Reroute.Suggestion? =
        map[tripId]?.takeIf { s -> s.option.firstDeparture?.let { it > now } == true }

    fun set(s: Reroute.Suggestion) { shown.value = shown.value + (s.tripId to s) }

    /** "Keep my trip": gone, and quiet for a while (`Reroute.shouldOffer`). */
    fun dismiss(tripId: String, now: Instant = Instant.now()) {
        Reroute.memory(tripId)?.let { m -> Reroute.remember(tripId, m.copy(dismissedAt = now.epochSecond)) }
        forget(tripId)
    }

    fun forget(tripId: String) { shown.value = shown.value - tripId }
}

/**
 * Looks for another way when the rest of a running trip goes wrong (port of iOS `RerouteNotifier`, #446) and tells
 * with the way, its arrival and the reason: on the live trip and as a notification (when allowed). Runs with every
 * live refresh before `ChangeRiskNotifier.follow`, which leaves out its general warning for a change with an offer.
 */
object RerouteNotifier {
    private val lastSearch = HashMap<String, Long>()

    /** Returns the change keys (`ChangeWatch.key`) that got an offer. */
    suspend fun follow(ctx: Context, client: io.github.elija7580.publit.data.TransitousClient, trip: SavedTrip,
                       here: LatLon? = null, now: Instant = Instant.now()): Set<String> {
        if (!SmartRouting.isEnabled || !Reroute.isEnabled) return emptySet()
        val itin = trip.itinerary
        val dest = itin.legs.lastOrNull()?.to ?: return emptySet()
        val found = Reroute.reason(itin, ChangeRiskNotifier.changes(trip, here, null, now), now)
        if (found == null) { RerouteStore.forget(trip.id); return emptySet() }
        val (reason, change) = found
        val handled = change?.let { setOf(ChangeWatch.key(it)) } ?: emptySet()
        synchronized(lastSearch) {
            val last = lastSearch[trip.id]
            if (last != null && now.epochSecond - last < Reroute.SEARCH_EVERY) return emptySet()
            lastSearch[trip.id] = now.epochSecond
        }
        val origins = Reroute.origins(itin, change, here, now)
        if (origins.isEmpty()) return emptySet()
        val results = search(origins) { o ->
            client.plan(o.coordinate, dest.coordinate, o.time, false, fromStop = o.stopId, toStop = dest.stopId).itineraries
        }
        val best = Reroute.pick(results, itin, reason, change?.outgoing, now) ?: return emptySet()
        val s = Reroute.Suggestion(trip.id, reason, best.first, best.second, now)
        val memory = Reroute.memory(trip.id)
        val offer = Reroute.shouldOffer(s.option.endTime, s.key, memory, now)
        if (memory?.dismissedAt == null || offer) RerouteStore.set(s)
        if (!offer) return handled
        Reroute.remember(trip.id, Reroute.Memory(s.option.endTime.epochSecond, now.epochSecond, s.key))
        post(ctx, s, change)
        return handled
    }

    /** Background suggestions must leave room for a manual search, even on a live trip. */
    internal suspend fun search(origins: List<Reroute.Origin>, plan: suspend (Reroute.Origin) -> List<Itinerary>) =
        origins.mapNotNull { origin ->
            try {
                origin to PlanBudget.extra { plan(origin) }
            } catch (_: Exception) {
                // A failed request or a dropped extra skips just this stop. Respect cancellation of the trip itself.
                currentCoroutineContext().ensureActive()
                null
            }
        }

    private fun post(ctx: Context, s: Reroute.Suggestion, change: SmartRouting.Change?) {
        if (!TripNotifications.allowed(ctx)) return
        val n = TripNotifications.builder(ctx, "reminders", Reroute.title(s.reason), Reroute.body(s), s.tripId).build()
        // Same id as the general change warning: the offer replaces it.
        val id = change?.let { "changerisk|${ChangeWatch.key(it)}" } ?: "reroute|${s.tripId}"
        runCatching { ctx.getSystemService(NotificationManager::class.java).notify(id.hashCode(), n) }
    }

    fun forget(tripId: String) { synchronized(lastSearch) { lastSearch.remove(tripId) }; RerouteStore.forget(tripId) }
}

/** Location fixes of a started trip → learning (no track kept) and change alerts on foot. */
object TripLearningSession {
    private val recorders = HashMap<String, TripLearning.Recorder>()
    private val lastFollow = HashMap<String, Long>()
    private val lastRefresh = HashMap<String, Long>()

    /** From 2 min before the first ride until 10 min after the last one, when learning is on. */
    fun wantsTracking(trip: SavedTrip?, now: Instant = Instant.now()): Boolean {
        val legs = trip?.itinerary?.transitLegs ?: return false
        if (!TripLearning.isEnabled || !SmartRouting.isEnabled || legs.size < 2) return false
        return legs.first().startTime.minusSeconds(120) <= now && legs.last().endTime.plusSeconds(600) >= now
    }

    @Synchronized fun handle(ctx: Context, fix: Location, trip: SavedTrip, now: Instant = Instant.now()) {
        val here = LatLon(fix.latitude, fix.longitude)
        val app = ctx.applicationContext as? PublitApplication
        if (app != null && now.epochSecond - (lastRefresh[trip.id] ?: 0) > 120) {
            lastRefresh[trip.id] = now.epochSecond
            Thread { runCatching { kotlinx.coroutines.runBlocking { io.github.elija7580.publit.ui.TripSession.refresh(ctx, app.client, app.trips, trip) } } }.start()
        }
        val current = app?.trips?.trip(trip.id) ?: trip
        if (TripLearning.isEnabled) {
            val rec = recorders.getOrPut(trip.id) { TripLearning.Recorder() }
            TripLearning.add(rec.observe(here, if (fix.hasAccuracy()) fix.accuracy.toDouble() else -1.0, now, current.itinerary))
        }
        if (now.epochSecond - (lastFollow[trip.id] ?: 0) > 30) {
            lastFollow[trip.id] = now.epochSecond
            val speed = if (fix.hasSpeed() && fix.speed >= 0.3f) fix.speed.toDouble() else null
            ChangeRiskNotifier.follow(ctx, current, here, speed, now)
        }
    }
}
