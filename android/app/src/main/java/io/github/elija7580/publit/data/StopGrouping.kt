package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import java.text.Normalizer

/** Departures of one station, or of one street stop (one side of the road). */
data class StopGroup(
    val id: String,
    val name: String,
    val coordinate: LatLon,
    val stopIds: List<String>,
    val departures: List<StopTime>,
    val distance: Double?,
    /** A single street stop: only its own departures, at its own position. */
    val isPole: Boolean = false,
    /** Main destinations from this street stop, to tell it from the one across the road. */
    val directions: List<String> = emptyList(),
)

object StopGrouping {
    /** Same-name stops closer than this are one station. */
    const val MERGE_RADIUS = 300.0
    /** Same-name street stops closer than this are the same stop in two feeds. */
    const val DUPLICATE_RADIUS = 8.0

    private val marks = Regex("\\p{Mn}+")

    fun normalizedName(name: String): String {
        val s = name.replace("ı", "i").replace("İ", "I")
        return Normalizer.normalize(s, Normalizer.Form.NFD).replace(marks, "").lowercase(java.util.Locale.ROOT).trim()
    }

    /** A station board asks for 150 m to find platforms split across feeds (iOS StopDeparturesView).
     * Keep the original answer when even the names don't identify this station in the new feed. */
    fun sameStation(list: List<StopTime>, stopId: String, name: String): List<StopTime> {
        val n = normalizedName(name)
        return list.filter { st ->
            if (st.place.stationId == stopId || st.place.stopId == stopId) return@filter true
            val m = normalizedName(st.place.name)
            m == n || m.startsWith("$n ") || n.startsWith("$m ")
        }.ifEmpty { list }
    }

    private val streetModes = setOf("BUS", "COACH", "TRAM", "TROLLEYBUS", "CABLE_CAR")
    fun isStreetMode(mode: String) = mode in streetModes

    private class Building(
        val id: String, val name: String, val coordinate: LatLon,
        val stopIds: MutableList<String>, val departures: MutableList<StopTime>,
        val distance: Double?, val isPole: Boolean,
    )

    fun group(stopTimes: List<StopTime>, here: LatLon?, separatePoles: Boolean = true): List<StopGroup> {
        // A stop is a street stop when everything leaving from it is a bus or tram.
        val railStops = HashSet<String>()
        if (separatePoles) for (st in stopTimes) if (!isStreetMode(st.mode)) railStops.add(st.place.stopId ?: st.place.stationId)
        val groups = ArrayList<Building>()
        val candidates = HashMap<String, MutableList<Int>>()
        val names = HashMap<String, String>()
        for (st in stopTimes.sortedBy { it.departureTime }) {
            val name = names.getOrPut(st.place.name) { normalizedName(st.place.name) }
            val c = st.place.coordinate
            val sid = st.place.stopId ?: st.place.stationId
            val pole = separatePoles && sid !in railStops
            val key = if (pole) "pole|$name" else name
            val radius = if (pole) DUPLICATE_RADIUS else MERGE_RADIUS
            val i = candidates[key]?.firstOrNull {
                (pole && sid in groups[it].stopIds) || groups[it].coordinate.distanceTo(c) <= radius
            }
            if (i != null) {
                groups[i].departures.add(st)
                st.place.stopId?.let { if (it !in groups[i].stopIds) groups[i].stopIds.add(it) }
            } else {
                candidates.getOrPut(key) { mutableListOf() }.add(groups.size)
                groups.add(Building(if (pole) sid else st.place.stationId, st.place.name, c,
                    st.place.stopId?.let { mutableListOf(it) } ?: mutableListOf(), mutableListOf(st),
                    here?.distanceTo(c), pole))
            }
        }
        // IDs must be unique for the list (two stations can share a parent ID).
        val seen = HashSet<String>()
        val out = groups.mapIndexed { i, g ->
            val id = if (seen.add(g.id)) g.id else "${g.id}#$i".also { seen.add(it) }
            StopGroup(id, g.name, g.coordinate, g.stopIds, g.departures, g.distance, g.isPole,
                if (g.isPole) directions(g.departures) else emptyList())
        }
        return out.sortedBy { it.distance ?: Double.POSITIVE_INFINITY }
    }

