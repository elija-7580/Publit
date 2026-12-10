// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import java.time.Instant
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneOffset

/**
 * One country of the map's offline catalogue (`GET map/packs`), as the server sends it (camelCase). A country lists its map
 * file (`{id}.pmtiles`) and, when [scheduleEnabled], its timetable (`schedule.sqlite`). Built times are event times (UTC);
 * the server may send them without a zone, which is read as UTC, and a country whose pack was never built sends the year 1.
 */
@Serializable
data class MapPackEntry(
    val id: String,
    val displayName: String = "",
    val sizeBytes: Long? = null,
    val builtUtc: String? = null,
    val packVersion: Int? = null,
    val mapEnabled: Boolean = false,
    val hasRouting: Boolean = false,
    val scheduleEnabled: Boolean = false,
    val scheduleSizeBytes: Long? = null,
    val scheduleBuiltUtc: String? = null,
    val scheduleSha256: String? = null,
    val countryId: Int? = null,
) {
    val mapBuilt: Instant? get() = MapPacks.instant(builtUtc)
    val scheduleBuilt: Instant? get() = MapPacks.instant(scheduleBuiltUtc)

    /** The map file can be fetched: switched on, built, and in a container layout this build reads. */
    val mapDownloadable: Boolean
        get() = mapEnabled && (sizeBytes ?: 0) > 0 && packVersion == MapPacks.SUPPORTED_PACK_VERSION && mapBuilt != null

    /** The timetable can be fetched: switched on and built. */
    val scheduleDownloadable: Boolean
        get() = scheduleEnabled && (scheduleSizeBytes ?: 0) > 0 && scheduleBuilt != null
}

/** The server's short-lived download link (`map/packs/{id}/link`, `…/schedule-link`). */
@Serializable
data class MapPackLink(val url: String, val expiresUtc: String? = null)

/**
 * What is on the phone for one country (`pack.json` beside the files). The built times and the hash are the catalogue's,
 * copied at install, so an update is the catalogue saying something newer. The box is read from the map file's own header.
 */
@Serializable
data class InstalledPack(
    val id: String,
    val displayName: String,
    val packVersion: Int? = null,
    val mapBuiltUtc: String? = null,
    val mapSizeBytes: Long? = null,
    val scheduleBuiltUtc: String? = null,
    val scheduleSizeBytes: Long? = null,
    val scheduleSha256: String? = null,
    val minLat: Double? = null,
    val minLon: Double? = null,
    val maxLat: Double? = null,
    val maxLon: Double? = null,
) {
    val hasMap: Boolean get() = mapSizeBytes != null
    val hasSchedule: Boolean get() = scheduleSizeBytes != null
    val mapBuilt: Instant? get() = MapPacks.instant(mapBuiltUtc)
    val scheduleBuilt: Instant? get() = MapPacks.instant(scheduleBuiltUtc)
    val bytes: Long get() = (mapSizeBytes ?: 0) + (scheduleSizeBytes ?: 0)

    /** True when the point lies in the map's box (a pack without a map, or without a box, covers nothing on the map). */
    fun covers(at: LatLon): Boolean {
        val s = minLat ?: return false; val w = minLon ?: return false
        val n = maxLat ?: return false; val e = maxLon ?: return false
        return at.lat in s..n && at.lon in w..e
    }
}

enum class PackPart { MAP, SCHEDULE }

/** Where a country stands on this phone, for its row on the Offline maps screen. */
enum class PackStatus { NOT_AVAILABLE, AVAILABLE, INSTALLED, UPDATE_AVAILABLE }

/** The catalogue, update detection and the install rules, as pure functions (tested without a device). */
object MapPacks {
    /** The only container layout this build reads; a newer one is offered as "not available", never misread. */
    const val SUPPORTED_PACK_VERSION = 1

    /** The catalogue's JSON (a bare list). Anything else throws: the screen then says the list could not be loaded. */
    fun parseCatalogue(json: String): List<MapPackEntry> =
        apiJson.decodeFromString(ListSerializer(MapPackEntry.serializer()), json).filter { it.id.isNotBlank() && safeId(it.id) }

