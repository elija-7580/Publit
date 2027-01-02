// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.offline

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.data.EncodedPolyline
import io.github.elija7580.publit.data.GeocodeMatch
import io.github.elija7580.publit.data.InstantSerializer
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.MapStop
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.SegmentStop
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.StopTimesResponse
import java.net.URLDecoder
import java.time.Instant
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/**
 * Answers the routing API's requests from a downloaded timetable, in the API's own models, as `OfflineAnswers.swift`:
 * route search, departures, stop search, stops on the map and a vehicle's trip. `TransitousClient` asks here when the
 * server cannot be reached, so every screen works the same way without a network. Scheduled times only.
 */
class OfflineAnswers(private val pack: OfflinePack) {
    private val router = OfflineRouter(pack)
    /** Names the file the trip numbers in an ID belong to: after an update they mean other trips. */
    private val stamp = PREFIX + pack.info.id + ":" + pack.info.built.filter { it.isDigit() } + ":"

    // Requests

    enum class Kind(val path: String) { PLAN("plan"), STOPTIMES("stoptimes"), GEOCODE("geocode"), STOPS("stops"), TRIP("trip"), REFRESH("refresh-itinerary") }

    /** A request of the client, read from its URL. */
    class Request private constructor(val kind: Kind, val values: Map<String, String>) {
        operator fun get(name: String): String? = values[name]?.takeIf { it.isNotEmpty() }
        fun int(name: String): Int? = get(name)?.toIntOrNull()
        fun point(name: String): LatLon? = get(name)?.let(LatLon::fromApi)

        /** The ID or page cursor of an earlier offline answer the request goes on from. */
        val offlineId: String? get() = listOf("pageCursor", "tripId", "itineraryId").firstNotNullOfOrNull { n -> get(n)?.takeIf(::isOffline) }

        /**
         * What a timetable alone can answer. Not: step-free ways, bikes on board, driving or shared bikes to the stop,
         * stops in between, and going on from a page of the server.
         */
        val isAnswerable: Boolean
            get() = when (kind) {
                Kind.PLAN -> (get("pageCursor")?.let(::isOffline) ?: true) && get("pedestrianProfile") != "WHEELCHAIR" &&
                    get("requireBikeTransport") != "true" && get("via") == null &&
                    (get("preTransitModes") ?: "WALK") == "WALK" && (get("postTransitModes") ?: "WALK") == "WALK" && values["transitModes"] != ""
                Kind.GEOCODE -> get("text") != null && (get("type") ?: "STOP") == "STOP"
                Kind.STOPTIMES, Kind.STOPS -> true
                Kind.TRIP, Kind.REFRESH -> offlineId != null
            }

        companion object {
            fun of(url: String): Request? {
                val path = url.substringBefore('?').substringAfterLast('/')
                val kind = Kind.entries.firstOrNull { it.path == path } ?: return null
                val values = HashMap<String, String>()
                for (item in url.substringAfter('?', "").split('&')) {
                    val name = decoded(item.substringBefore('='))
                    if (name.isNotEmpty() && name !in values) values[name] = decoded(item.substringAfter('=', ""))
                }
                return Request(kind, values)
            }

            private fun decoded(s: String) = runCatching { URLDecoder.decode(s, "UTF-8") }.getOrDefault(s)
        }
    }

    /**
     * The answer as the model the client reads (`PlanResponse`, `StopTimesResponse`, a list of `GeocodeMatch` or
     * `MapStop`, `Itinerary`), or null when the place, the day or the vehicle is not in this timetable.
     */
    fun answer(r: Request, now: Instant = Instant.now()): Any? {
        if (!r.isAnswerable || r.offlineId?.startsWith(stamp) == false) return null
        return when (r.kind) {
            Kind.PLAN -> plan(r, now)
            Kind.STOPTIMES -> departures(r, now)
            Kind.GEOCODE -> search(r)
            Kind.STOPS -> mapStops(r)
            Kind.TRIP -> r["tripId"]?.let(::trip)
            Kind.REFRESH -> r["itineraryId"]?.let(::itinerary)
        }
    }

    // Plan

    /** Start or destination: a point, or a stop with its platforms. `own`: boarding here needs no walk. */
    private class End(val point: LatLon, val name: String, val stopId: String? = null, val access: List<OfflineRouter.Access> = emptyList(),
                      val own: Set<Int> = emptySet()) {
        // All itineraries on a page share these formatted coordinates in their IDs.
        val apiValue = point.apiValue
    }

