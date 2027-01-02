package io.github.elija7580.publit.data

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File
import java.time.Instant
import java.util.UUID

/** A connection the user saved (e.g. "Friday 18:12 to Bari airport"). Stored on the device only. */
@Serializable
data class SavedTrip(
    val id: String,
    val itinerary: Itinerary,
    val fromName: String,
    val toName: String,
    val savedAt: ApiInstant,
    val refreshedAt: ApiInstant? = null,
    /** Live notification requested. A leave alarm is tracked independently. */
    val followLive: Boolean? = null,
    /**
     * Arrival at the destination by the timetable when the trip was saved. Kept when the trip gets a new
     * connection (missed change), so "Lost time" (Publit#321) counts what the missed change cost.
     */
    val plannedArrival: ApiInstant? = null,
) {
    val startTime: Instant get() = itinerary.startTime
    val endTime: Instant get() = itinerary.endTime
    val title: String get() = "$fromName → $toName"
}

/**
 * Which trip the bar above the tabs shows (LiveTripBar on iOS, build 99): the bar's trip, unless it was hidden
 * by hand. A started trip always shows: hidden before it was started, it kept running out of sight (live
 * notification on, reminders set), with no way to end it from the bar.
 */
object LiveBar {
    fun shown(current: SavedTrip?, activeId: String?, hiddenId: String): SavedTrip? =
        current?.takeIf { it.id != hiddenId || it.id == activeId }
}

/** Saved trips and the one started by hand (TripStore on iOS). */
class TripStore(dir: File) {
    data class State(
        val trips: List<SavedTrip> = emptyList(),
        val activeId: String? = null,
        /** "Lost time" (Publit#321): planned and real arrival of every trip that is over, on the device only. */
        val lostTime: List<LostTime.Entry> = emptyList(),
        /** "Your statistics": every trip that is over (rides, distance, country), on the device only. */
        val travelLog: List<TravelLog.Entry> = emptyList(),
    ) {
        fun previousFor(id: String): SavedTrip? = trips.firstOrNull { it.id == activeId && it.id != id }

        fun current(now: Instant): SavedTrip? {
            val eligible = trips.filter { it.endTime.plusSeconds(300) >= now }
            return eligible.firstOrNull { it.id == activeId }
                ?: eligible.filter { it.startTime.minusSeconds(LIVE_LEAD) <= now }.minByOrNull { it.startTime }
        }
    }

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
    private val ser = ListSerializer(SavedTrip.serializer())
    private val file = File(dir, "trips.json")
    private val activeFile = File(dir, "active-trip.json")
    private val lostTimeFile = File(dir, LostTime.FILE_NAME)
    private val lostTimeSer = ListSerializer(LostTime.Entry.serializer())
    private val travelLogFile = File(dir, TravelLog.FILE_NAME)
    private val travelLogSer = ListSerializer(TravelLog.Entry.serializer())
    private val _state: MutableStateFlow<State>
    val state get() = _state.asStateFlow()

    init {
        // Entry by entry: one trip the app cannot read no longer empties the list (Publit#207).
        val trips = SavedLists.load(json, SavedTrip.serializer(), file)
        val active = runCatching { activeFile.readText().trim() }.getOrDefault("")
        val lost = SavedLists.load(json, LostTime.Entry.serializer(), lostTimeFile)
        val log = SavedLists.load(json, TravelLog.Entry.serializer(), travelLogFile)
        _state = MutableStateFlow(State(trips, active.takeIf { a -> trips.any { it.id == a } }, lost, log))
        recordLostTime()
    }

    val lostTime get() = _state.value.lostTime
    val travelLog get() = _state.value.travelLog

    /** Notes the arrival of every saved trip that is over (start, past trips opened, before a delete), also for "Your statistics". */
    @Synchronized fun recordLostTime(now: Instant = Instant.now()) {
        TravelLog.merged(travelLog, trips, now)?.let(::setTravelLog)
        val next = LostTime.merged(lostTime, trips, now) ?: return
        setLostTime(next)
    }

    /** "Reset statistics": forgets the travel log and the lost time (the trips stay and count again). */
    @Synchronized fun resetStatistics() {
        setTravelLog(emptyList())
        resetLostTime()
    }

