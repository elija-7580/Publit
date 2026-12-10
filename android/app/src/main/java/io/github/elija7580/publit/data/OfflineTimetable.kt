// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.ConcurrentHashMap

/** Which downloaded timetable a board came from, for its note ("Offline timetable from …, no live data."). */
data class OfflinePackSource(val packName: String, val built: Instant?)

/**
 * The boards the downloaded packs can give when the map cannot be reached. [TransitousClient] asks only after a request got
 * no answer, and these answer only when the phone is really offline ([deviceOffline]); see [OfflineDecision].
 */
interface OfflineBoards {
    fun deviceOffline(): Boolean

    /** A stop's timetable, or null when no pack holds the stop. Throws [ApiException] when the pack cannot answer. */
    suspend fun board(stopId: String, from: Instant, count: Int, windowSeconds: Int?): StopTimesResponse?

    /** The stops within [radius] metres and their timetables, or null when no pack covers the point. */
    suspend fun nearby(near: LatLon, radius: Int, count: Int): StopTimesResponse?
}

/** [OfflineBoards] over the packs in [OfflineMaps]. */
object OfflineTimetable : OfflineBoards {
    /** How far ahead an offline board looks when the screen gives no window. */
    private const val DEFAULT_WINDOW_SECONDS = 4 * 3600
    private const val MAX_NEARBY_STOPS = 20

    private val boxes = ConcurrentHashMap<String, DoubleArray>()

    override fun deviceOffline(): Boolean = NetworkState.isOffline()

    private fun schedules(): List<Pair<InstalledPack, SchedulePackReader>> =
        OfflineMaps.installed.value.filter { it.hasSchedule }.mapNotNull { pack ->
            OfflineMaps.scheduleFile(pack.id)?.takeIf { it.exists() }?.let { pack to SchedulePackReader(it) }
        }

    override suspend fun board(stopId: String, from: Instant, count: Int, windowSeconds: Int?): StopTimesResponse? = withContext(Dispatchers.IO) {
        for ((pack, reader) in schedules()) {
            val station = runCatching {
                stopId.toIntOrNull()?.let { reader.station(it) } ?: stopId.takeIf { it.startsWith("s-") }?.let { reader.stationByOnestop(it) }
            }.getOrNull() ?: continue
            val (zone, meta) = usable(pack, reader, from)
            val until = from.plusSeconds((windowSeconds ?: DEFAULT_WINDOW_SECONDS).toLong())
            val times = rows(reader, station, zone, from, until, count)
            return@withContext StopTimesResponse(stopTimes = times, place = place(station, zone.id), offlinePack = OfflinePackSource(pack.displayName, meta.built))
        }
        null
    }

    override suspend fun nearby(near: LatLon, radius: Int, count: Int): StopTimesResponse? = withContext(Dispatchers.IO) {
        for ((pack, reader) in schedules()) {
            if (!covers(pack, reader, near)) continue
            val (zone, meta) = usable(pack, reader, Instant.now())
            val dLat = radius / 111_000.0
            val dLon = radius / (111_000.0 * Math.cos(Math.toRadians(near.lat)).coerceAtLeast(0.01))
            val stations = reader.stationsIn(near.lat - dLat, near.lon - dLon, near.lat + dLat, near.lon + dLon)
                .map { it to near.distanceTo(LatLon(it.lat, it.lon)) }
                .filter { it.second <= radius }
                .sortedBy { it.second }
                .take(MAX_NEARBY_STOPS)
                .map { it.first }
            val from = Instant.now()
            val until = from.plusSeconds(DEFAULT_WINDOW_SECONDS.toLong())
            val times = stations.flatMap { rows(reader, it, zone, from, until, count) }.sortedBy { it.departureTime }
            return@withContext StopTimesResponse(
                stopTimes = times,
                stations = stations.map { place(it, zone.id) },
                offlinePack = OfflinePackSource(pack.displayName, meta.built),
            )
        }
        null
    }

    /** The pack's zone, when the pack can answer today; otherwise the reason, in the rider's words. */
    private fun usable(pack: InstalledPack, reader: SchedulePackReader, now: Instant): Pair<ZoneId, SchedulePackMeta> {
        val meta = runCatching { reader.meta() }.getOrNull()
        val zone = meta?.timeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() }
        return when (ScheduleBoard.state(meta, zone?.let { now.atZone(it).toLocalDate() })) {
            ScheduleState.OK -> zone!! to meta!!
            ScheduleState.NEEDS_UPDATE -> throw ApiException(L10n.f("The offline timetable of %@ needs an update. Update it in Settings → Data → Offline maps.", pack.displayName))
            ScheduleState.EXPIRED -> throw ApiException(L10n.f("The offline timetable of %@ has run out. Update it in Settings → Data → Offline maps.", pack.displayName))
            ScheduleState.UNREADABLE -> throw ApiException(L10n.f("The offline timetable of %@ can't be read. Download it again in Settings → Data → Offline maps.", pack.displayName))
        }
    }

    /** A pack covers a point inside its map's box, or, without a map, inside the box of its stations. */
    private fun covers(pack: InstalledPack, reader: SchedulePackReader, at: LatLon): Boolean {
        if (pack.hasMap && pack.minLat != null) return pack.covers(at)
        val box = boxes.getOrPut(pack.id + "|" + pack.scheduleBuiltUtc) { runCatching { reader.stationBox() }.getOrNull() ?: DoubleArray(0) }
        return box.size == 4 && at.lat in box[0]..box[2] && at.lon in box[1]..box[3]
    }

    private fun rows(reader: SchedulePackReader, station: PackStation, zone: ZoneId, from: Instant, until: Instant, count: Int): List<StopTime> {
        val data = reader.boardRows(station.id, ScheduleBoard.serviceDays(from, zone))
        return ScheduleBoard.departures(data.boardings, data.services, data.exceptions, zone, from, until, count)
            .map { stopTime(station, zone.id, it) }
    }

    fun place(station: PackStation, zone: String) = Place(
        name = station.name, stopId = station.id.toString(), lat = station.lat, lon = station.lon, tz = zone,
    )

    /** An offline row: the timetable time only (no estimate), never live. */
    fun stopTime(station: PackStation, zone: String, d: ScheduleDeparture): StopTime {
        val type = ScheduleBoard.routeTypeName(d.routeType)
        return StopTime(
            place = place(station, zone).copy(departure = d.at, scheduledDeparture = d.at),
            mode = TransitGraphMapping.modeOfRouteType(type),
            mapRouteType = type,
            realTime = false,
            headsign = d.direction,
            routeShortName = d.routeName.takeIf { it.isNotEmpty() },
            displayName = d.routeName.takeIf { it.isNotEmpty() },
            tripId = "offline:${d.tripId}",
        )
    }
}
