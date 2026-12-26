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
    /** "Remind me to leave" is on. */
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
    )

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
    fun current(now: Instant = Instant.now()): SavedTrip? {
        _state.value.activeId?.let(::trip)?.let { t ->
            if (t.endTime.plusSeconds(300) >= now && t.startTime.minusSeconds(3 * 3600) <= now) return t
        }
        return trips.filter { it.startTime.minusSeconds(LIVE_LEAD) <= now && it.endTime.plusSeconds(300) >= now }.minByOrNull { it.startTime }
    }

    fun saved(it: Itinerary): SavedTrip? {
        val key = matchKey(it)
        return trips.firstOrNull { t -> t.itinerary.id == it.id || matchKey(t.itinerary) == key }
    }

    @Synchronized fun save(it: Itinerary, from: String, to: String): SavedTrip {
        saved(it)?.let { t -> return t }
        val t = SavedTrip(UUID.randomUUID().toString(), it, from, to, Instant.now(), plannedArrival = LostTime.scheduledArrival(it))
        set(trips + t)
        return t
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

    /** A refresh may omit fares and walking instructions. Only borrow them for matching legs. */
    private fun mergeRefresh(old: Itinerary, fresh: Itinerary): Itinerary {
        if (old.legs.size != fresh.legs.size) return fresh
        fun sameStop(a: Place, b: Place) = if (a.stopId != null && b.stopId != null) a.stopId == b.stopId
            else a.coordinate == b.coordinate
        fun matches(a: Leg, b: Leg) = a.mode == b.mode && a.tripId == b.tripId &&
            sameStop(a.from, b.from) && sameStop(a.to, b.to)
        val keepFares = fresh.fareTransfers == null && old.fareTransfers != null &&
            fresh.legs.indices.all { matches(old.legs[it], fresh.legs[it]) }
        val legs = fresh.legs.mapIndexed { i, leg ->
            val previous = old.legs[i]
            val keepWalk = !leg.isTransit && matches(previous, leg)
            leg.copy(
                fareTransferIndex = if (keepFares) previous.fareTransferIndex else leg.fareTransferIndex,
                effectiveFareLegIndex = if (keepFares) previous.effectiveFareLegIndex else leg.effectiveFareLegIndex,
                steps = if (keepWalk) leg.steps ?: previous.steps else leg.steps,
                legGeometry = if (keepWalk && (leg.legGeometry?.mapPoints?.size ?: 0) < 2 &&
                    (previous.legGeometry?.mapPoints?.size ?: 0) >= 2) previous.legGeometry else leg.legGeometry
            )
        }
        return fresh.copy(legs = legs, fareTransfers = if (keepFares) old.fareTransfers else fresh.fareTransfers)
    }

    /** The same vehicle may already have newer times, even under the same itinerary ID. */
    @Synchronized fun updateIfCurrent(requested: SavedTrip, with: Itinerary): Boolean {
        val current = trip(requested.id) ?: return false
        if (current.refreshedAt != requested.refreshedAt || current.itinerary.routeKey != requested.itinerary.routeKey) return false
        return updateIfCurrent(requested.id, requested.itinerary.id, with)
    }

    @Synchronized fun updateIfCurrent(id: String, expected: String, with: Itinerary): Boolean {
        val current = trip(id) ?: return false
        if (current.itinerary.id != expected) return false
        val updated = current.copy(itinerary = mergeRefresh(current.itinerary, with), refreshedAt = Instant.now())
        set(trips.map { if (it.id == id) updated else it })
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

        /** Same vehicles from the same stops on the same scheduled times. */
        fun matchKey(it: Itinerary): String {
            val legs = it.transitLegs.map { l -> "${l.tripId ?: l.lineName}@${l.from.name}@${(l.scheduledStartTime ?: l.startTime).epochSecond}" }
            return if (legs.isEmpty()) "walk@${it.startTime.epochSecond}@${it.legs.lastOrNull()?.to?.name ?: ""}" else legs.joinToString(">")
        }
    }
}