    private fun end(value: String?, name: String, walk: Int, pace: Double): End? {
        if (value == null) return null
        fun near(p: LatLon) = pack.stopsNear(p, walk / pace).take(MAX_ACCESS)
        fun access(s: OfflinePack.Near) = OfflineRouter.Access(s.stop, (s.metres * pace).toInt(), s.metres)
        LatLon.fromApi(value)?.let { point -> return End(point, name, access = near(point).map(::access)) }
        val own = pack.stops(value)
        val first = own.maxByOrNull(::calls) ?: return null
        val point = pack.coordinate(first)
        val known = own.toSet()
        // The same place in another operator's timetable, and stops around the corner.
        val around = near(point).filter { it.stop !in known }.map(::access)
        return End(point, pack.string(pack.stopName[first]), value, own.map { OfflineRouter.Access(it, 0, 0.0) } + around, known)
    }

    private fun calls(stop: Int): Int = pack.stopCalls[stop + 1] - pack.stopCalls[stop]

    private fun time(r: Request, now: Instant): Long = (r["time"]?.let { runCatching { InstantSerializer.parse(it) }.getOrNull() } ?: now).epochSecond

    private fun plan(r: Request, now: Instant): PlanResponse? {
        val pace = OfflineRouter.pace(r["pedestrianSpeed"]?.toDoubleOrNull())
        val from = end(r["fromPlace"], "START", r.int("maxPreTransitTime") ?: 900, pace) ?: return null
        val to = end(r["toPlace"], "END", r.int("maxPostTransitTime") ?: 900, pace) ?: return null
        if (from.access.isEmpty() || to.access.isEmpty()) return null
        val asked = r["arriveBy"] == "true"
        var q = OfflineRouter.Query(from.access, to.access, time(r, now), asked, pace = pace, modes = modes(r["transitModes"]),
            maxTransfers = min(r.int("maxTransfers") ?: 6, 8),
            minTransfer = ((r.int("minTransferTime") ?: 0) + (r.int("additionalTransferTime") ?: 0)) * 60)
        val cursor = r["pageCursor"]
        if (cursor != null) {
            // "…:F:<time>" goes on later, "…:L:<time>" earlier.
            val parts = cursor.removePrefix(stamp).split(':')
            q = q.copy(arriveBy = parts[0] == "L", time = parts.getOrNull(1)?.toLongOrNull() ?: return null)
        }
        val day = pack.day(q.time)
        val spill = !pack.covers(day)
        val page = router.list(q, r.int("numItineraries") ?: 5)
        val journeys = if (spill) page.journeys.filter { pack.day(it.arrival - it.egress.seconds) >= day } else page.journeys
        if (spill && journeys.isEmpty()) return null
        val later = if (q.arriveBy) page.edge?.plus(1) else page.frontier
        val earlier = if (q.arriveBy) page.frontier else page.edge?.minus(1)
        var direct = emptyList<Itinerary>()
        if (!spill && cursor == null && "WALK" in (r["directModes"] ?: "WALK").split(',') && (from.stopId == null || from.stopId != to.stopId)) {
            val metres = from.point.distanceTo(to.point)
            val seconds = (metres * pace).toInt()
            if (metres > 0 && seconds <= (r.int("maxDirectTime") ?: 1800)) {
                val start = if (asked) q.time - seconds else q.time
                direct = listOf(Itinerary("", seconds, at(start), at(start + seconds), 0, listOf(walk(place(from), place(to), start, seconds, metres))))
            }
        }
        return PlanResponse(direct, journeys.map { itinerary(it, from, to, pace) },
            previousPageCursor = earlier?.let { "${stamp}L:$it" }, nextPageCursor = later?.let { "${stamp}F:$it" })
    }

    /** The API's list of modes as the numbers in the file; null for all. */
    private fun modes(value: String?): Set<Int>? {
        val names = (value ?: return null).split(',').toMutableSet()
        if ("TRANSIT" in names) return null
        if ("RAIL" in names) names += TRAINS
        // Feeds that only say "train" (GTFS type 2): with any train asked for they stay, the client looks again by name.
        if (names.any { it in TRAINS }) names += "RAIL"
        return OfflinePack.MODES.indices.filter { OfflinePack.MODES[it] in names }.toSet()
    }

    // Models

    private fun at(seconds: Long): Instant = Instant.ofEpochSecond(seconds)

    private fun place(end: End) = Place(end.name, end.stopId, lat = end.point.lat, lon = end.point.lon, tz = pack.info.timezone)

