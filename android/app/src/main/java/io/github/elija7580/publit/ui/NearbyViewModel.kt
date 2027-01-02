package io.github.elija7580.publit.ui

import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import io.github.elija7580.publit.CrashLog
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ModeFilter
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.Reach
import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.StopGrouping
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.location.Fix
import io.github.elija7580.publit.location.LocationAccess
import io.github.elija7580.publit.location.LocationRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.time.Instant

/** Coordinates the cache preview, periodic reload and manual refresh on the ViewModel's main thread. */
internal class NearbyRefresh {
    private val gate = Mutex()
    private var current: Job? = null

    fun cancel() { current?.cancel() }

    suspend fun run(load: suspend () -> Unit) = coroutineScope {
        // Cancel only the work for the old board, not the loop that requested it. Wait for its
        // cleanup before setting the new loading state or publishing either stage of the new board.
        cancel()
        current = launch { gate.withLock { load() } }
    }
}

data class NearbyState(
    val access: LocationAccess = LocationAccess.NOT_ASKED,
    val servicesOn: Boolean = true,
    /** Waiting for the first position. */
    val locating: Boolean = false,
    val fix: Fix? = null,
    val groups: List<StopGroup> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
    val farDistance: Double? = null,
    val filter: ModeFilter = ModeFilter(),
    val seen: Set<ModeGroup> = emptySet(),
    /** Seconds since start without a position: the screen offers help after a while. */
    val locatingSeconds: Int = 0,
    /** Stops hidden for good (wish #38) and kinds shown less (wish #39), see `NearbyPrefs`. */
    val hidden: List<io.github.elija7580.publit.data.NearbyPrefs.HiddenStop> = emptyList(),
    val less: Set<ModeGroup> = emptySet(),
    /** Lines hidden for good (tester feedback 12.12.2026), see `NearbyPrefs.HiddenLine`. */
    val hiddenLines: List<io.github.elija7580.publit.data.NearbyPrefs.HiddenLine> = emptyList(),
    val lessOpen: Boolean = false,
    /** Stops folded to their name (wish 74). */
    val folded: Set<String> = emptySet(),
    /** #430: stops ordered by their next departure instead of by distance. */
    val soonestFirst: Boolean = false,
    /** Only stops with a departure within so many minutes; 0 is off. */
    val withinMinutes: Int = 0,
) {
    /** The stations of the list and the map, only those with a departure soon when that is chosen. */
    val soonGroups: List<StopGroup>
        get() = io.github.elija7580.publit.data.NearbyPrefs.within(groups, withinMinutes, Instant.now())

    /** The board as shown: hidden stops left out, stops of kinds shown less apart (folded below). */
    val shown: Pair<List<StopGroup>, List<StopGroup>>
        get() {
            val P = io.github.elija7580.publit.data.NearbyPrefs
            val visible = P.visible(soonGroups, hidden)
            return P.split(if (soonestFirst) P.bySoonest(visible, Instant.now()) else visible, less)
        }

    /** The time filter alone leaves the board empty: there are stops, and not all of them are hidden. */
    val nothingSoon: Boolean
        get() = io.github.elija7580.publit.data.NearbyPrefs.visible(soonGroups, hidden).isEmpty() &&
            io.github.elija7580.publit.data.NearbyPrefs.visible(groups, hidden).isNotEmpty()

    /** The closest stop on the board, which gets the logo's dot also when the order is by departure. */
    fun nearestId(stops: List<StopGroup>): String? =
        if (soonestFirst) stops.minByOrNull { it.distance ?: Double.MAX_VALUE }?.id else stops.firstOrNull()?.id

    val available: List<ModeGroup> get() = ModeGroup.entries.filter { it in seen || it in filter.included }
}

/**
 * The Nearby board as NearbyView in the iOS app: position → departures within 500 m, 1.5 km, 5 km
 * (wider until something runs) → grouped by station. Position and board refresh only while the
 * screen is visible (`setActive`).
 */
