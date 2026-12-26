package io.github.elija7580.publit.notify

import android.Manifest
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import io.github.elija7580.publit.PublitApplication
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.GetOffAlert
import io.github.elija7580.publit.data.GetOffWatch
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.RideLead
import io.github.elija7580.publit.data.RideEstimate
import io.github.elija7580.publit.location.RideMotion
import kotlinx.coroutines.flow.MutableStateFlow
import io.github.elija7580.publit.data.TripGuide
import io.github.elija7580.publit.data.TripProgress
import java.time.Instant

/**
 * The get-off alert from where the phone is on board (GetOffAlerts on iOS #69): while a started trip rides a
 * vehicle, each fix is laid onto the line; at the chosen milestone ("one stop before" …) a notification goes
 * out at once and replaces the time-based reminder of that ride. One alert per ride, whichever comes first.
 * Everything happens on the phone; nothing about the position leaves it.
 */
object GetOffAlerts {
    /** Fixes less accurate than this are ignored (inside a station, in a tunnel). */
    const val MAX_ACCURACY = 100f
    private const val PREFS = "publit.reminders"
    private const val DELIVERED = "getOffDelivered"

    fun alert(ctx: Context) = GetOffAlert.current(ctx.getSharedPreferences("publit", Context.MODE_PRIVATE))

    /** The ride on now (or about to board, or just left): the one the alert is for. */
    fun rideNow(trip: SavedTrip, now: Instant, before: Long = 120): Leg? =
        trip.itinerary.transitLegs.firstOrNull { it.startTime.minusSeconds(before) <= now && it.endTime.plusSeconds(600) >= now }

    /**
     * Location is needed while a started trip still has a ride ahead, and only when the alert uses location.
     * (iOS switches it on per ride; Android may not start location in the background, so it runs from the start.)
     */
    fun wantsTracking(trip: SavedTrip?, alert: GetOffAlert, now: Instant = Instant.now()): Boolean =
        trip != null && alert.usesLocation && trip.itinerary.transitLegs.any { it.endTime.plusSeconds(600) >= now }

    fun wasDelivered(ctx: Context, key: String): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(DELIVERED, "").orEmpty().split('\n').contains(key)