    /** A server time as an instant: with a zone as given, without one as UTC; the year-1 "never built" and junk are null. */
    fun instant(text: String?): Instant? {
        val t = text?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val at = runCatching { OffsetDateTime.parse(t).toInstant() }.getOrNull()
            ?: runCatching { LocalDateTime.parse(t).toInstant(ZoneOffset.UTC) }.getOrNull()
            ?: return null
        return at.takeIf { it.isAfter(Instant.parse("2000-01-01T00:00:00Z")) }
    }

    /** A pack id is a folder and a file name: lower-case letters, digits, '-' and '_' only, never a path. */
    fun safeId(id: String): Boolean = Regex("^[a-z0-9][a-z0-9_-]{0,63}$").matches(id)

    /**
     * The parts to download now. The map when this platform shows maps ([wantsMap]), the catalogue offers it and the phone has
     * none, an older build or another container version. The timetable when offered and the phone has none, or the catalogue's
     * hash differs (both known), or, without a hash to compare, the catalogue's is built later.
     */
    fun partsToDownload(entry: MapPackEntry, installed: InstalledPack?, wantsMap: Boolean = true): Set<PackPart> {
        val parts = mutableSetOf<PackPart>()
        if (wantsMap && entry.mapDownloadable) {
            val have = installed?.takeIf { it.hasMap }
            val built = have?.mapBuilt
            if (have == null || built == null || built.isBefore(entry.mapBuilt) || have.packVersion != entry.packVersion) parts += PackPart.MAP
        }
        if (entry.scheduleDownloadable) {
            val have = installed?.takeIf { it.hasSchedule }
            val newHash = entry.scheduleSha256?.trim()?.takeIf { it.isNotEmpty() }
            val oldHash = have?.scheduleSha256?.trim()?.takeIf { it.isNotEmpty() }
            val needed = when {
                have == null -> true
                newHash != null && oldHash != null -> !newHash.equals(oldHash, ignoreCase = true)
                else -> have.scheduleBuilt?.isBefore(entry.scheduleBuilt) ?: true
            }
            if (needed) parts += PackPart.SCHEDULE
        }
        return parts
    }

    /** A country's row: not installed (offered or not), installed, or installed with something newer in the catalogue. */
    fun status(entry: MapPackEntry?, installed: InstalledPack?, wantsMap: Boolean = true): PackStatus = when {
        installed == null && entry == null -> PackStatus.NOT_AVAILABLE
        installed == null -> if ((wantsMap && entry!!.mapDownloadable) || entry!!.scheduleDownloadable) PackStatus.AVAILABLE else PackStatus.NOT_AVAILABLE
        entry == null -> PackStatus.INSTALLED
        partsToDownload(entry, installed, wantsMap).isNotEmpty() -> PackStatus.UPDATE_AVAILABLE
        else -> PackStatus.INSTALLED
    }

    /** The bytes a download of [parts] brings, from the catalogue. */
    fun downloadBytes(entry: MapPackEntry, parts: Set<PackPart>): Long =
        (if (PackPart.MAP in parts) entry.sizeBytes ?: 0 else 0) + (if (PackPart.SCHEDULE in parts) entry.scheduleSizeBytes ?: 0 else 0)

    /**
     * What is installed after a download of [parts]: the downloaded parts take the catalogue's facts, the others keep the
     * phone's. [bounds] is the new map file's box (null keeps the old box).
     */
    fun installed(entry: MapPackEntry, old: InstalledPack?, parts: Set<PackPart>, bounds: PmtilesBounds?): InstalledPack {
        val map = PackPart.MAP in parts
        val schedule = PackPart.SCHEDULE in parts
        return InstalledPack(
            id = entry.id,
            displayName = entry.displayName.ifBlank { old?.displayName ?: entry.id },
            packVersion = if (map) entry.packVersion else old?.packVersion,
            mapBuiltUtc = if (map) entry.builtUtc else old?.mapBuiltUtc,
            mapSizeBytes = if (map) entry.sizeBytes else old?.mapSizeBytes,
            scheduleBuiltUtc = if (schedule) entry.scheduleBuiltUtc else old?.scheduleBuiltUtc,
            scheduleSizeBytes = if (schedule) entry.scheduleSizeBytes else old?.scheduleSizeBytes,
            scheduleSha256 = if (schedule) entry.scheduleSha256 else old?.scheduleSha256,
            minLat = if (map && bounds != null) bounds.minLat else old?.minLat,
            minLon = if (map && bounds != null) bounds.minLon else old?.minLon,
            maxLat = if (map && bounds != null) bounds.maxLat else old?.maxLat,
            maxLon = if (map && bounds != null) bounds.maxLon else old?.maxLon,
        )
    }
}

