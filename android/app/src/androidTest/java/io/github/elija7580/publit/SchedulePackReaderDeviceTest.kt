// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import android.database.sqlite.SQLiteDatabase
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.github.elija7580.publit.data.ScheduleBoard
import io.github.elija7580.publit.data.SchedulePackReader
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * The offline timetable reader against a tiny `schedule.sqlite` built here in schema 1 (as TransitGraph's schedule pack builder
 * writes it). Runs on a device or emulator, where Android's SQLite is.
 */
@RunWith(AndroidJUnit4::class)
class SchedulePackReaderDeviceTest {
    private fun tinyPack(): File {
        val file = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "tiny-schedule.sqlite")
        file.delete()
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            listOf(
                "CREATE TABLE pack_meta(key TEXT PRIMARY KEY, value TEXT)",
                "CREATE TABLE station(id INTEGER PRIMARY KEY, onestop_id TEXT, name TEXT, lat REAL, lon REAL)",
                "CREATE TABLE place_label(id INTEGER PRIMARY KEY, name TEXT)",
                "CREATE TABLE route(id INTEGER PRIMARY KEY, short_name TEXT, long_name TEXT, route_type INTEGER)",
                "CREATE TABLE pattern(id INTEGER PRIMARY KEY, route_id INTEGER, headsign TEXT, stop_count INTEGER)",
                "CREATE TABLE pattern_stop(pattern_id INTEGER, seq INTEGER, place_id INTEGER, is_station INTEGER, arr_offset INTEGER, " +
                    "dep_offset INTEGER, pickup INTEGER, dropoff INTEGER, timepoint INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(pattern_id, seq)) WITHOUT ROWID",
                "CREATE TABLE service(id INTEGER PRIMARY KEY, mask INTEGER, start_date INTEGER, end_date INTEGER)",
                "CREATE TABLE service_exception(service_id INTEGER, date INTEGER, added INTEGER)",
                "CREATE TABLE trip(id INTEGER PRIMARY KEY, pattern_id INTEGER, service_id INTEGER, start_time INTEGER, unconfirmed INTEGER DEFAULT 0)",
                "INSERT INTO pack_meta VALUES ('schema_version','1'),('country_iso','HR'),('built_utc','2026-12-08T02:00:00Z')," +
                    "('window_start','2026-12-08'),('window_end','2027-01-07'),('time_zone','Europe/Zagreb')",
                "INSERT INTO station VALUES (10,'s-u2-a','Trg',45.81,15.97),(11,'s-u2-b','Savski most',45.78,15.95)",
                "INSERT INTO place_label VALUES (-5,'Ljubljana')",
                "INSERT INTO route VALUES (1,'14','',0)",
                "INSERT INTO pattern VALUES (1,1,'Savski most',3)",
                // Trg, Savski most (its time approximate, timepoint 0), then a stop abroad named by a place label.
                "INSERT INTO pattern_stop VALUES (1,0,10,1,0,0,0,0,1),(1,1,11,1,600,600,0,0,0),(1,2,-5,0,1200,1200,0,0,1)",
                "INSERT INTO service VALUES (1,127,20261201,20270131)",
                "INSERT INTO service_exception VALUES (1,20261225,0)",
                "INSERT INTO trip VALUES (100,1,1,${8 * 3600},0),(101,1,1,${9 * 3600},1)",
            ).forEach { db.execSQL(it) }
        }
        return file
    }

    @Test fun readsMetaStationsAndABoard() {
        val reader = SchedulePackReader(tinyPack())
        val meta = reader.meta()
        assertEquals("1", meta.schemaVersion)
        assertEquals("Europe/Zagreb", meta.timeZone)
        assertEquals(LocalDate.of(2027, 1, 7), meta.windowEnd)
        assertEquals("Trg", reader.station(10)?.name)
        assertEquals(11, reader.stationByOnestop("s-u2-b")?.id)
        assertNull(reader.station(99))
        assertEquals(2, reader.stationsIn(45.0, 15.0, 46.0, 16.0).size)
        assertNotNull(reader.stationBox())

        val zone = ZoneId.of("Europe/Zagreb")
        val from = Instant.parse("2026-12-10T06:00:00Z") // 07:00 in Zagreb
        val rows = reader.boardRows(11, ScheduleBoard.serviceDays(from, zone))
        val out = ScheduleBoard.departures(rows.boardings, rows.services, rows.exceptions, zone, from, from.plusSeconds(4 * 3600), 10)
        assertEquals(listOf(100L, 101L), out.map { it.tripId })
        assertEquals(Instant.parse("2026-12-10T07:10:00Z"), out[0].at)
        assertEquals("Trg → Ljubljana", out[0].direction)
        assertEquals(true, out[0].approximate)
        assertEquals(true, out[1].unconfirmed)

        // Christmas is removed by an exception.
        val xmas = Instant.parse("2026-12-25T06:00:00Z")
        val none = reader.boardRows(11, ScheduleBoard.serviceDays(xmas, zone))
        assertEquals(0, ScheduleBoard.departures(none.boardings, none.services, none.exceptions, zone, xmas, xmas.plusSeconds(4 * 3600), 10).size)
    }
}