    private fun place(stop: Int, arrival: Long? = null, departure: Long? = null): Place {
        val p = pack.coordinate(stop)
        val track = pack.optional(pack.stopPlatform[stop])
        return Place(pack.string(pack.stopName[stop]), pack.string(pack.stopId[stop]), pack.optional(pack.stopParent[stop]), p.lat, p.lon, pack.info.timezone,
            arrival?.let(::at), departure?.let(::at), arrival?.let(::at), departure?.let(::at), track, track)
    }

    private fun stop(pattern: Int, position: Int): Int = pack.callStop[pack.patternStops[pattern] + position]
    private fun length(pattern: Int): Int = pack.patternStops[pattern + 1] - pack.patternStops[pattern]
    private fun mode(route: Int): String = OfflinePack.MODES[min(pack.routeMode[route], OfflinePack.MODES.size - 1)]
    private fun hex(color: Int): String? = if (color == OfflinePack.NONE) null else String.format(Locale.ROOT, "%06X", color)
    private fun tripId(trip: Int, day: Int) = "$stamp$trip.$day"

    private fun headsign(pattern: Int): String =
        pack.optional(pack.patternHeadsign[pattern]) ?: pack.string(pack.stopName[stop(pattern, length(pattern) - 1)])

    private fun shape(points: List<LatLon>) = EncodedPolyline(Polyline.encode(points, 6), 6, points.size)

    private fun walk(from: Place, to: Place, start: Long, seconds: Int, metres: Double): Leg {
        val end = start + seconds
        return Leg("WALK", from.copy(departure = at(start)), to.copy(arrival = at(end)), seconds, at(start), at(end), at(start), at(end),
            distance = Math.round(metres * OfflineRouter.DETOUR).toDouble(), legGeometry = shape(listOf(from.coordinate, to.coordinate)))
    }

    private fun ride(r: OfflineRouter.Ride): Leg {
        val stops = (r.board..r.alight).map { i ->
            place(stop(r.pattern, i), arrival = if (i > r.board) router.arrival(r.copy(alight = i)) else null,
                departure = if (i < r.alight) router.departure(r.copy(board = i)) else null)
        }
        val start = router.departure(r)
        val arrival = router.arrival(r)
        val route = pack.patternRoute[r.pattern]
        val short = pack.optional(pack.routeShort[route])
        val name = pack.optional(pack.tripName[r.trip])
        return Leg(mode(route), stops.first(), stops.last(), (arrival - start).toInt(), at(start), at(arrival), at(start), at(arrival),
            headsign = headsign(r.pattern), routeColor = hex(pack.routeColor[route]), routeTextColor = hex(pack.routeTextColor[route]),
            routeShortName = short, displayName = short ?: name, agencyName = pack.optional(pack.routeAgency[route]), tripId = tripId(r.trip, r.day),
            intermediateStops = stops.drop(1).dropLast(1), legGeometry = shape(stops.map { it.coordinate }), tripShortName = name)
    }

    private fun itinerary(j: OfflineRouter.Journey, from: End, to: End, pace: Double): Itinerary {
        val legs = ArrayList<Leg>()
        var changes = -1
        if (j.access.stop !in from.own) legs += walk(place(from), place(j.access.stop), j.departure, j.access.seconds, j.access.metres)
        for ((index, r) in j.rides.withIndex()) {
            val leg = ride(r)
            val last = legs.lastOrNull()?.takeIf { it.isTransit }
            if (last != null && last.to.stopId != leg.from.stopId) {
                val metres = last.to.coordinate.distanceTo(leg.from.coordinate)
                val previous = j.rides[index - 1]
                val seconds = router.transfer(stop(previous.pattern, previous.alight), stop(r.pattern, r.board), pace)
                    ?: max(60, (metres * pace).toInt())
                legs += walk(last.to, leg.from, last.endTime.epochSecond, seconds, metres)
            }
            // The same train, cut in two in the timetable: no change.
            val same = last != null && last.to.stopId == leg.from.stopId && leg.tripShortName?.any { it.isDigit() } == true && leg.tripShortName == last.tripShortName
            if (!same) changes++
            legs += leg
        }
        if (j.egress.stop !in to.own) legs += walk(place(j.egress.stop), place(to), j.arrival - j.egress.seconds, j.egress.seconds, j.egress.metres)
        val rides = j.rides.joinToString("_") { "${it.pattern}.${it.trip}.${it.day}.${it.board}.${it.alight}" }
        fun text(e: End, a: OfflineRouter.Access) = "${e.apiValue},${a.stop},${if (a.stop in e.own) 1 else 0}"
        return Itinerary(stamp + listOf(text(from, j.access), rides, text(to, j.egress), (pace * 1000).toInt().toString()).joinToString(";"),
            (j.arrival - j.departure).toInt(), at(j.departure), at(j.arrival), changes, legs)
    }