    @Synchronized private fun setTravelLog(list: List<TravelLog.Entry>) {
        _state.value = _state.value.copy(travelLog = list)
        runCatching {
            val tmp = File(travelLogFile.parentFile, TravelLog.FILE_NAME + ".tmp")
            tmp.writeText(json.encodeToString(travelLogSer, list)); tmp.renameTo(travelLogFile)
        }
    }

    /** "Reset lost time": forgets all entries (the trips themselves stay). */
    @Synchronized fun resetLostTime() {
        if (lostTime.isNotEmpty()) setLostTime(emptyList())
    }

    @Synchronized private fun setLostTime(list: List<LostTime.Entry>) {
        _state.value = _state.value.copy(lostTime = list)
        runCatching {
            val tmp = File(lostTimeFile.parentFile, LostTime.FILE_NAME + ".tmp")
            tmp.writeText(json.encodeToString(lostTimeSer, list)); tmp.renameTo(lostTimeFile)
        }
    }

    val trips get() = _state.value.trips
    fun trip(id: String) = trips.firstOrNull { it.id == id }

    val activeTrip: SavedTrip?
        get() = _state.value.activeId?.let(::trip)?.takeIf { it.endTime.plusSeconds(15 * 60) >= Instant.now() }

    /** Not yet arrived, soonest first. */
    fun upcoming(now: Instant = Instant.now()) = trips.filter { it.endTime >= now }.sortedBy { it.startTime }
    /** Already arrived, most recent first. */
    fun past(now: Instant = Instant.now()) = trips.filter { it.endTime < now }.sortedByDescending { it.startTime }

    /** The trip for the live bar: the one started by hand, otherwise one under way or leaving within 30 min. */
    fun current(now: Instant = Instant.now()): SavedTrip? = state.value.current(now)

    fun saved(it: Itinerary): SavedTrip? {
        val key = matchKey(it)
        return trips.firstOrNull { t -> (it.id.isNotEmpty() && t.itinerary.id == it.id) || matchKey(t.itinerary) == key }
    }

    @Synchronized fun save(it: Itinerary, from: String, to: String): SavedTrip {
        saved(it)?.let { t -> return t }
        val t = SavedTrip(UUID.randomUUID().toString(), it, from, to, Instant.now(), plannedArrival = LostTime.scheduledArrival(it))
        set(trips + t)
        return t
    }

    /** A board follow does not start navigation or replace a manually started journey. */
    @Synchronized fun followDeparture(ride: Itinerary): SavedTrip? {
        if (OnBoardPlan.parseRide(ride.id) == null) return null
        val leg = ride.legs.singleOrNull() ?: return null
        val saved = saved(ride) ?: save(ride, leg.from.name, leg.to.name)
        if (saved.id == state.value.activeId) return null
        val followed = saved.copy(itinerary = ride, followLive = true)
        set(trips.map { if (it.id == saved.id) followed else it })
        return followed
    }

    @Synchronized fun stopFollowing(id: String, createdHere: Boolean = false) {
        val saved = trip(id) ?: return
        if (id == state.value.activeId || OnBoardPlan.parseRide(saved.itinerary.id) == null) return
        if (createdHere) remove(id) else setFollowLive(id, false)
    }

    @Synchronized fun remove(id: String) {
        recordLostTime()
        if (_state.value.activeId == id) stop(id)
        set(trips.filter { it.id != id })
    }

    /** Saved trips after a sync with the Publit account. The trip under way stays, whatever another phone did. */
    @Synchronized fun applySync(newTrips: List<SavedTrip>) {
        val active = _state.value.activeId?.let(::trip)
        val next = if (active != null && newTrips.none { it.id == active.id }) newTrips + active else newTrips
        if (next != trips) set(next)
    }

    /** Only one manually started trip at a time. */
    @Synchronized fun start(id: String) {
        if (trip(id) == null) return
        _state.value.activeId?.takeIf { it != id }?.let { setFollowLive(it, false) }
        _state.value = _state.value.copy(activeId = id)
        setFollowLive(id, true)
        runCatching { activeFile.writeText(id) }
    }

    @Synchronized fun stop(id: String) {
        if (_state.value.activeId != id) return
        _state.value = _state.value.copy(activeId = null)
        setFollowLive(id, false)
        runCatching { activeFile.writeText("") }
    }

