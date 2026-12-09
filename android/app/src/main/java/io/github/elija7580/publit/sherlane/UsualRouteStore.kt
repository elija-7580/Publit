// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import io.github.elija7580.publit.data.Itinerary
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.util.UUID

/**
 * A usual route kept on this phone (owner, 2026-12-09): it works signed out, and is copied to and from the account (a journey of kind
 * `usual`) when signed in. [id] is a lowercase UUID, the account copy's client id. [accountId] is the account journey's id once the
 * copy exists; it is cleared on sign-out, so another account never gets this phone's ids.
 */
@Serializable
data class UsualRoute(
    val id: String,
    val name: String,
    val legs: List<RouteLeg>,
    val schedule: UsualSchedule? = null,
    val priceSnapshot: JourneyPrice? = null,
    val accountId: Int? = null,
    val createdAt: String = "",
) {
    /** The first transit leg (the one whose zone and line the checks use), else the first leg. */
    val firstTransit: RouteLeg? get() = legs.firstOrNull { it.isTransit } ?: legs.firstOrNull()

    /** The route's zone: the first transit leg's boarding zone. Null when it has none; nothing is guessed. */
    val zone: ZoneId? get() = firstTransit?.fromTimeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() }

    /** The planned time from the first departure to the last arrival (zero when the times cannot be read). */
    val duration: Duration get() {
        val start = legs.firstOrNull()?.startTime?.let { runCatching { Instant.parse(it) }.getOrNull() }
        val end = legs.lastOrNull()?.endTime?.let { runCatching { Instant.parse(it) }.getOrNull() }
        return if (start == null || end == null || end.isBefore(start)) Duration.ZERO else Duration.between(start, end)
    }

    /** The timing of the phone's checks, or null when there are none (no schedule, notify off, no zone). */
    val timing: UsualTiming? get() = schedule?.let {
        UsualRouteRules.timingOf(it.days, it.leaveAt, it.leadMinutes, it.notify, zone, duration)
    }

    /** "Tram 2 → Bus 109 · Savski most → Jarun". */
    val summary: String get() {
        val transit = legs.filter { it.isTransit }
        return UsualRouteRules.summary(transit.map { UsualRouteRules.lineLabel(it) },
            transit.firstOrNull()?.let { it.fromStopName ?: it.fromName }, transit.lastOrNull()?.let { it.toStopName ?: it.toName })
    }

    companion object {
        fun newId(): String = UUID.randomUUID().toString().lowercase()

        /** A usual route made from a planned or saved trip. Null when the trip has no transit leg (nothing to check). */
        fun from(itinerary: Itinerary, name: String, now: Instant = Instant.now()): UsualRoute? {
            val legs = RouteLegs.fromLegs(itinerary.legs).take(RouteLegs.MAX_LEGS)
            if (legs.none { it.isTransit }) return null
            return UsualRoute(newId(), name.trim(), legs, createdAt = now.toString())
        }
    }
}

/** What the phone keeps: the routes, and the account copies deleted here whose delete has not reached the account yet. */
@Serializable
private data class UsualRouteFile(val routes: List<UsualRoute> = emptyList(), val pendingDeletes: List<Int> = emptyList())

/** The usual routes on this phone, at most [UsualRouteRules.MAX_ROUTES], kept in `usual-routes.json`. */
class UsualRouteStore(dir: File) {
    private val file = File(dir, "usual-routes.json")
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
    private val _routes: MutableStateFlow<List<UsualRoute>>
    private var pending: List<Int>

    init {
        val read = runCatching { json.decodeFromString(UsualRouteFile.serializer(), file.readText()) }
            .onFailure { if (file.exists()) Log.w("UsualRouteStore", "usual routes not read: ${it.javaClass.simpleName}") }
            .getOrNull() ?: UsualRouteFile()
        _routes = MutableStateFlow(read.routes)
        pending = read.pendingDeletes
    }

    val routes: StateFlow<List<UsualRoute>> get() = _routes.asStateFlow()

    fun route(id: String): UsualRoute? = _routes.value.firstOrNull { it.id == id }

    val pendingDeletes: List<Int> @Synchronized get() = pending

    /** Adds a route. False at the limit (nothing is dropped to make room). */
    @Synchronized fun add(route: UsualRoute): Boolean {
        if (_routes.value.size >= UsualRouteRules.MAX_ROUTES) return false
        write(_routes.value + route, pending)
        return true
    }