    /** The route an ID stands for, built again (a saved trip asks for its live times every minute or two). */
    private fun itinerary(id: String): Itinerary? {
        if (!id.startsWith(stamp)) return null
        val parts = id.removePrefix(stamp).split(';')
        val pace = (parts.getOrNull(3)?.toIntOrNull()?.takeIf { it in 1..(OfflineRouter.DETOUR / 0.3 * 1000).toInt() && parts.size == 4 } ?: return null) / 1000.0
        fun end(s: String, name: String): Pair<End, OfflineRouter.Access>? {
            val v = s.split(',')
            if (v.size != 4) return null
            val point = LatLon.fromApi(v[0] + "," + v[1]) ?: return null
            val stop = v[2].toIntOrNull()?.takeIf { it in 0 until pack.stopCount } ?: return null
            val own = v[3] == "1"
            val metres = if (own) 0.0 else pack.coordinate(stop).distanceTo(point)
            return End(point, if (own) pack.string(pack.stopName[stop]) else name, if (own) pack.string(pack.stopId[stop]) else null,
                own = if (own) setOf(stop) else emptySet()) to OfflineRouter.Access(stop, (metres * pace).toInt(), metres)
        }
        val rides = ArrayList<OfflineRouter.Ride>()
        for (ride in parts[1].split('_')) {
            val v = ride.split('.').map { it.toIntOrNull() ?: return null }
            if (v.size != 5 || v[0] !in 0 until pack.patternCount || v[1] !in pack.patternTrips[v[0]] until pack.patternTrips[v[0] + 1] ||
                !pack.runs(pack.tripService[v[1]], v[2]) || v[3] < 0 || v[3] >= v[4] || v[4] >= length(v[0]) ||
                pack.callFlags[pack.patternStops[v[0]] + v[3]] and 1 != 0 ||
                pack.callFlags[pack.patternStops[v[0]] + v[4]] and 2 != 0) return null
            val next = OfflineRouter.Ride(v[0], v[1], v[2], v[3], v[4])
            val last = rides.lastOrNull()
            if (last != null) {
                val walk = router.transfer(stop(last.pattern, last.alight), stop(next.pattern, next.board), pace) ?: return null
                if (router.arrival(last) + walk > router.departure(next)) return null
            }
            rides += next
        }
        val (from, access) = end(parts[0], "START") ?: return null
        val (to, egress) = end(parts[2], "END") ?: return null
        if (rides.isEmpty() || access.stop != stop(rides.first().pattern, rides.first().board) ||
            egress.stop != stop(rides.last().pattern, rides.last().alight)) return null
        return itinerary(OfflineRouter.Journey(access, rides, egress, router.departure(rides.first()) - access.seconds,
            router.arrival(rides.last()) + egress.seconds), from, to, pace)
    }

    /** The whole trip of a vehicle. */
    private fun trip(id: String): Itinerary? {
        if (!id.startsWith(stamp)) return null
        val v = id.removePrefix(stamp).split('.').map { it.toIntOrNull() ?: return null }
        if (v.size != 2 || v[0] !in 0 until pack.tripStart.count || !pack.runs(pack.tripService[v[0]], v[1])) return null
        val pattern = pack.patternOfTrip(v[0])
        val leg = ride(OfflineRouter.Ride(pattern, v[0], v[1], 0, length(pattern) - 1))
        return Itinerary(id, leg.duration, leg.startTime, leg.endTime, 0, listOf(leg))
    }

    // Departures

    private fun departures(r: Request, now: Instant): StopTimesResponse? {
        val radius = r.int("radius")
        val id = r["stopId"]
        val center = r.point("center")
        val stops: List<Int>
        if (id != null) {
            val own = pack.stops(id)
            val first = own.firstOrNull() ?: return null
            val name = pack.stopName[first]
            val known = own.toSet()
            // The platforms around it, and the same station in another operator's timetable.
            stops = own + pack.stopsNear(pack.coordinate(first), max(radius ?: 0, 300).toDouble())
                .filter { it.stop !in known && (it.metres <= (radius ?: 0) || pack.stopName[it.stop] == name) }.map { it.stop }
        } else if (center != null && pack.info.covers(center)) {
            stops = pack.stopsNear(center, (radius ?: 500).toDouble()).map { it.stop }
        } else return null
        val time = time(r, now)
        if (!router.covers(time, pack.day(time))) return null
        val found = calls(stops, time, r.int("window"), (r.int("n") ?: 20).coerceIn(1, 1000), modes(r["mode"]))
        return StopTimesResponse(found.map { stopTime(it.ride, it.time) })
    }