    /** The most frequent destinations, at most `limit`. */
    fun directions(departures: List<StopTime>, limit: Int = 2): List<String> {
        val counts = LinkedHashMap<String, Int>()
        val first = HashMap<String, Int>()
        departures.forEachIndexed { i, st ->
            val d = st.directionName ?: st.headsign
            if (d.isEmpty()) return@forEachIndexed
            counts[d] = (counts[d] ?: 0) + 1
            if (d !in first) first[d] = i
        }
        return counts.keys.sortedWith(compareBy<String>({ -(counts[it] ?: 0) }, { first[it] ?: 0 })).take(limit)
    }
}

/** How far Publit looks for stops, and what it says when the nearest service is far. */
object Reach {
    /** Radii (m) for Nearby, tried in order until one has departures. */
    val nearbyRadii = listOf(500, 1500, 5000)
    const val FAR_DISTANCE = 1500.0
    const val WALK_HINT_DISTANCE = 400.0

    /** Up to this many minutes ahead the time to leave is a countdown, beyond it a clock time (iOS Reach.countdownMinutes). */
    const val COUNTDOWN_MINUTES = 60

    /** A route that walks more is still dropped when another one arrives at least this much earlier (iOS Reach.longWalkMustSave). */
    const val LONG_WALK_MUST_SAVE_SECONDS = 10 * 60

    /**
     * "Leave in 6 min", or "Departs in 4 min" when the route starts with the ride (you are at the stop).
     * More than an hour ahead the clock time reads better than a count: "Leave at 18:02", not
     * "Leave in 320 min" (iOS Reach.leaveText, feedback on build 113).
     */
    fun leaveText(it: Itinerary, minutes: Int): String {
        val boards = it.legs.firstOrNull()?.isTransit == true
        if (minutes > COUNTDOWN_MINUTES) {
            val at = Fmt.time(it.startTime, it.legs.firstOrNull()?.from?.tz)
            return if (boards) L10n.f("Departs at %@", at) else L10n.f("Leave at %@", at)
        }
        if (boards) return if (minutes >= 1) L10n.f("Departs in %lld min", minutes) else L10n.t("Board here")
        return if (minutes >= 1) L10n.f("Leave in %lld min", minutes) else L10n.t("Leave now")
    }

    /**
     * The line above a route card (iOS ItineraryRow.leave): only within the countdown, since beyond it the
     * card's own times already say when ("Leave at 4:38" above "4:38 – 5:30" said it twice, build 118).
     */
    fun cardLeaveText(it: Itinerary, minutes: Int): String? {
        if (it.isDirect) return L10n.t("Walk all the way")
        if (minutes > COUNTDOWN_MINUTES) return null
        return leaveText(it, maxOf(0, minutes))
    }

    /** SavedTripRow uses ItineraryRow.leave(always: false). Keep the day outside the countdown. */
    fun savedLeaveText(it: Itinerary, now: java.time.Instant): String? {
        val minutes = kotlin.math.ceil((it.startTime.epochSecond - now.epochSecond) / 60.0).toInt()
        return if (minutes in 0..COUNTDOWN_MINUTES) leaveText(it, minutes) else null
    }

    /** Streets add about 30 %, people walk about 80 m a minute. */
    fun walkMinutes(meters: Double): Int {
        if (!meters.isFinite() || meters <= 0) return 1
        return maxOf(1, Math.ceil(meters * 1.3 / 80).toInt())
    }

    fun farNote(meters: Double): String =
        L10n.f("The nearest departures are %@ away, about %lld min on foot.", Fmt.distance(meters), walkMinutes(meters))

    /** Walks to or from a stop longer than this are pointed out above the routes. */
    const val LONG_WALK_SECONDS = 1800

    /** Longest walk to the first or from the last stop over all routes with transit (seconds). */
    fun longestAccessWalk(itineraries: List<Itinerary>): Int =
        itineraries.filter { !it.isDirect }.maxOfOrNull { route ->
            // Bike, scooter or car to the stop is not walking.
            val first = route.legs.takeWhile { !it.isTransit }.filter { it.mode == "WALK" }.sumOf { it.duration }
            val last = route.legs.asReversed().takeWhile { !it.isTransit }.filter { it.mode == "WALK" }.sumOf { it.duration }
            maxOf(first, last)
        } ?: 0

    /** Above routes that were only found with a longer walk than usual; null when no walk is long. */
    fun longWalkNote(itineraries: List<Itinerary>): String? {
        val longest = longestAccessWalk(itineraries)
        if (longest <= LONG_WALK_SECONDS) return null
        return L10n.f("These routes include a long walk: up to %lld min to or from the stop.", Math.round(longest / 60.0).toInt())
    }
}
