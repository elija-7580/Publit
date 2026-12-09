// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import android.util.Log
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ApiMessages
import io.github.elija7580.publit.data.ApiProblem
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.data.SherlaneClient
import io.github.elija7580.publit.data.TransitGraphClient
import io.github.elija7580.publit.data.TripStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import java.net.URLEncoder

private const val TAG = "AccountSync"

/** `GET stations/resolve` row: what an id names now on the map. */
@Serializable
private data class ResolvedId(val id: String = "", val status: String = "", val globalId: String? = null)

/**
 * The optional account's copy of what this phone keeps (owner, 2026-12-09). The phone's stores stay the source the app reads, signed in
 * or out; signed in, they are copied to and from the account:
 * - usual routes: merged once per sign-in and app start ([UsualRouteMerge]), then each save, edit and delete is copied;
 * - favourite stops: the account's stops are added here, this phone's stops are added there, and a stop removed here leaves the account;
 * - saved trips: the trips the account lacks are pushed (as a3ccb62), and the account's dated trips from other phones are listed.
 * A failed copy never changes the phone's data; it is said on the account section ([problem]) with Try again, and logged.
 */
object AccountSync {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val lock = Mutex()
    private val _problem = MutableStateFlow<String?>(null)
    private val _syncing = MutableStateFlow(false)
    private val _accountTrips = MutableStateFlow<List<JourneyDto>>(emptyList())
    private val _note = MutableStateFlow<String?>(null)
    @Volatile private var applyingFromAccount = false
    @Volatile private var started = false

    /** Why the last copy failed, as the rider's sentence; null when it worked (or nothing was asked). */
    val problem: StateFlow<String?> = _problem.asStateFlow()
    val syncing: StateFlow<Boolean> = _syncing.asStateFlow()
    /** The account's dated trips that are not saved on this phone (made on another phone). */
    val accountTrips: StateFlow<List<JourneyDto>> = _accountTrips.asStateFlow()
    /** A fact about the last merge worth saying (a limit that kept routes apart), or null. */
    val note: StateFlow<String?> = _note.asStateFlow()

    private lateinit var appContext: Context
    private lateinit var usual: UsualRouteStore
    private lateinit var favorites: FavoritesStore
    private lateinit var trips: TripStore

