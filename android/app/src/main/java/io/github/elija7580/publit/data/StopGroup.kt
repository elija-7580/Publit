package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import java.text.Normalizer

/** Departures of one station of the map, as the map sends it. */
data class StopGroup(
    val id: String,
    val name: String,
    val coordinate: LatLon,
    val stopIds: List<String>,
    val departures: List<StopTime>,
    val distance: Double?,
    /** Only buses and trams leave here (a street stop): its main destinations tell it from the one across the road. */
    val isPole: Boolean = false,
    /** Main destinations from this street stop, to tell it from the one across the road. */
    val directions: List<String> = emptyList(),
) {
    companion object {
        private val marks = Regex("\\p{Mn}+")

        /** A name for comparing two names: no accents, lower case, trimmed. */
        fun normalizedName(name: String): String {
            val s = name.replace("ı", "i").replace("İ", "I")
            return Normalizer.normalize(s, Normalizer.Form.NFD).replace(marks, "").lowercase(java.util.Locale.ROOT).trim()
        }

        fun isStreetMode(mode: String) = mode in setOf("BUS", "COACH", "TRAM", "TROLLEYBUS", "CABLE_CAR")

        /**
         * The departures by the map's station, nearest first. The map already merges stops into stations (TransitGraph), so
         * the app groups by the station each departure names and never merges two stations by name or distance.
         */
        /** One group per station of the departures, plus [stations] that have none (shown as having no departures). */
        fun byStation(stopTimes: List<StopTime>, here: LatLon?, stations: List<Place> = emptyList()): List<StopGroup> {
            val withDepartures = stopTimes.sortedBy { it.departureTime }.groupBy { it.place.stationId }.map { (id, list) ->
                val first = list.first().place
                val pole = list.all { isStreetMode(it.mode) }
                StopGroup(id, first.name, first.coordinate, list.mapNotNull { it.place.stopId }.distinct(), list,
                    here?.distanceTo(first.coordinate), pole, if (pole) directions(list) else emptyList())
            }
            val seen = withDepartures.map { it.id }.toSet()
            val empty = stations.filter { it.stationId !in seen }.distinctBy { it.stationId }.map { p ->
                StopGroup(p.stationId, p.name, p.coordinate, listOfNotNull(p.stopId), emptyList(), here?.distanceTo(p.coordinate))
            }
            return (withDepartures + empty).sortedBy { it.distance ?: Double.POSITIVE_INFINITY }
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
}

/** How far Publit looks for stops, and what it says when the nearest service is far. */
object Reach {
    /** Radii (m) for Nearby, tried in order until one has departures. */
    val nearbyRadii = listOf(500, 1500, 5000)
    const val FAR_DISTANCE = 1500.0
    const val WALK_HINT_DISTANCE = 400.0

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
