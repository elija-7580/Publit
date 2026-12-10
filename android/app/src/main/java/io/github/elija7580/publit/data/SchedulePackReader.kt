// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import java.io.File
import java.time.LocalDate

/** A station of a schedule pack. Its id is the map's station number, the same number the app asks boards by. */
data class PackStation(val id: Int, val onestopId: String?, val name: String, val lat: Double, val lon: Double)

/**
 * Reads one country's `schedule.sqlite` (schema 1), opened read-only: nothing is ever written to it. Each call opens and
 * closes the file, so a pack deleted or replaced on the Offline maps screen is never held open.
 */
class SchedulePackReader(private val file: File) {
    private fun <T> open(block: (SQLiteDatabase) -> T): T =
        SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS).use(block)

    fun meta(): SchedulePackMeta = open { db ->
        val values = mutableMapOf<String, String>()
        db.rawQuery("SELECT key, value FROM pack_meta", null).use { c ->
            while (c.moveToNext()) { if (!c.isNull(0) && !c.isNull(1)) values[c.getString(0)] = c.getString(1) }
        }
        SchedulePackMeta.of(values)
    }

    fun station(id: Int): PackStation? = open { db ->
        db.rawQuery("SELECT id, onestop_id, name, lat, lon FROM station WHERE id = ?", arrayOf(id.toString())).use { c ->
            if (c.moveToFirst()) station(c) else null
        }
    }

    fun stationByOnestop(onestopId: String): PackStation? = open { db ->
        db.rawQuery("SELECT id, onestop_id, name, lat, lon FROM station WHERE onestop_id = ? LIMIT 1", arrayOf(onestopId)).use { c ->
            if (c.moveToFirst()) station(c) else null
        }
    }

    /** The stations in a box (the caller keeps those within its radius). */
    fun stationsIn(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, limit: Int = 500): List<PackStation> = open { db ->
        db.rawQuery(
            "SELECT id, onestop_id, name, lat, lon FROM station WHERE lat BETWEEN ? AND ? AND lon BETWEEN ? AND ? LIMIT $limit",
            arrayOf(minLat.toString(), maxLat.toString(), minLon.toString(), maxLon.toString()),
        ).use { c -> buildList { while (c.moveToNext()) add(station(c)) } }
    }

    /** The box of all the pack's stations, or null for an empty pack. */
    fun stationBox(): DoubleArray? = open { db ->
        db.rawQuery("SELECT MIN(lat), MIN(lon), MAX(lat), MAX(lon) FROM station", null).use { c ->
            if (c.moveToFirst() && !c.isNull(0)) doubleArrayOf(c.getDouble(0), c.getDouble(1), c.getDouble(2), c.getDouble(3)) else null
        }
    }

    /** Everything one station's board needs: its boardings, their services and the exceptions on [dates]. */
    data class BoardRows(
        val boardings: List<ScheduleBoarding>,
        val services: Map<Long, ScheduleService>,
        val exceptions: Map<Pair<Long, Int>, Boolean>,
    )

    fun boardRows(stationId: Int, dates: List<LocalDate>): BoardRows = open { db ->
        val hasTimepoint = columns(db, "pattern_stop").contains("timepoint")
        val hasUnconfirmed = columns(db, "trip").contains("unconfirmed")

        class Stop(val patternId: Long, val seq: Int, val dep: Int, val exact: Boolean, val short: String?, val long: String?, val type: Int, val headsign: String?)
        val stops = db.rawQuery(
            "SELECT ps.pattern_id, ps.seq, ps.dep_offset, ${if (hasTimepoint) "ps.timepoint" else "1"}, " +
                "r.short_name, r.long_name, r.route_type, p.headsign " +
                "FROM pattern_stop ps JOIN pattern p ON p.id = ps.pattern_id JOIN route r ON r.id = p.route_id " +
                "WHERE ps.place_id = ? AND ps.is_station = 1 AND (ps.pickup IS NULL OR ps.pickup <> 1)",
            arrayOf(stationId.toString()),
        ).use { c ->
            buildList {
                while (c.moveToNext()) add(Stop(c.getLong(0), c.getInt(1), c.getInt(2), c.isNull(3) || c.getInt(3) != 0,
                    c.str(4), c.str(5), c.getInt(6), c.str(7)))
            }
        }
        if (stops.isEmpty()) return@open BoardRows(emptyList(), emptyMap(), emptyMap())
        val patternIds = stops.map { it.patternId }.distinct()

        class End(val seq: Int, val key: String, val name: String?)
        val first = HashMap<Long, End>()
        val last = HashMap<Long, End>()
        for (chunk in patternIds.chunked(CHUNK)) {
            db.rawQuery(
                "SELECT ps.pattern_id, ps.seq, ps.place_id, ps.is_station, COALESCE(s.name, l.name) " +
                    "FROM pattern_stop ps LEFT JOIN station s ON ps.is_station = 1 AND s.id = ps.place_id " +
                    "LEFT JOIN place_label l ON ps.is_station = 0 AND l.id = ps.place_id " +
                    "WHERE ps.pattern_id IN (${chunk.joinToString(",")})",
                null,
            ).use { c ->
                while (c.moveToNext()) {
                    val end = End(c.getInt(1), "${c.getLong(2)}:${c.getInt(3)}", c.str(4))
                    val id = c.getLong(0)
                    if (first[id]?.let { end.seq < it.seq } != false) first[id] = end
                    if (last[id]?.let { end.seq > it.seq } != false) last[id] = end
                }
            }
        }

        class Trip(val id: Long, val serviceId: Long, val start: Int, val unconfirmed: Boolean)
        val trips = HashMap<Long, MutableList<Trip>>()
        for (chunk in patternIds.chunked(CHUNK)) {
            db.rawQuery(
                "SELECT id, pattern_id, service_id, start_time, ${if (hasUnconfirmed) "unconfirmed" else "0"} FROM trip " +
                    "WHERE pattern_id IN (${chunk.joinToString(",")})",
                null,
            ).use { c ->
                while (c.moveToNext()) {
                    trips.getOrPut(c.getLong(1)) { mutableListOf() } += Trip(c.getLong(0), c.getLong(2), c.getInt(3), !c.isNull(4) && c.getInt(4) != 0)
                }
            }
        }

        val boardings = buildList {
            for (s in stops) {
                val f = first[s.patternId] ?: continue
                val l = last[s.patternId] ?: continue
                for (t in trips[s.patternId].orEmpty()) add(ScheduleBoarding(
                    tripId = t.id, serviceId = t.serviceId, startTime = t.start, depOffset = s.dep, seq = s.seq,
                    firstSeq = f.seq, lastSeq = l.seq, routeShortName = s.short, routeLongName = s.long, routeType = s.type,
                    headsign = s.headsign, firstName = f.name, lastName = l.name, loop = f.key == l.key,
                    exactTime = s.exact, unconfirmed = t.unconfirmed,
                ))
            }
        }

        val serviceIds = boardings.map { it.serviceId }.distinct()
        val services = HashMap<Long, ScheduleService>()
        val exceptions = HashMap<Pair<Long, Int>, Boolean>()
        val days = dates.map { ScheduleBoard.ymd(it) }
        for (chunk in serviceIds.chunked(CHUNK)) {
            val ids = chunk.joinToString(",")
            db.rawQuery("SELECT id, mask, start_date, end_date FROM service WHERE id IN ($ids)", null).use { c ->
                while (c.moveToNext()) services[c.getLong(0)] = ScheduleService(c.getLong(0), c.getInt(1), c.getInt(2), c.getInt(3))
            }
            if (days.isNotEmpty()) db.rawQuery(
                "SELECT service_id, date, added FROM service_exception WHERE service_id IN ($ids) AND date IN (${days.joinToString(",")})",
                null,
            ).use { c -> while (c.moveToNext()) exceptions[c.getLong(0) to c.getInt(1)] = c.getInt(2) != 0 }
        }
        BoardRows(boardings, services, exceptions)
    }

    private fun columns(db: SQLiteDatabase, table: String): Set<String> =
        db.rawQuery("PRAGMA table_info($table)", null).use { c ->
            val name = c.getColumnIndex("name")
            buildSet { while (c.moveToNext()) add(c.getString(name)) }
        }

    private fun station(c: Cursor) = PackStation(c.getInt(0), c.str(1), c.getString(2) ?: "", c.getDouble(3), c.getDouble(4))

    private fun Cursor.str(i: Int): String? = if (isNull(i)) null else getString(i)

    companion object {
        /** Ids per IN list, well under SQLite's limit of variables and statement length. */
        private const val CHUNK = 400
    }
}