    /** Once, at launch: follows the sign-in state and the phone's saved stops. */
    fun start(context: Context, usualRoutes: UsualRouteStore, favoritesStore: FavoritesStore, tripStore: TripStore) {
        if (started) return
        started = true
        appContext = context.applicationContext
        usual = usualRoutes
        favorites = favoritesStore
        trips = tripStore
        scope.launch {
            SherlaneAuth.state.collect { state ->
                when (state) {
                    is AuthState.SignedIn -> syncNow()
                    AuthState.SignedOut -> {
                        usual.forgetAccount()
                        _accountTrips.value = emptyList()
                        _problem.value = null
                        _note.value = null
                    }
                }
            }
        }
        scope.launch {
            var before: Set<String>? = null
            favorites.state.map { s -> s.stops.mapNotNull { it.stopId }.toSet() }.distinctUntilChanged().collect { now ->
                val was = before
                before = now
                if (was == null || applyingFromAccount || SherlaneAuth.state.value !is AuthState.SignedIn) return@collect
                val removed = was - now
                val added = now - was
                if (removed.isEmpty() && added.isEmpty()) return@collect
                try {
                    lock.withLock {
                        removed.forEach { removeStop(it) }
                        added.forEach { stopId -> favorites.state.value.stops.firstOrNull { it.stopId == stopId }?.let { addStop(it) } }
                    }
                    _problem.value = null
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "stop not copied: ${e.javaClass.simpleName}")
                    _problem.value = problemText(e)
                }
            }
        }
    }

    /** Copies both ways now (sign-in, app start, Try again). Does nothing signed out. */
    fun syncNow() {
        if (!started) return
        scope.launch { syncAll() }
    }

    private suspend fun syncAll() {
        if (SherlaneAuth.state.value !is AuthState.SignedIn) return
        lock.withLock {
            _syncing.value = true
            var failure: Exception? = null
            for (step in listOf<suspend () -> Unit>({ syncUsualRoutes() }, { syncStops() }, { syncTrips() })) {
                try {
                    step()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "sync step failed: ${e.javaClass.simpleName}")
                    if (failure == null) failure = e
                }
            }
            _problem.value = failure?.let { problemText(it) }
            _syncing.value = false
        }
    }

    private fun problemText(e: Exception): String =
        ApiMessages.of(e, L10n.t("Couldn't sync with your account just now. What is on this phone is unchanged."))

    // Usual routes

    private suspend fun syncUsualRoutes() {
        // Deletes made on this phone that have not reached the account yet go first.
        for (id in usual.pendingDeletes) {
            try {
                SherlaneJourneys.delete(id)
                usual.deleteReached(id)
            } catch (e: ApiProblem) {
                if (e.status == 404) usual.deleteReached(id) else throw e
            }
        }
        val account = SherlaneJourneys.list(usual = true)
        val plan = UsualRouteMerge.plan(usual.routes.value, account, usual.pendingDeletes)
        usual.applyMerge(plan.links, plan.download)
        for (route in plan.upload) {
            val created = SherlaneJourneys.create(createBody(route))
            usual.update(route.id) { it.copy(accountId = created.id) }
        }
        _note.value = when {
            plan.notUploaded > 0 || plan.notDownloaded > 0 ->
                L10n.t("Some usual routes stay only on this phone or only on your account: each keeps up to 10 usual routes")
            else -> null
        }
        UsualRouteAlarms.syncAll(appContext, usual.routes.value)
    }

    private fun createBody(route: UsualRoute) = CreateJourney(
        clientId = route.id,
        name = route.name,
        routeLegs = route.legs,
        priceSnapshot = route.priceSnapshot,
        kind = JourneyKind.USUAL,
        schedule = route.schedule,
    )

    /** A route saved on this phone: copied to the account when signed in. Null when it worked or nothing was asked. */
    suspend fun usualRouteAdded(route: UsualRoute): String? = copy {
        // A sync that ran meanwhile may have uploaded it already: never a second copy.
        val now = usual.route(route.id) ?: return@copy
        if (now.accountId != null) return@copy
        val created = SherlaneJourneys.create(createBody(now))
        usual.update(route.id) { it.copy(accountId = created.id) }
    }

    /** A route's name or schedule changed here: the account copy follows. */
    suspend fun usualRouteChanged(route: UsualRoute): String? {
        val id = route.accountId ?: return usualRouteAdded(route)
        return copy {
            SherlaneJourneys.update(id, UpdateJourney(name = route.name, schedule = route.schedule, clearSchedule = route.schedule == null))
        }
    }

    /** A route deleted here: its account copy is deleted too (kept for the next sync when that fails). */
    suspend fun usualRouteRemoved(accountId: Int?): String? {
        val id = accountId ?: return null
        return copy {
            try {
                SherlaneJourneys.delete(id)
            } catch (e: ApiProblem) {
                if (e.status != 404) throw e
            }
            usual.deleteReached(id)
        }
    }

    private suspend fun copy(work: suspend () -> Unit): String? {
        if (!started || SherlaneAuth.state.value !is AuthState.SignedIn) return null
        return try {
            lock.withLock { work() }
            null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "usual route not copied: ${e.javaClass.simpleName}")
            ApiMessages.of(e, L10n.t("Saved on this phone. Couldn't update your account just now."))
        }
    }

    // Favourite stops

    private suspend fun syncStops() {
        val account = SherlaneFavourites.list()
        // The account's stops this phone lacks are added here (their place from the map).
        applyingFromAccount = true
        try {
            for (fav in account) {
                if (fav.kind == "Dock") continue
                if (favorites.state.value.stops.any { matches(it, fav) }) continue
                val station = try {
                    stationFor(fav.stationOnestopId, fav.stationId)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "account stop not read: ${e.javaClass.simpleName}")
                    continue
                }
                val stopId = station.globalId.ifBlank { fav.stationId.toString() }
                if (favorites.state.value.stops.any { it.stopId == stopId }) continue
                favorites.toggle(SavedPlace(id = stopId, name = station.name.ifBlank { fav.name }, subtitle = null,
                    lat = station.latitude, lon = station.longitude, stopId = stopId))
            }
        } finally {
            applyingFromAccount = false
        }
        // This phone's stops the account lacks are added there.
        val now = SherlaneFavourites.list()
        for (stop in favorites.state.value.stops) {
            if (now.any { matches(stop, it) }) continue
            addStop(stop, now)
        }
    }

    private fun matches(stop: SavedPlace, fav: FavouriteStopDto): Boolean {
        val id = stop.stopId ?: return false
        return fav.stationOnestopId == id || fav.stationOnestopId == stop.id || fav.stationId.toString() == id
    }

    private suspend fun addStop(stop: SavedPlace, known: List<FavouriteStopDto>? = null) {
        val stopId = stop.stopId ?: return
        val account = known ?: SherlaneFavourites.list()
        if (account.any { matches(stop, it) }) return
        val station = stationFor(stopId, null)
        if (account.any { it.stationOnestopId == station.globalId || it.stationId == station.id }) return
        SherlaneClient.post<CreateFavouriteStop, FavouriteStopDto>("favouritestops",
            CreateFavouriteStop(stationOnestopId = station.globalId.ifBlank { stopId }, stationId = station.id, name = stop.name))
    }

    private suspend fun removeStop(stopId: String) {
        val account = SherlaneFavourites.list()
        val match = account.firstOrNull { it.stationOnestopId == stopId || it.stationId.toString() == stopId } ?: return
        SherlaneClient.delete<Unit>("favouritestops/${match.id}")
    }

    /**
     * The map station an id names: a station number or permanent id (`gt-…`) is read as it is; a station OnestopId (`s-…`) is first
     * resolved to the station it names now. A station that is gone is an error, never a guess.
     */
    private suspend fun stationFor(key: String, number: Int?): StationDetail {
        val id = when {
            key.startsWith("s-") -> {
                val rows = TransitGraphClient.get<List<ResolvedId>>("stations/resolve", mapOf("ids" to key))
                rows.firstOrNull { it.id == key }?.takeIf { it.status == "Active" || it.status == "Replaced" }?.globalId
                    ?: number?.takeIf { it > 0 }?.toString()
                    ?: throw IllegalStateException("station gone")
            }
            key.isNotBlank() -> key
            number != null && number > 0 -> number.toString()
            else -> throw IllegalStateException("no station id")
        }
        val station = TransitGraphClient.get<StationDetail>("stations/" + URLEncoder.encode(id, "UTF-8"))
        if (station.id <= 0) throw IllegalStateException("station without number")
        return station
    }

    // Saved trips

    private suspend fun syncTrips() {
        SherlaneJourneySync.pushMissing(trips.state.value.trips)
        val dated = SherlaneJourneys.list(usual = false)
        val phoneIds = trips.state.value.trips.map { it.id.lowercase() }.toSet()
        _accountTrips.value = dated.filter { j -> j.clientId?.lowercase()?.let { it !in phoneIds } ?: true }
    }
}