    @Synchronized fun update(id: String, change: (UsualRoute) -> UsualRoute) =
        write(_routes.value.map { if (it.id == id) change(it) else it }, pending)

    /** Removes a route. Its account copy, if any, is remembered for the account's delete until [deleteReached]. */
    @Synchronized fun remove(id: String) {
        val gone = route(id) ?: return
        write(_routes.value.filter { it.id != id }, gone.accountId?.let { pending + it } ?: pending)
    }

    @Synchronized fun deleteReached(accountId: Int) = write(_routes.value, pending - accountId)

    /** Applies a sign-in merge: links, downloads (never past the limit). */
    @Synchronized fun applyMerge(links: Map<String, Int>, downloads: List<UsualRoute>) {
        val linked = _routes.value.map { r -> links[r.id]?.let { r.copy(accountId = it) } ?: r }
        val room = (UsualRouteRules.MAX_ROUTES - linked.size).coerceAtLeast(0)
        write(linked + downloads.filter { d -> linked.none { it.id == d.id } }.take(room), pending)
    }

    /** Sign-out: forgets which account copy each route has; the routes stay on the phone. */
    @Synchronized fun forgetAccount() = write(_routes.value.map { it.copy(accountId = null) }, emptyList())

    private fun write(list: List<UsualRoute>, deletes: List<Int>) {
        _routes.value = list
        pending = deletes
        runCatching {
            val tmp = File(file.parentFile, file.name + ".tmp")
            tmp.writeText(json.encodeToString(UsualRouteFile.serializer(), UsualRouteFile(list, deletes)))
            if (!tmp.renameTo(file)) { file.delete(); tmp.renameTo(file) }
        }.onFailure { Log.w("UsualRouteStore", "usual routes not written: ${it.javaClass.simpleName}") }
    }
}

/** The plan of a sign-in merge (pure): which device routes to upload, which account routes to download, which are the same. */
data class UsualMergePlan(
    val upload: List<UsualRoute>,
    val download: List<UsualRoute>,
    /** Device route id → account journey id, for the routes both sides hold. */
    val links: Map<String, Int>,
    /** Device routes not uploaded because the account already holds [UsualRouteRules.MAX_ROUTES]. */
    val notUploaded: Int,
    /** Account routes not downloaded because the phone already holds [UsualRouteRules.MAX_ROUTES]. */
    val notDownloaded: Int,
)

/**
 * The sign-in merge of usual routes (owner, 2026-12-09): the phone's routes the account lacks are uploaded, the account's routes the
 * phone lacks are downloaded, and neither side ever holds more than ten. A route is the same on both sides when the account copy's
 * client id is the phone route's id. An account copy the phone deleted (still waiting in [pendingDeletes]) is not downloaded again.
 */
object UsualRouteMerge {
    fun plan(device: List<UsualRoute>, account: List<JourneyDto>, pendingDeletes: List<Int> = emptyList(),
             newId: () -> String = UsualRoute::newId): UsualMergePlan {
        val usual = account.filter { it.kind == JourneyKind.USUAL && it.id !in pendingDeletes }
        val byClient = usual.mapNotNull { j -> j.clientId?.lowercase()?.let { it to j } }.toMap()
        val links = LinkedHashMap<String, Int>()
        val matched = HashSet<Int>()
        for (r in device) {
            val j = byClient[r.id.lowercase()] ?: usual.firstOrNull { it.id == r.accountId && r.accountId != null }
            if (j != null && matched.add(j.id)) links[r.id] = j.id
        }
        val missingOnAccount = device.filter { it.id !in links }
        val accountRoom = (UsualRouteRules.MAX_ROUTES - usual.size).coerceAtLeast(0)
        val upload = missingOnAccount.take(accountRoom)
        val missingOnDevice = usual.filter { it.id !in matched }
        val deviceRoom = (UsualRouteRules.MAX_ROUTES - device.size).coerceAtLeast(0)
        val usedIds = device.map { it.id.lowercase() }.toMutableSet()
        val download = missingOnDevice.take(deviceRoom).map { j ->
            val clientId = j.clientId?.lowercase()?.takeIf { id -> runCatching { UUID.fromString(id) }.isSuccess && id !in usedIds }
            val id = clientId ?: newId()
            usedIds += id
            UsualRoute(id, j.name, j.routeLegs, j.usualSchedule, j.priceSnapshot, accountId = j.id, createdAt = j.createdAt)
        }
        return UsualMergePlan(upload, download, links, missingOnAccount.size - upload.size, missingOnDevice.size - download.size)
    }
}