    private class Call(val ride: OfflineRouter.Ride, val time: Long)

    /** Departures at the stops from a time on, in order: all within `window` seconds, else the next `count`. */
    private fun calls(stops: List<Int>, time: Long, window: Int?, count: Int, modes: Set<Int>?): List<Call> {
        val day = pack.day(time)
        val end = time + (window ?: (24 * 3600))
        val last = min(pack.info.days - 1, pack.day(max(time, end)) + 1)
        val days = (max(0, day - pack.previousServiceDays)..last).map { it to pack.startOfDay(it) }
        val found = ArrayList<Call>()
        for (s in stops) for (c in pack.stopCalls[s] until pack.stopCalls[s + 1]) {
            val p = pack.atPattern[c]
            val position = pack.atPosition[c]
            if (position >= length(p) - 1 || pack.callFlags[pack.patternStops[p] + position] and 1 != 0) continue
            if (modes != null && pack.routeMode[pack.patternRoute[p]] !in modes) continue
            for ((d, start) in days) {
                var taken = 0
                for ((trip, t) in router.trips(p, position, d, start, time)) {
                    if (t > end || window == null && taken >= count) break
                    found += Call(OfflineRouter.Ride(p, trip, d, position, length(p) - 1), t)
                    taken++
                }
            }
        }
        found.sortBy { it.time }
        return if (window == null) found.take(count) else found
    }

    private fun stopTime(r: OfflineRouter.Ride, time: Long): StopTime {
        val route = pack.patternRoute[r.pattern]
        val short = pack.optional(pack.routeShort[route])
        val last = stop(r.pattern, length(r.pattern) - 1)
        val end = pack.coordinate(last)
        return StopTime(place(stop(r.pattern, r.board), arrival = if (r.board > 0) router.arrival(r.copy(alight = r.board)) else null, departure = time),
            mode(route), headsign = headsign(r.pattern), agencyName = pack.optional(pack.routeAgency[route]), tripId = tripId(r.trip, r.day),
            routeShortName = short, displayName = short ?: pack.optional(pack.tripName[r.trip]), routeColor = hex(pack.routeColor[route]),
            routeTextColor = hex(pack.routeTextColor[route]),
            tripTo = SegmentStop(pack.string(pack.stopName[last]), pack.string(pack.stopId[last]), end.lat, end.lon))
    }

    // Stops

    private fun search(r: Request): List<GeocodeMatch>? {
        val text = r["text"] ?: return null
        return pack.places(text, r.point("place"), r.int("numResults") ?: 10).map { hit ->
            val s = pack.placeStop[hit.place]
            val p = pack.coordinate(s)
            GeocodeMatch("STOP", pack.string(pack.stopName[s]), pack.optional(pack.stopParent[s]) ?: pack.string(pack.stopId[s]), p.lat, p.lon,
                country = pack.info.country)
        }
    }

    private fun mapStops(r: Request): List<MapStop>? {
        val low = r.point("min") ?: return null
        val high = r.point("max") ?: return null
        val lat = min(low.lat, high.lat)..max(low.lat, high.lat)
        val lon = min(low.lon, high.lon)..max(low.lon, high.lon)
        if (!pack.info.covers(LatLon((lat.start + lat.endInclusive) / 2, (lon.start + lon.endInclusive) / 2))) return null
        var inside = (0 until pack.stopCount).filter { pack.stopLat[it] / 1e6 in lat && pack.stopLon[it] / 1e6 in lon }
        if (inside.size > MAX_MAP_STOPS) inside = inside.sortedByDescending(::calls).take(MAX_MAP_STOPS)
        return inside.map { s ->
            val p = pack.coordinate(s)
            val here = (pack.stopCalls[s] until pack.stopCalls[s + 1]).take(200).map { pack.routeMode[pack.patternRoute[pack.atPattern[it]]] }.toSortedSet()
            MapStop(pack.string(pack.stopName[s]), pack.string(pack.stopId[s]), pack.optional(pack.stopParent[s]), p.lat, p.lon,
                modes = here.map { OfflinePack.MODES[min(it, OfflinePack.MODES.size - 1)] })
        }
    }

    companion object {
        /** IDs and page cursors made here start with this; the server does not know them. */
        const val PREFIX = "offline:"
        fun isOffline(id: String?): Boolean = id?.startsWith(PREFIX) == true

        /** At most this many stops around a point: enough for the middle of a big city. */
        private const val MAX_ACCESS = 250
        /** The most stops drawn at once; the busiest win when the map shows more. */
        private const val MAX_MAP_STOPS = 400
        private val TRAINS = setOf("HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL")
    }
}