    @Synchronized fun setFollowLive(id: String, on: Boolean) = set(trips.map { if (it.id == id) it.copy(followLive = on) else it })

    /** The same vehicle may already have newer times, even under the same itinerary ID. */
    @Synchronized fun updateIfCurrent(requested: SavedTrip, with: Itinerary): Boolean {
        if (trip(requested.id)?.refreshedAt != requested.refreshedAt) return false
        return updateIfCurrent(requested.id, requested.itinerary, with)
    }

    /** A built trip keeps its ID when its parts change. Compare the whole requested snapshot under the lock. */
    @Synchronized fun updateIfCurrent(id: String, expected: Itinerary, with: Itinerary): Boolean {
        if (trip(id)?.itinerary != expected) return false
        val fresh = keepingSteps(expected, keepingFares(expected, with))
        set(trips.map { if (it.id == id) it.copy(itinerary = fresh, refreshedAt = Instant.now()) else it })
        return true
    }

    /** A new connection for a trip under way (missed, cancelled, off the path): same trip, new route from where you are. */
    @Synchronized fun reroute(id: String, with: Itinerary, from: String) =
        set(trips.map { if (it.id == id) it.copy(itinerary = with, fromName = from, refreshedAt = Instant.now()) else it })

    // Changes come from the main thread and from the live refresh of a started trip (a background thread, see
    // TripLearningSession): every change is one step under the store's lock, so none is lost and the file is
    // never written by two threads at once.
    @Synchronized private fun set(list: List<SavedTrip>) {
        _state.value = _state.value.copy(trips = list)
        runCatching {
            val tmp = File(file.parentFile, "trips.json.tmp")
            tmp.writeText(json.encodeToString(ser, list)); tmp.renameTo(file)
        }
    }

    companion object {
        const val LIVE_LEAD = 30 * 60L

        /** A refresh may only borrow from the same ride or the same walk. */
        private fun sameLeg(a: Leg, b: Leg): Boolean {
            fun sameStop(x: Place, y: Place) = if (x.stopId != null && y.stopId != null) x.stopId == y.stopId else x.coordinate == y.coordinate
            return a.mode == b.mode && a.tripId == b.tripId && sameStop(a.from, b.from) && sameStop(a.to, b.to)
        }

        /** A smaller live response can omit fares. Keep the saved products and their leg indices together. */
        internal fun keepingFares(old: Itinerary, fresh: Itinerary): Itinerary {
            if (fresh.fareTransfers != null || old.fareTransfers == null || old.legs.size != fresh.legs.size ||
                !fresh.legs.indices.all { sameLeg(old.legs[it], fresh.legs[it]) }) return fresh
            return fresh.copy(fareTransfers = old.fareTransfers, legs = fresh.legs.mapIndexed { i, leg ->
                leg.copy(fareTransferIndex = old.legs[i].fareTransferIndex, effectiveFareLegIndex = old.legs[i].effectiveFareLegIndex)
            })
        }

        /** Without the original shape, a refreshed walk could lead straight across a river. */
        internal fun keepingSteps(old: Itinerary, fresh: Itinerary): Itinerary {
            if (old.legs.size != fresh.legs.size) return fresh
            return fresh.copy(legs = fresh.legs.mapIndexed { i, leg ->
                val prior = old.legs[i]
                if (leg.isTransit || !sameLeg(prior, leg)) return@mapIndexed leg
                val restore = leg.legGeometry?.mapPoints.orEmpty().size < 2 && prior.legGeometry?.mapPoints.orEmpty().size >= 2
                leg.copy(steps = leg.steps ?: prior.steps, legGeometry = if (restore) prior.legGeometry else leg.legGeometry)
            })
        }

        /** Same vehicles from the same stops on the same scheduled times. */
        fun matchKey(it: Itinerary): String {
            // Different exits on the same departure are different rides. Never reuse a planned trip.
            if (OnBoardPlan.parseRide(it.id) != null) return it.id
            val legs = it.transitLegs.map { l -> "${l.tripId ?: l.lineName}@${l.from.name}@${(l.scheduledStartTime ?: l.startTime).epochSecond}" }
            return if (legs.isEmpty()) "walk@${it.startTime.epochSecond}@${it.legs.lastOrNull()?.to?.name ?: ""}" else legs.joinToString(">")
        }
    }
}
