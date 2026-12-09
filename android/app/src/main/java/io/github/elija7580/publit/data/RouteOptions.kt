package io.github.elija7580.publit.data

import android.content.SharedPreferences
import io.github.elija7580.publit.core.L10n
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** How to get to the first stop (MOTIS preTransitModes). Bus, tram and train are always part of the route. */
@Serializable
enum class FirstMile {
    @SerialName("walk") WALK, @SerialName("bike") BIKE, @SerialName("car") CAR;
    /** Added to WALK; null = walking only. */
    val apiMode: String? get() = when (this) { WALK -> null; BIKE -> "BIKE"; CAR -> "CAR_PARKING" }
    val summary: String get() = L10n.t(when (this) { WALK -> "Walk"; BIKE -> "Bike & Ride"; CAR -> "Park & Ride" })
}

/**
 * How the planner orders its routes. [PLANNER] (stored as "recommended", the old default) keeps the order the map's
 * planner sends, which is time order; the others are the rider's explicit sorts. The app ranks nothing itself.
 */
@Serializable
enum class RouteSort {
    @SerialName("recommended") PLANNER, @SerialName("departure") DEPARTURE, @SerialName("fastest") FASTEST,
    @SerialName("fewestChanges") FEWEST_CHANGES, @SerialName("leastWalking") LEAST_WALKING;

    val title: String get() = L10n.t(when (this) {
        PLANNER, DEPARTURE -> "Departure"; FASTEST -> "Fastest"; FEWEST_CHANGES -> "Fewest changes"; LEAST_WALKING -> "Least walking"
    })
    /** The planner's own order is time order, so it is offered and shown as "Departure". */
    val effective: RouteSort get() = if (this == PLANNER) DEPARTURE else this

    /** Stable: ties keep the planner's order. [PLANNER] leaves the list as it came. */
    fun apply(list: List<Itinerary>, arriveBy: Boolean = false): List<Itinerary> = when (this) {
        PLANNER -> list
        DEPARTURE -> chronological(list)
        FASTEST -> list.withIndex().sortedWith(compareBy({ it.value.duration }, { it.value.transfers }, { it.index })).map { it.value }
        FEWEST_CHANGES -> list.withIndex().sortedWith(compareBy({ it.value.transfers }, { it.value.duration }, { it.index })).map { it.value }
        LEAST_WALKING -> list.withIndex().sortedWith(compareBy({ walkSeconds(it.value) }, { it.value.duration }, { it.index })).map { it.value }
    }

    companion object {
        val offered: List<RouteSort> get() = entries.filter { it != PLANNER }
        /** Earliest departure first, later ones further down; same departure: earlier arrival first. */
        fun chronological(list: List<Itinerary>): List<Itinerary> =
            list.withIndex().sortedWith(compareBy({ it.value.startTime }, { it.value.endTime }, { it.index })).map { it.value }
        /** Seconds on foot. */
        fun walkSeconds(it: Itinerary) = it.legs.filter { l -> l.mode == "WALK" }.sumOf { l -> l.duration }
    }
}