    fun markDelivered(ctx: Context, key: String) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val list = p.getString(DELIVERED, "").orEmpty().split('\n').filter { it.isNotEmpty() } + key
        p.edit().putString(DELIVERED, list.takeLast(50).joinToString("\n")).apply()
    }

    /** "Next stop: Odeonsplatz · 2 stops to go", per running trip, for the live notification. */
    private val notes = HashMap<String, String>()
    fun rideNote(tripId: String): String? = synchronized(notes) { notes[tripId] }
    data class Estimate(val tripId: String, val key: String, val result: RideEstimate.Result)
    val estimate = MutableStateFlow<Estimate?>(null)
    private val estimatedDelivered = mutableMapOf<String, MutableSet<String>>()

    fun forget(tripId: String) = synchronized(notes) {
        if (estimate.value?.tripId == tripId) estimate.value = null
        estimatedDelivered.remove(tripId)
        notes.remove(tripId)
        leftByTrip.remove(tripId)
    }
    /** Stops still to go until getting off, from where the phone is, per running trip (wish #65). */
    private val leftByTrip = HashMap<String, Int>()
    fun stopsLeft(tripId: String): Int? = synchronized(notes) { leftByTrip[tripId] }
    /** Setting (wish #65, iOS `LiveActivityStops`): on board, the live notification counts stops instead of the time. */
    const val STOPS_KEY = "liveActivityStops"

    fun handle(ctx: Context, fix: Location, trip: SavedTrip, now: Instant = Instant.now()) {
        if (!fix.hasAccuracy() || fix.accuracy !in 0f..MAX_ACCURACY || now.toEpochMilli() - fix.time !in 0L until 30_000L) return
        val here = LatLon(fix.latitude, fix.longitude)
        val leg = rideNow(trip, now, 60) ?: return
        val ride = RideLead.position(leg, now, here)
        if (!ride.fromGps) return
        estimate.value = null
        follow(ctx, trip, leg, now, ride.progress, here.distanceTo(leg.to.coordinate))
    }

    /** Motion runs only for a started ride, from one minute before departure to two minutes after arrival. */
    fun tick(ctx: Context, trip: SavedTrip, motion: RideMotion, now: Instant = Instant.now()) {
        val leg = trip.itinerary.transitLegs.firstOrNull { now in it.startTime.minusSeconds(60)..it.endTime.plusSeconds(120) }
        val enabled = ctx.getSharedPreferences("publit", Context.MODE_PRIVATE).getBoolean("estimateUnderground", true)
        if (!enabled || leg == null || !alert(ctx).usesLocation) {
            motion.stop(reset = true)
            estimate.value = null
            return
        }
        val anchor = RideLead.anchor(leg)
        if (RideEstimate.needsMotion(anchor?.at, now)) motion.start() else motion.stop()
        if (RideEstimate.gpsIsFresh(anchor?.at, now)) { estimate.value = null; return }
        // Boarding underground without any fix: start counting from the first stop.
        val result = RideEstimate.estimate(leg.allStops, now, leg.realTime, null,
            anchor ?: RideLead.Anchor(leg.startTime.minusSeconds(60)), motion.samples)
        if (result.basis != RideEstimate.Basis.MOTION && result.basis != RideEstimate.Basis.LAST_FIX) {
            estimate.value = null
            return
        }
        estimate.value = Estimate(trip.id, RideLead.key(leg), result)
        follow(ctx, trip, leg, now, result.progress, metresToExit = null)
    }

    private fun follow(ctx: Context, trip: SavedTrip, leg: Leg, now: Instant, progress: TripProgress, metresToExit: Double?) {
        val estimated = metresToExit == null
        val stops = leg.allStops
        val left = TripGuide.stopsLeft(progress, stops.size)
        TripProgress.nextStopIndex(progress, stops.size)?.let { next ->
            val text = if (left <= 1) L10n.f("Next stop: %@. Get off there.", stops[next].name)
                else L10n.f("Next stop: %@ · %lld stops to go", stops[next].name, left)
            val note = if (estimated) L10n.f("Estimated · %@", text) else text
            val changed = synchronized(notes) { leftByTrip[trip.id] = left; (notes.put(trip.id, note) != note) }
            if (changed) TripNotifications.showLive(ctx, trip, now)
        }
        val key = TripNotifications.getOffKey(leg)
        if (wasDelivered(ctx, key)) return
        val text = GetOffWatch.message(leg.to.name, left)
        if (estimated) {
            if (!GetOffWatch.isDueEstimated(alert(ctx), progress, stops.size)) return
            if (!synchronized(notes) { estimatedDelivered.getOrPut(trip.id) { mutableSetOf() }.add(key) }) return
            TripNotifications.postGetOffNow(ctx, leg, L10n.f("%@ (Estimated position, no GPS.)", text), trip.id, estimated = true)
        } else {
            if (!GetOffWatch.isDue(alert(ctx), progress, stops.size, metresToExit)) return
            markDelivered(ctx, key)
            TripNotifications.postGetOffNow(ctx, leg, text, trip.id)
        }
    }
}

/**
 * Keeps location coming during a started trip when the get-off alert uses it, also with the screen locked
 * (the blue indicator of iOS is the live notification here, which this service holds in the foreground).
 * Started from the app (start trip, live trip screen); stops by itself after the last ride.
 */
