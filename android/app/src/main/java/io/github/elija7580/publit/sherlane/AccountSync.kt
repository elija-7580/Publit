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
import io.github.elija7580.publit.tickets.PassStore
import io.github.elija7580.publit.tickets.TicketPass
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.debounce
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
    private var passes: PassStore? = null
    private lateinit var ticketMemory: TicketSyncMemory
    private val _passesOnAccount = MutableStateFlow<Set<String>>(emptySet())

    /** The tickets here that are also on the account (pass ids), for the ticket screens. Empty signed out. */
    val passesOnAccount: StateFlow<Set<String>> = _passesOnAccount.asStateFlow()

    /** Once, at launch: follows the sign-in state, the phone's saved stops and its tickets. */
    @OptIn(kotlinx.coroutines.FlowPreview::class)
    fun start(context: Context, usualRoutes: UsualRouteStore, favoritesStore: FavoritesStore, tripStore: TripStore, passStore: PassStore? = null) {
        if (started) return
        started = true
        appContext = context.applicationContext
        usual = usualRoutes
        favorites = favoritesStore
        trips = tripStore
        passes = passStore
        ticketMemory = TicketSyncMemory(appContext)
        _passesOnAccount.value = ticketMemory.load().links.keys
        // Tickets: a new or deleted one, "used", its trip, or a checked AI reading asks for a sync a few seconds later.
        passStore?.let { store ->
            scope.launch {
                var first = true
                store.passes.map { list -> list.map { it.syncFingerprint } }.distinctUntilChanged().debounce(4_000).collect {
                    if (first) { first = false; return@collect }
                    if (SherlaneAuth.state.value is AuthState.SignedIn && !applyingFromAccount) syncNow()
                }
            }
        }
        scope.launch {
            SherlaneAuth.state.collect { state ->
                when (state) {
                    is AuthState.SignedIn -> syncNow()
                    AuthState.SignedOut -> {
                        usual.forgetAccount()
                        // Tickets stay on this phone; only the links to the account are forgotten, and a ticket waiting for
                        // that account's AI reading stays as Publit read it.
                        ticketMemory.clear()
                        _passesOnAccount.value = emptySet()
                        passes?.let { store -> store.passes.value.filter { it.readingKey != null }.forEach { store.forgetReading(it.id) } }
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
            // Tickets last: a ticket's trip is found through the trips just synced.
            for (step in listOf<suspend () -> Unit>({ syncUsualRoutes() }, { syncStops() }, { syncTrips() }, { syncTickets() })) {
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

    // Tickets

    /**
     * Tickets (owner, 2026-12-10): the account gets what it lacks (with the file the ticket came from), this phone gets what it lacks
     * (with its file and the code's image), deletions and "used" go both ways, and so does the saved trip a ticket is on. A ticket
     * deleted here that the account keeps as a record (used or expired) is remembered as dropped and never comes back. Details edited
     * on one side stay there: the account has no way to change a ticket's details.
     */
    private suspend fun syncTickets() {
        val store = passes ?: return
        val server = AccountTicketService.list()
        val local = store.passes.value.map { TicketSyncPlan.Local(it.id, it.waitsForReading) }
        val remote = server.map { TicketSyncPlan.Remote(it.id.toString(), it.clientId, it.status) }
        val (plan, planned) = TicketSyncPlan.plan(local, remote, ticketMemory.load())
        var state = planned
        val byKey = server.associateBy { it.id.toString() }
        val links = state.links.toMutableMap()
        val dropped = state.dropped.toMutableSet()
        val tripsOf = state.trips.toMutableMap()

        applyingFromAccount = true
        try {
            for (id in plan.deleteLocal) { store.remove(id); links.remove(id) }
            for (key in plan.deleteRemote) {
                val ticketId = key.toIntOrNull() ?: continue
                try {
                    AccountTicketService.cancel(ticketId)
                } catch (e: ApiProblem) {
                    when (e.status) {
                        404 -> Unit
                        // Used or expired: the account keeps it as a record. It stays gone here.
                        400 -> dropped += key
                        else -> throw e
                    }
                }
            }
            // A ticket deleted here is no longer linked: its account ticket is cancelled or dropped now.
            links.keys.retainAll { store.pass(it) != null }
            for (id in plan.kept) {
                val p = store.pass(id) ?: continue
                val key = links[id] ?: continue
                val t = byKey[key] ?: continue
                when (TicketSyncPlan.statusMove(p.isUsed, t.status)) {
                    TicketSyncPlan.StatusMove.MARK_USED_ON_ACCOUNT -> try {
                        AccountTicketService.markUsed(t.id)
                    } catch (e: ApiProblem) {
                        if (e.status != 400) throw e
                        Log.i(TAG, "ticket status not taken")
                    }
                    TicketSyncPlan.StatusMove.MARK_USED_HERE -> store.markUsed(id, TicketMapping.instant(t.updatedAt) ?: java.time.Instant.now())
                    TicketSyncPlan.StatusMove.NONE -> Unit
                }
            }
            for (id in plan.create) {
                val p = store.pass(id) ?: continue
                try {
                    val created = createOnAccount(store, p)
                    links[id] = created.id.toString()
                    if (p.isUsed) runCatching { AccountTicketService.markUsed(created.id) }
                    if (p.readingKey != null) store.forgetReading(id)
                } catch (e: ApiProblem) {
                    if (!e.refusesOneTicket()) throw e
                    // The account refused this one ticket (a duplicate, its limit, a gone upload): it stays here, the others go on.
                    if (e.status == 400 && p.readingKey != null) store.forgetReading(id)
                    Log.i(TAG, "ticket not taken: ${e.code ?: e.status}")
                }
            }
            val journeys = SherlaneJourneys.list(usual = false)
            val tripToJourney = journeys.mapNotNull { j -> j.clientId?.lowercase()?.let { it to j.id.toString() } }.toMap()
            for (key in plan.adopt) {
                val ticketId = key.toIntOrNull() ?: continue
                val t = AccountTicketService.get(ticketId)
                val client = TicketSyncPlan.uuidKey(t.clientId)?.takeIf { store.pass(it) == null }
                var p = TicketMapping.passFrom(t, client ?: java.util.UUID.randomUUID().toString())
                t.journeyId?.toString()?.let { j -> trips.state.value.trips.firstOrNull { tripToJourney[it.id.lowercase()] == j }?.let { p = p.copy(tripId = it.id) } }
                val files = accountFiles(t, p)
                p = files.second
                val saved = store.add(p, files.first?.first, files.first?.second, 0)
                links[saved.id] = key
                t.journeyId?.let { tripsOf[key] = it.toString() }
            }
            state = state.copy(links = links, dropped = dropped, trips = tripsOf)
            state = syncTicketTrips(store, state, byKey, tripToJourney)
        } finally {
            applyingFromAccount = false
        }
        val rebased = TicketSyncPlan.rebased(state)
        ticketMemory.save(rebased)
        _passesOnAccount.value = rebased.links.keys
    }

    /** Puts one ticket on the account: its file first (unless a checked AI reading names its upload), then the ticket. */
    private suspend fun createOnAccount(store: PassStore, pass: TicketPass): AccountTicketDto {
        var p = pass
        if (p.timeZone == null) {
            // The times were read or typed in the phone's zone; the ticket keeps that zone from now on.
            p = p.copy(timeZone = java.time.ZoneId.systemDefault().id)
            store.update(p)
        }
        val source = p.importSource
        var blobKey: String? = null
        val reading = p.readingKey
        if (reading != null && p.readingChecked == true) {
            blobKey = reading
        } else {
            val file = store.accountFile(p)
            if (file != null) {
                try {
                    blobKey = TicketImport.upload(file.name, file.mime, file.bytes).keyForPage(file.page)
                } catch (e: ApiProblem) {
                    if (e.status !in listOf(400, 409, 413, 415)) throw e
                    Log.i(TAG, "ticket file not taken: ${e.code ?: e.status}")
                } catch (e: TicketImport.FileRefused) {
                    Log.i(TAG, "ticket file refused here")
                }
            }
        }
        return AccountTicketService.create(TicketMapping.createRequest(p, p.displayZone, blobKey, source))
    }

    /**
     * The files of an account ticket for this phone: the checked image of its code when Publit cannot draw the code again, else the
     * original PDF or image. A file that cannot be fetched now leaves the ticket without it; its details and code still come.
     */
    private suspend fun accountFiles(t: AccountTicketDto, pass: TicketPass): Pair<Pair<ByteArray, TicketPass.Document.Kind>?, TicketPass> {
        if (t.filesRemovedAt != null) return null to pass
        if ((t.gateKind ?: 0) > 0 && pass.barcode?.format?.canRedraw != true) {
            val png = try { AccountTicketService.code(t.id) } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
            if (png != null && png.isNotEmpty()) {
                val code = pass.barcode?.copy(region = TicketPass.Barcode.Region(0.0, 0.0, 1.0, 1.0))
                return (png to TicketPass.Document.Kind.IMAGE) to pass.copy(barcode = code)
            }
        }
        val type = t.sourceFileContentType?.lowercase() ?: return null to pass
        if (type != "application/pdf" && !type.startsWith("image/")) return null to pass
        val bytes = try { AccountTicketService.file(t.id) } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
        if (bytes == null || bytes.isEmpty() || bytes.size > PassStore.MAX_DOCUMENT_BYTES) return null to pass
        return (bytes to if (type == "application/pdf") TicketPass.Document.Kind.PDF else TicketPass.Document.Kind.IMAGE) to pass
    }

    /** Which saved trip each linked ticket is on, both ways. A ticket on a trip the account does not have is left as it is. */
    private suspend fun syncTicketTrips(store: PassStore, state: TicketSyncState, byKey: Map<String, AccountTicketDto>,
                                        tripToJourney: Map<String, String>): TicketSyncState {
        val tripsOf = state.trips.toMutableMap()
        for ((passId, key) in state.links) {
            val p = store.pass(passId) ?: continue
            val ticketId = key.toIntOrNull() ?: continue
            val account = byKey[key]?.journeyId?.toString()
            val tripHere = p.tripId
            val here = if (tripHere == null) null else tripToJourney[tripHere.lowercase()]
            // A trip the account does not have (not synced yet, or a usual route): the link stays here only.
            if (tripHere != null && here == null) continue
            when (val move = TicketSyncPlan.tripMove(here, account, state.trips[key])) {
                TicketSyncPlan.TripMove.None -> account?.let { tripsOf[key] = it } ?: tripsOf.remove(key)
                is TicketSyncPlan.TripMove.Push -> try {
                    val add = move.add?.toIntOrNull()
                    val remove = move.remove?.toIntOrNull()
                    if (add != null) AccountTicketService.addToTrip(add, ticketId)
                    else if (remove != null) AccountTicketService.removeFromTrip(remove, ticketId)
                    move.add?.let { tripsOf[key] = it } ?: tripsOf.remove(key)
                } catch (e: ApiProblem) {
                    if (e.status !in listOf(400, 404, 409)) throw e
                    // A usual route or a cancelled trip takes no tickets; the link stays here only.
                    Log.i(TAG, "ticket trip not taken: ${e.code ?: e.status}")
                    account?.let { tripsOf[key] = it } ?: tripsOf.remove(key)
                }
                is TicketSyncPlan.TripMove.Pull -> {
                    val journey = move.journey
                    val trip = journey?.let { j -> tripToJourney.entries.firstOrNull { it.value == j }?.key }
                    // A journey this phone does not have as a saved trip: nothing to link here.
                    if (journey != null && trip == null) continue
                    val tripId = trip?.let { t -> trips.state.value.trips.firstOrNull { it.id.lowercase() == t }?.id ?: t }
                    store.update(p.copy(tripId = tripId))
                    journey?.let { tripsOf[key] = it } ?: tripsOf.remove(key)
                }
            }
        }
        return state.copy(trips = tripsOf)
    }

    // Saved trips

    private suspend fun syncTrips() {
        SherlaneJourneySync.pushMissing(trips.state.value.trips)
        val dated = SherlaneJourneys.list(usual = false)
        val phoneIds = trips.state.value.trips.map { it.id.lowercase() }.toSet()
        _accountTrips.value = dated.filter { j -> j.clientId?.lowercase()?.let { it !in phoneIds } ?: true }
    }
}