/** Route options (RouteOptions on iOS), stored under the same key. */
@Serializable
data class RouteOptions(
    val modes: List<String> = emptyList(),
    /** null = any number of changes. */
    val maxTransfers: Int? = null,
    val maxWalkMinutes: Int = DEFAULT_WALK,
    val wheelchair: Boolean = false,
    val compareStreetModes: Boolean = true,
    val sharing: Boolean = false,
    val firstMile: FirstMile = FirstMile.WALK,
    @SerialName("order") val sort: RouteSort = RouteSort.PLANNER,
    /** "Without long-distance trains" (iOS RouteOptions.regionalOnly, Publit#119): no high-speed, intercity or night trains. */
    val regionalOnly: Boolean = false,
    /** "Without long-distance buses" (iOS RouteOptions.noCoaches, wish #35): no FlixBus or other coaches; city and regional buses stay. */
    val noCoaches: Boolean = false,
    /** "Bike on board" (iOS RouteOptions.bikeAlong): only rides that carry bikes (MOTIS requireBikeTransport). */
    val bikeAlong: Boolean = false,
) {
    /**
     * `transitModes` for the search: the chosen modes and, with "Without long-distance trains", without high-speed,
     * long-distance and night trains. null = all.
     */
    val transitModesValue: String?
        get() {
            if (!filtersRides) return filter.apiValue
            // "RAIL" stands for every train in MOTIS (ICE included); the train classes are listed one by one.
            var excluded = setOf("RAIL")
            if (regionalOnly) excluded = excluded + LONG_DISTANCE_MODES + "NIGHT_RAIL"
            if (noCoaches) excluded = excluded + "COACH"
            return ModeGroup.entries.filter { filter.allows(it) }.flatMap { it.apiModes }.filter { it !in excluded }.joinToString(",")
        }
    /** The answer needs a second look ride by ride (`allows`), not only the modes sent to the server. */
    val filtersRides get() = regionalOnly || noCoaches
    /** With "Without long-distance trains", drops routes with a long-distance train by any name (an IC filed as a plain train). */
    fun allows(it: Itinerary) = !(regionalOnly && it.legs.any { leg -> isLongDistance(leg) }) &&
        !(noCoaches && it.legs.any { leg -> isCoach(leg) })
    val filter: ModeFilter get() = ModeFilter(modes.mapNotNull { ModeGroup.fromRaw(it) }.toSet())
    val isDefault get() = !filter.isActive && maxTransfers == null && maxWalkMinutes == DEFAULT_WALK && !wheelchair && !sharing && firstMile == FirstMile.WALK && !regionalOnly && !noCoaches && !bikeAlong
    val preTransitModes: List<String> get() = listOfNotNull("WALK", firstMile.apiMode, if (sharing) "RENTAL" else null)
    val postTransitModes: List<String> get() = if (sharing) listOf("WALK", "RENTAL") else listOf("WALK")
    val comparisonModes: List<String> get() = if (compareStreetModes) listOf("BIKE", "CAR") else emptyList()
    /** Park & Ride and sharing take the server much longer. */
    val isSlowSearch get() = firstMile == FirstMile.CAR || sharing

    /** One line for the planner, e.g. "Train, S-Bahn · Up to 1 change · Walk up to 10 min". */
    val summary: String?
        get() {
            val parts = ArrayList<String>()
            filter.summary?.let { parts += it }
            if (regionalOnly) parts += L10n.t("Without long-distance trains")
            if (noCoaches) parts += L10n.t("Without long-distance buses")
            maxTransfers?.let { parts += if (it == 0) L10n.t("Direct only") else L10n.f("Changes: up to %lld", it) }
            if (maxWalkMinutes != DEFAULT_WALK) parts += L10n.f("Walk up to %lld min", maxWalkMinutes)
            if (wheelchair) parts += L10n.t("Step-free")
            if (firstMile != FirstMile.WALK) parts += firstMile.summary
            if (sharing) parts += L10n.t("With sharing")
            if (bikeAlong) parts += L10n.t("Bike on board")
            return parts.joinToString(" · ").ifEmpty { null }
        }

    companion object {
        const val DEFAULT_WALK = 30
        val walkChoices = listOf(5, 10, 15, 20, 30)
        val transferChoices = listOf(null, 0, 1, 2)
        /** Long-distance bus operators (agency names, lowercased parts), for feeds that file a coach as a plain bus. */
        val coachBrands = listOf("flixbus", "blablacar", "eurolines", "regiojet", "slovak lines express", "ecolines", "megabus", "national express")
        /** A long-distance bus: COACH by mode, or a bus of a long-distance brand (iOS RouteOptions.isCoach). */
        fun isCoach(leg: Leg): Boolean {
            if (leg.mode == "COACH") return true
            if (ModeGroup.of(leg.mode) != ModeGroup.BUS) return false
            val agency = leg.agencyName?.lowercase() ?: return false
            return coachBrands.any { agency.contains(it) }
        }
        val LONG_DISTANCE_MODES = setOf("HIGHSPEED_RAIL", "LONG_DISTANCE")
        /** Long-distance trains by line name, for feeds that file them as plain RAIL. */
        val LONG_DISTANCE_LINES = setOf("ICE", "IC", "EC", "ECE", "FLX", "NJ", "EN", "TGV", "RJ", "RJX", "ES", "EST", "WB")
        /** A high-speed, long-distance or night train, by mode or by line name (FlixTrain included). */
        fun isLongDistance(leg: Leg): Boolean {
            if (leg.mode in LONG_DISTANCE_MODES || leg.mode == "NIGHT_RAIL") return true
            if (ModeGroup.of(leg.mode) != ModeGroup.TRAIN) return false
            if (leg.agencyName?.lowercase()?.contains("flix") == true) return true
            return listOfNotNull(leg.routeShortName, leg.displayName).any { n -> n.uppercase().takeWhile { it.isLetter() } in LONG_DISTANCE_LINES }
        }
        fun transferTitle(n: Int?) = when (n) { null -> L10n.t("Any"); 0 -> L10n.t("Direct only"); else -> L10n.f("Up to %lld", n) }
        private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
        fun load(p: SharedPreferences) = p.getString("routeOptions", null)?.let { runCatching { json.decodeFromString(serializer(), it) }.getOrNull() } ?: RouteOptions()
        fun save(p: SharedPreferences, o: RouteOptions) = p.edit().putString("routeOptions", json.encodeToString(serializer(), o)).apply()
    }
}