class NearbyViewModel(
    val client: TransitousClient,
    private val location: LocationRepository,
    private val log: CrashLog,
    private val prefs: android.content.SharedPreferences? = null,
) : ViewModel() {
    private val _state = MutableStateFlow(NearbyState(filter = ModeFilter.fromStorage(prefs?.getString("nearbyModes", "") ?: ""),
        hidden = io.github.elija7580.publit.data.NearbyPrefs.hidden(prefs?.getString(io.github.elija7580.publit.data.NearbyPrefs.HIDDEN_KEY, null)),
        less = io.github.elija7580.publit.data.NearbyPrefs.less(prefs?.getString(io.github.elija7580.publit.data.NearbyPrefs.LESS_KEY, null)),
        hiddenLines = io.github.elija7580.publit.data.NearbyPrefs.hiddenLines(prefs?.getString(io.github.elija7580.publit.data.NearbyPrefs.HIDDEN_LINES_KEY, null)),
        folded = io.github.elija7580.publit.data.NearbyPrefs.folded(prefs?.getString(io.github.elija7580.publit.data.NearbyPrefs.FOLDED_KEY, null)),
        soonestFirst = prefs?.getBoolean(io.github.elija7580.publit.data.NearbyPrefs.SOONEST_KEY, false) ?: false,
        withinMinutes = prefs?.getInt(io.github.elija7580.publit.data.NearbyPrefs.WITHIN_KEY, 0) ?: 0))
    val state: StateFlow<NearbyState> = _state.asStateFlow()

    private val refreshes = NearbyRefresh()
    private var tracking: Job? = null
    private var loop: Job? = null
    private var lastStopTimes: List<StopTime> = emptyList()
    private var loadedCenter: LatLon? = null
    private var loadedAt = 0L
    private var loadedModes: String? = null

    /** Fresh fixes while collected, for pages over Nearby that need one ("I'm already on board"). */
    val fixes get() = location.fixes

    /** Call when the screen appears/disappears or the permission changes. */
    fun setActive(active: Boolean) {
        log.note("nearby active=$active")
        if (!active) { tracking?.cancel(); loop?.cancel(); refreshes.cancel(); tracking = null; loop = null; return }
        reloadPrefs()
        refreshAccess()
        if (_state.value.access == LocationAccess.NOT_ASKED || _state.value.access == LocationAccess.DENIED) return
        if (tracking == null) startTracking()
        if (loop == null) loop = viewModelScope.launch { refreshes.run { showLastBoard() }; runLoop() }
    }

    fun refreshAccess() {
        val a = location.access()
        _state.update { it.copy(access = a, servicesOn = location.servicesOn()) }
    }

    fun permissionResult() {
        refreshAccess()
        log.note("permission result: ${_state.value.access}")
        tracking?.cancel(); loop?.cancel(); refreshes.cancel(); tracking = null; loop = null
        setActive(true)
    }

    private fun startTracking() {
        _state.update { it.copy(locating = it.fix == null) }
        tracking = viewModelScope.launch {
            val timer = launch {
                while (_state.value.fix == null) {
                    delay(1000)
                    _state.update { it.copy(locatingSeconds = it.locatingSeconds + 1, servicesOn = location.servicesOn()) }
                }
            }
            try {
                location.fixes.collect { fix ->
                    log.note("fix ${fix.source} ±${fix.accuracy.toInt()} m")
                    _state.update { it.copy(fix = fix, locating = false, locatingSeconds = 0) }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                log.note("location error: ${e.javaClass.simpleName}")
            } finally {
                timer.cancel()
            }
        }
    }

    fun setFilter(filter: ModeFilter) {
        prefs?.edit()?.putString("nearbyModes", filter.storageValue)?.apply()
        _state.update { it.copy(filter = filter) }
        regroup()
        viewModelScope.launch { load(force = true) }
    }

    fun refresh() { viewModelScope.launch { load(force = true) } }

    /** #430: "Next departure first" on or off, kept on the device. */
    fun toggleSoonestFirst() {
        val on = !_state.value.soonestFirst
        prefs?.edit()?.putBoolean(io.github.elija7580.publit.data.NearbyPrefs.SOONEST_KEY, on)?.apply()
        _state.update { it.copy(soonestFirst = on) }
    }

    /** Only stops with a departure within [minutes]; the chosen time again, or 0, switches it off. */
    fun toggleWithin(minutes: Int) {
        val next = if (_state.value.withinMinutes == minutes) 0 else minutes
        prefs?.edit()?.putInt(io.github.elija7580.publit.data.NearbyPrefs.WITHIN_KEY, next)?.apply()
        _state.update { it.copy(withinMinutes = next) }
    }

    // Departures of any stop, searched right on Nearby (wish #52, Publit#337, iOS NearbyStopSearch).
    private val _stopHits = MutableStateFlow<List<io.github.elija7580.publit.data.GeocodeMatch>>(emptyList())
    val stopHits: StateFlow<List<io.github.elija7580.publit.data.GeocodeMatch>> = _stopHits.asStateFlow()
    private var stopSearch: Job? = null

    /** Search as you type, 300 ms after the last key; stops first, a few rows. */
    fun searchStops(text: String) {
        stopSearch?.cancel()
        val query = text.trim()
        if (query.length < 2) { _stopHits.value = emptyList(); return }
        val hits = io.github.elija7580.publit.data.StopSearchHits
        val language = io.github.elija7580.publit.core.L10n.locale.language.ifEmpty { "en" }
        _stopHits.value = client.cachedGeocode(query, _state.value.fix?.coordinate, language)?.let { hits.shown(it) }.orEmpty()
        stopSearch = viewModelScope.launch {
            delay(300)
            try {
                val near = _state.value.fix?.coordinate
                val found = client.geocode(query, near, language)
                ensureActive()
                _stopHits.value = hits.shown(found)
                val enriched = client.withTownStops(found, query, near, language)
                ensureActive()
                if (enriched !== found) _stopHits.value = hits.shown(enriched)
            } catch (e: CancellationException) { throw e } catch (e: Exception) { log.note("stop search error ${e.javaClass.simpleName}") }
        }
    }

    /** The stop to open for a hit: a stop as it is, any other place its nearest stop within 1.2 km; null when there is none. */
    suspend fun stopFor(m: io.github.elija7580.publit.data.GeocodeMatch): StopGroup? {
        val p = LatLon(m.lat, m.lon)
        if (m.isStop && m.id.isNotBlank()) return StopGroup(m.id, m.name, p, listOf(m.id), emptyList(), null)
        val near = try {
            val d = 0.012
            io.github.elija7580.publit.data.PlanVia.nearest(client.mapStops(LatLon(p.lat - d, p.lon - d), LatLon(p.lat + d, p.lon + d), 16), p)
        } catch (e: CancellationException) { throw e } catch (e: Exception) { log.note("stop search stops error ${e.javaClass.simpleName}"); null }
        return near?.let { StopGroup(it.stationId, it.name, it.coordinate, listOf(it.stationId), emptyList(), null) }
    }

    /** Wish #38: the stop leaves Nearby for good; Settings → Nearby brings it back. */
    fun hide(group: StopGroup) {
        val P = io.github.elija7580.publit.data.NearbyPrefs
        val raw = P.adding(group, prefs?.getString(P.HIDDEN_KEY, null))
        prefs?.edit()?.putString(P.HIDDEN_KEY, raw)?.apply()
        _state.update { it.copy(hidden = P.hidden(raw)) }
    }

    /** The line leaves Nearby for good (around here); Settings → Nearby brings it back. The board then looks again, further if need be. */
    fun hideLine(st: StopTime) {
        val P = io.github.elija7580.publit.data.NearbyPrefs
        val raw = P.addingLine(st, prefs?.getString(P.HIDDEN_LINES_KEY, null))
        prefs?.edit()?.putString(P.HIDDEN_LINES_KEY, raw)?.apply()
        _state.update { it.copy(hiddenLines = P.hiddenLines(raw)) }
        regroup()
        viewModelScope.launch { load(force = true) }
    }

    /** Wish #39: kinds of transport shown less (folded below the others). */
    fun setLess(less: Set<ModeGroup>) {
        val P = io.github.elija7580.publit.data.NearbyPrefs
        prefs?.edit()?.putString(P.LESS_KEY, P.encodeLess(less))?.apply()
        _state.update { it.copy(less = less) }
    }

    fun toggleLessOpen() = _state.update { it.copy(lessOpen = !it.lessOpen) }

    /** Wish 74: the stop folded to its name, or open again. */
    fun toggleFold(group: StopGroup) {
        val P = io.github.elija7580.publit.data.NearbyPrefs
        val raw = P.togglingFold(group.id, prefs?.getString(P.FOLDED_KEY, null))
        prefs?.edit()?.putString(P.FOLDED_KEY, raw)?.apply()
        _state.update { it.copy(folded = P.folded(raw)) }
    }

    /** Settings may have changed the hidden stops or the kinds shown less. */
    fun reloadPrefs() {
        val P = io.github.elija7580.publit.data.NearbyPrefs
        val lines = P.hiddenLines(prefs?.getString(P.HIDDEN_LINES_KEY, null))
        val changed = lines != _state.value.hiddenLines
        _state.update { it.copy(hidden = P.hidden(prefs?.getString(P.HIDDEN_KEY, null)), less = P.less(prefs?.getString(P.LESS_KEY, null)), hiddenLines = lines) }
        if (changed) { regroup(); viewModelScope.launch { load(force = true) } }
    }

    private suspend fun showLastBoard() {
        if (_state.value.groups.isNotEmpty()) return
        val modes = _state.value.filter.apiValue
        val (res, center) = client.lastNearby(1800, modes) ?: return
        val here = _state.value.fix?.coordinate ?: center
        if (here.distanceTo(center) >= 400 || _state.value.filter.apiValue != modes || _state.value.groups.isNotEmpty()) return
        lastStopTimes = res.stopTimes
        _state.update { it.copy(seen = ModeGroup.present(res.stopTimes.map { s -> s.mode }).toSet()) }
        regroup(here)
    }

    private fun regroup(around: LatLon? = _state.value.fix?.coordinate) {
        val filter = _state.value.filter
        val lines = _state.value.hiddenLines
        val grouped = StopGrouping.group(io.github.elija7580.publit.data.NearbyPrefs.visibleTimes(StopTime.upcoming(lastStopTimes), lines).filter { filter.allows(it.mode) }, around)
        _state.update { it.copy(groups = grouped, farDistance = far(grouped)) }
    }

    private fun far(groups: List<StopGroup>): Double? {
        val nearest = groups.mapNotNull { it.distance }.minOrNull() ?: return null
        return nearest.takeIf { it >= Reach.FAR_DISTANCE }
    }

    private suspend fun runLoop() {
        // React to the first fix once. More precise updates must not restart a pending board.
        _state.first { it.fix != null }
        while (true) {
            load()
            delay(5_000)
        }
    }

    /** Failed loads in a row, for the back-off above. */
    private var failures = 0

    private suspend fun load(force: Boolean = false) {
        val here = _state.value.fix?.coordinate ?: return
        val modes = _state.value.filter.apiValue
        if (_state.value.loading && !force) return
        val c = loadedCenter
        if (!force && loadedModes == modes && c != null && here.distanceTo(c) < RELOAD_DISTANCE &&
            System.currentTimeMillis() - loadedAt < REFRESH_MS) return
        refreshes.run { loadBoard(here, modes) }
    }

    private suspend fun loadBoard(here: LatLon, modes: String?) {
        _state.update { it.copy(loading = true) }
        try {
            var res = io.github.elija7580.publit.data.StopTimesResponse()
            var radius = 0
            // Hidden lines do not count: where only a hidden bus leaves nearby, the board looks further.
            val hiddenLines = _state.value.hiddenLines
            for (r in Reach.nearbyRadii) {
                if (io.github.elija7580.publit.data.NearbyPrefs.visibleTimes(res.stopTimes, hiddenLines).isNotEmpty()) break
                radius = r
                res = client.departures(here, r, 40, modes, overlay = false)
            }
            // Shown at once, then once more when slow extra live sources (ÖBB, Wiener Linien …) answered.
            io.github.elija7580.publit.live.LiveOverlay.applyStopTimesInStages(res.stopTimes) { stopTimes ->
                lastStopTimes = stopTimes
                val present = ModeGroup.present(stopTimes.map { it.mode }).toSet()
                val filter = _state.value.filter
                val grouped = withContext(Dispatchers.Default) {
                    StopGrouping.group(io.github.elija7580.publit.data.NearbyPrefs.visibleTimes(StopTime.upcoming(stopTimes, Instant.now()), hiddenLines).filter { filter.allows(it.mode) }, here)
                }
                log.note("nearby loaded: ${grouped.size} stops, ${stopTimes.size} departures, radius $radius m")
                _state.update {
                    it.copy(groups = grouped, farDistance = far(grouped), error = null,
                        seen = if (filter.isActive) it.seen + present else present)
                }
            }
            loadedCenter = here; loadedModes = modes; loadedAt = System.currentTimeMillis(); failures = 0
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            log.note("nearby error: ${e.javaClass.simpleName}")
            _state.update { it.copy(error = io.github.elija7580.publit.data.TransitousClient.message(e, L10n.t("Transitous is busy right now. Try again in a moment."))) }
            // Try again soon, then less often while it keeps failing (10, 20, 40, 60 s): retrying every 10 s
            // kept a busy server (HTTP 429) busy and the board never came back.
            failures++
            val wait = minOf(60_000L, 10_000L shl minOf(failures - 1, 3))
            loadedAt = System.currentTimeMillis() - REFRESH_MS + wait
        } finally {
            _state.update { it.copy(loading = false) }
        }
    }

    companion object {
        const val RELOAD_DISTANCE = 150.0
        const val REFRESH_MS = 30_000L
    }
}