/** The box and zoom range in a PMTiles v3 header. */
data class PmtilesBounds(val minZoom: Int, val maxZoom: Int, val minLon: Double, val minLat: Double, val maxLon: Double, val maxLat: Double)

/** The result of checking a finished download. */
enum class PackCheck { OK, INCOMPLETE, DAMAGED }

/** Checks of a downloaded file before it is moved into place. A file that fails is never shown as installed. */
object MapPackValidation {
    /** Bytes of a PMTiles header needed to read its box. */
    const val HEADER_BYTES = 127

    /** The size must be the catalogue's; a catalogue without a size cannot be checked here (the hash or header then decides). */
    fun size(actual: Long, expected: Long?): PackCheck =
        if (expected == null || expected <= 0 || actual == expected) PackCheck.OK else PackCheck.INCOMPLETE

    /** The SHA-256 (hex) must be the catalogue's when it gives one; case is ignored. */
    fun sha256(actualHex: String, expectedHex: String?): PackCheck {
        val want = expectedHex?.trim()?.takeIf { it.isNotEmpty() } ?: return PackCheck.OK
        return if (actualHex.trim().equals(want, ignoreCase = true)) PackCheck.OK else PackCheck.DAMAGED
    }

    fun hex(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }

    /**
     * The PMTiles v3 header: magic "PMTiles", version 3, then (little-endian) min zoom at 100, max zoom at 101, and the box as
     * degrees × 10⁷ at 102 (west), 106 (south), 110 (east), 114 (north). Anything else (a cut file, another file, another
     * version) is null.
     */
    fun pmtilesHeader(prefix: ByteArray): PmtilesBounds? {
        if (prefix.size < HEADER_BYTES) return null
        if (String(prefix, 0, 7, Charsets.US_ASCII) != "PMTiles" || prefix[7].toInt() != 3) return null
        val minZoom = prefix[100].toInt() and 0xff
        val maxZoom = prefix[101].toInt() and 0xff
        if (minZoom > maxZoom || maxZoom > 24) return null
        fun coord(at: Int): Double {
            val v = (prefix[at].toInt() and 0xff) or ((prefix[at + 1].toInt() and 0xff) shl 8) or
                ((prefix[at + 2].toInt() and 0xff) shl 16) or ((prefix[at + 3].toInt() and 0xff) shl 24)
            return v / 10_000_000.0
        }
        val west = coord(102); val south = coord(106); val east = coord(110); val north = coord(114)
        if (west < -180 || east > 180 || south < -90 || north > 90 || west >= east || south >= north) return null
        return PmtilesBounds(minZoom, maxZoom, west, south, east, north)
    }
}

/**
 * When the downloaded packs are used. Only when the phone is really offline: a failed request alone is not proof (the server
 * may be down, or one call may have timed out), so then the error is shown with Retry, never the pack (Sherlane's fallback
 * rule). Offline, a stop the packs hold is read from them, and one they do not hold says so, never an empty list.
 */
object OfflineDecision {
    enum class Board { SHOW_ERROR, USE_PACK, NO_PACK }

    fun board(failedWithoutAnswer: Boolean, deviceOffline: Boolean, packHolds: Boolean): Board = when {
        !failedWithoutAnswer || !deviceOffline -> Board.SHOW_ERROR
        packHolds -> Board.USE_PACK
        else -> Board.NO_PACK
    }

    /** The map is drawn from the packs only offline, and only when one has a map file. */
    fun useOfflineMap(deviceOffline: Boolean, packs: List<InstalledPack>): Boolean = deviceOffline && packs.any { it.hasMap }

    /** The pack whose map covers [at], if any (the first in the list). */
    fun covering(packs: List<InstalledPack>, at: LatLon?): InstalledPack? = at?.let { p -> packs.firstOrNull { it.hasMap && it.covers(p) } }
}