class GetOffService : Service(), LocationListener {
    private var listening = false
    private val motion by lazy { RideMotion(this) }
    private val handler = android.os.Handler(Looper.getMainLooper())
    private var motionTrip: String? = null
    // A tunnel has no location callbacks, so the existing location service also checks on a timer.
    private val checkMotion = object : Runnable {
        override fun run() {
            val trip = activeTrip()
            if (trip == null || !tracks(this@GetOffService, trip) || !hasLocation(this@GetOffService)) { stopSelf(); return }
            if (motionTrip != trip.id) { motion.stop(reset = true); motionTrip = trip.id }
            GetOffAlerts.tick(this@GetOffService, trip, motion)
            handler.postDelayed(this, 5_000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Started with startForegroundService: always go to the foreground first, then decide.
        val trip = activeTrip()
        if (trip != null) TripNotifications.showLive(this, trip)
        val n = TripNotifications.lastLive ?: TripNotifications.builder(this, "live", L10n.t("Get-off alert"), trip?.toName ?: "Publit", trip?.id).setOngoing(true).build()
        val ok = runCatching {
            if (Build.VERSION.SDK_INT >= 29) startForeground(TripNotifications.LIVE_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            else startForeground(TripNotifications.LIVE_ID, n)
        }.isSuccess
        if (!ok || !tracks(this, trip) || !hasLocation(this)) { stopSelf(); return START_NOT_STICKY }
        handler.removeCallbacks(checkMotion)
        handler.post(checkMotion)
        if (!listening) runCatching {
            val lm = getSystemService(LocationManager::class.java)
            // Every 25 m or 5 s: enough to tell the stops apart, light on older phones.
            for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
                if (lm.isProviderEnabled(p)) lm.requestLocationUpdates(p, 5_000L, 25f, this, Looper.getMainLooper())
            }
            listening = true
        }
        return START_NOT_STICKY
    }

    override fun onLocationChanged(location: Location) {
        val trip = activeTrip()
        if (!tracks(this, trip)) { stopSelf(); return }
        if (GetOffAlerts.wantsTracking(trip, GetOffAlerts.alert(this))) {
            runCatching { GetOffAlerts.handle(this, location, trip!!) }
            // Wrong vehicle or past the stop (Publit#273): from the same fixes, only while they follow the trip for the alert.
            runCatching { RideWatch.handle(this, location, trip!!) }
            // Caught an earlier or later run of the same line: the trip follows it (Publit#306).
            runCatching { RunSwitchWatch.handle(this, location, trip!!) }
        }
        // Learn from my trips and change alerts on foot (on the device only).
        if (TripLearningSession.wantsTracking(trip)) runCatching { TripLearningSession.handle(this, location, trip!!) }
    }

    @Deprecated("Deprecated in Java") override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}

    override fun onDestroy() {
        handler.removeCallbacks(checkMotion)
        motion.stop(reset = true)
        GetOffAlerts.estimate.value = null
        runCatching { getSystemService(LocationManager::class.java).removeUpdates(this) }
        listening = false
        // The live notification stays while the trip goes on (on foot); without a trip it goes.
        val keep = activeTrip() != null
        runCatching { stopForeground(if (keep) STOP_FOREGROUND_DETACH else STOP_FOREGROUND_REMOVE) }
        super.onDestroy()
    }

    private fun activeTrip(): SavedTrip? = (applicationContext as? PublitApplication)?.trips?.activeTrip

    companion object {
        /** Location for the get-off alert, or for learning from the trip. */
        fun tracks(ctx: Context, trip: SavedTrip?) =
            GetOffAlerts.wantsTracking(trip, GetOffAlerts.alert(ctx)) || TripLearningSession.wantsTracking(trip)
        fun hasLocation(ctx: Context) = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

        /** Starts or stops tracking to match the active trip and the setting. Call while the app is in front. */
        fun sync(ctx: Context) {
            val app = ctx.applicationContext as? PublitApplication ?: return
            val want = tracks(ctx, app.trips.activeTrip) && hasLocation(ctx)
            val i = Intent(ctx, GetOffService::class.java)
            runCatching { if (want) { if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i) } else ctx.stopService(i) }
        }

        fun stop(ctx: Context) { runCatching { ctx.stopService(Intent(ctx, GetOffService::class.java)) } }
    }
}