/** Walking, cycling or driving the whole way, for comparison with public transport. */
data class StreetComparison(val mode: String, val itinerary: Itinerary) {
    val duration get() = itinerary.duration
    val distance: Double? get() = itinerary.legs.mapNotNull { it.distance }.sum().takeIf { it > 0 }

    /** Worth showing next to public transport: nobody walks three hours to save ten minutes. */
    fun isRealistic(bestTransit: Int?): Boolean {
        val minutes = duration / 60
        val close = bestTransit?.let { duration <= it * 5 / 4 } ?: true
        return when (mode) { "WALK" -> minutes <= 45 || (close && minutes <= 120); "BIKE" -> minutes <= 90 || (close && minutes <= 240); else -> true }
    }

    companion object {
        val order = listOf("WALK", "BIKE", "CAR")
        fun from(direct: List<Itinerary>): List<StreetComparison> {
            val best = HashMap<String, Itinerary>()
            for (it in direct) {
                val modes = it.legs.map { l -> l.mode }.toSet()
                val m = modes.singleOrNull()?.takeIf { it in order } ?: continue
                if ((best[m]?.duration ?: Int.MAX_VALUE) > it.duration) best[m] = it
            }
            return order.mapNotNull { m -> best[m]?.let { StreetComparison(m, it) } }
        }

        /** The single street mode of a direct route, null for anything mixed or transit (iOS `StreetComparison.streetMode`). */
        fun streetMode(it: Itinerary): String? = it.legs.map { l -> l.mode }.toSet().singleOrNull()?.takeIf { m -> m in order }

        /** The fastest walk among the direct routes (no cycling, no driving). */
        fun walk(direct: List<Itinerary>): Itinerary? =
            direct.filter { r -> val m = streetMode(r); m != "BIKE" && m != "CAR" }.minByOrNull { r -> r.duration }

        /**
         * Walking is a route of its own, not a footnote (iOS `StreetComparison.walkIsAChoice`, Publit#110): when it is
         * about as fast as the fastest ride (at most 25 % longer), takes at most 10 minutes, or when no ride gets there
         * sooner door to door. A ride "gets there sooner" when it leaves no earlier than the walk and arrives before it,
         * or arrives no later and leaves after it; waiting for the vehicle counts. So a 17 min walk is listed next to a
         * 6 min bus that only leaves in 15 minutes, and for "arrive by" a walk that lets you leave later than every ride.
         * Cancelled rides do not count.
         */
        fun walkIsAChoice(walk: Itinerary, transit: List<Itinerary>): Boolean {
            val rides = transit.filter { r -> !r.isCancelled }
            val best = rides.minOfOrNull { r -> r.duration } ?: return true
            if (walk.duration <= best * 1.25 || walk.duration <= 10 * 60) return true
            return rides.none { r ->
                r.startTime >= walk.startTime && r.endTime <= walk.endTime && (r.startTime > walk.startTime || r.endTime < walk.endTime)
            }
        }

        /** The routes to list: walking first when it is a real choice, or the only way (iOS `PlanModel.merge`). */
        fun merge(transit: List<Itinerary>, direct: List<Itinerary>): List<Itinerary> {
            val w = walk(direct) ?: return transit
            if (transit.isEmpty()) return listOf(w)
            return if (walkIsAChoice(w, transit)) listOf(w) + transit else transit
        }
    }
}
