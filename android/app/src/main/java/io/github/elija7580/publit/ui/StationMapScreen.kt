package io.github.elija7580.publit.ui

import androidx.compose.material.icons.filled.Close
import io.github.elija7580.publit.core.Fmt
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.GeocodeMatch
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.MapStation
import io.github.elija7580.publit.data.MapStop
import io.github.elija7580.publit.data.ModeFilter
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.OnBoardPlan
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import androidx.lifecycle.repeatOnLifecycle
import androidx.compose.material.icons.filled.Layers
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.log2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Spans (degrees latitude) above which stations are not loaded: too much to show or download. */
private const val MAX_STATION_SPAN = 0.08
/** Up to this span every line and vehicle; wider only trains, as small dots (TransitMapModel on iOS). */
private const val MAX_LIVE_SPAN = 0.06
/**
 * Up to this span (a city and its outskirts, about 40 km) the map looks like Apple Maps' transit view (wish 2.12.2026,
 * iOS TransitMapModel.citySpan): every line thin, metros in colour, trams grey, the big stations named. From server zoom 10
 * on map/trips sends every mode; all of Vienna is about 600 KB a request.
 */
// Dec 2026: 0.6 (was 0.35): on a phone the span is the tall side, so the metros vanished at the zoom Apple Maps
// still shows a whole city's network (iOS TransitMapModel.citySpan).
private const val CITY_SPAN = 0.6
/**
 * Buses join the city view's grey lines up to this span. Dec 2026: the whole city view (was 0.15), quieter than the
 * trams (LiveMap.lineAlpha): every line is on the map, the mode filter at the top hides what is not needed.
 */
private const val CITY_BUS_SPAN = CITY_SPAN
/** Up to this span (a region, about 300 km) regional trains too: the server is asked at zoom 8. */
private const val REGIONAL_SPAN = 3.0
/**
 * Up to this span (a large country or several, about 1000 km) long-distance trains: asked at zoom 6, the server
 * sends only high-speed, long-distance and night trains (about 1 MB). All of Europe would be 4–11 MB an answer
 * (measured 29.11.2026): wider than this the rail network alone is shown.
 */
private const val MAX_OVERVIEW_SPAN = 10.0
/** Over a region the biggest stations stay named up to this span (about 110 km); wider, the base map's towns are enough. */
private const val OVERVIEW_HUB_SPAN = 1.0

/**
 * A stop to show on the Map tab (UI rework step 3, 2026-12-10: one map; `showOnMap` in PublitApp). The map moves to [at]
 * and, while [openBoard], opens the stop's departures as a tap on it would; the app then clears [openBoard], so the board
 * opens once. [seq] tells two requests for the same stop apart.
 */
data class MapFocus(val stopId: String, val name: String, val at: LatLon?, val exact: Boolean = false, val openBoard: Boolean = true,
                    val seq: Long = System.nanoTime())

/** Spans (degrees latitude) up to which the notices' effects are asked for (`notices/effects`): the stations' zoom, as on the web map. */
private const val MAX_NOTICE_SPAN = MAX_STATION_SPAN
/** The notice layer's colour, as the web map's (`NOTICE_EFFECT_COLOR`); a stop a notice skips or closes has a red rim. */
private val NOTICE_COLOR = Color(0xFF4F46E5)
private val NOTICE_CLOSED_RIM = Color(0xFFDC2626)

/**
 * The station map (StationMapView on iOS): stations around you, mode filter, place search.
 * Tap a station for its departures. Live vehicles, line shapes and sharing follow later.
 * Since the UI rework (2026-12-10) the Map tab's one map: [stopFocus] shows a stop from anywhere in the app, the planner lies
 * over it ([planning], [planner]) with the found routes drawn on it, and the notices' effects are a layer.
 */
@Composable
fun StationMapScreen(client: TransitousClient, start: LatLon?, onBack: () -> Unit, showsBack: Boolean = true, onRoute: ((String, LatLon, Boolean) -> Unit)? = null,
                     onPlanFromVehicle: ((ride: Leg, lineName: String) -> Unit)? = null,
                     /** The Map tab's planner (UI rework step 1): its key replaces "Departures nearby" when the map is the tab's first screen. */
                     onPlan: (() -> Unit)? = null,
                     /** UI rework step 3: a stop to show ([MapFocus]); [onFocusChange] hands back the request as handled, or null once the
                      *  rider moves on (my location, the planner). */
                     stopFocus: MapFocus? = null, onFocusChange: ((MapFocus?) -> Unit)? = null,
                     /** UI rework step 4: the planner over this map. [plan] gives the found routes to draw; [planner] draws the planner's
                      *  panel and sheet (and its pages) while [planning]. */
                     plan: PlanViewModel? = null, planning: Boolean = false, planner: (@Composable () -> Unit)? = null,
                     onOpenStation: (id: String, name: String, exact: Boolean) -> Unit) {
    val ink = LocalInk.current
    var region by remember { mutableStateOf<MapRegion?>(null) }
    val appContext = androidx.compose.ui.platform.LocalContext.current.applicationContext
    var raw by remember { mutableStateOf(emptyList<MapStop>()) }
    var hidden by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var filter by remember { mutableStateOf(ModeFilter()) }
    val initial = start ?: LatLon(48.2082, 16.3738)
    var camera by remember { mutableStateOf<MapCamera>(stopFocus?.at?.let { MapCamera.Around(it, 600.0) } ?: MapCamera.Around(initial, 1200.0)) }
    // A stop shown from elsewhere (UI rework step 3): the map on it, then its departures once, as a tap on it.
    LaunchedEffect(stopFocus?.seq, stopFocus?.openBoard) {
        val f = stopFocus ?: return@LaunchedEffect
        f.at?.let { camera = MapCamera.Around(it, 600.0 + (System.nanoTime() % 7)) }
        if (f.openBoard) {
            onFocusChange?.invoke(f.copy(openBoard = false))
            onOpenStation(f.stopId, f.name, f.exact)
        }
    }
    var query by remember { mutableStateOf("") }
    var searching by remember { mutableStateOf(false) }
    var results by remember { mutableStateOf(emptyList<GeocodeMatch>()) }
    var focus by remember { mutableStateOf<GeocodeMatch?>(null) }
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val prefs = remember { ctx.getSharedPreferences("publit", android.content.Context.MODE_PRIVATE) }
    var showStations by remember { mutableStateOf(prefs.getBoolean("mapStations", true)) }
    var showLines by remember { mutableStateOf(prefs.getBoolean("mapLines", true)) }
    var showVehicles by remember { mutableStateOf(prefs.getBoolean("mapVehicles", true)) }
    /** Lines and vehicles also when zoomed out past the detail view (Settings → Map on iOS). */
    var overviewLines by remember { mutableStateOf(prefs.getBoolean("mapOverviewLines", true)) }
    var overviewVehicles by remember { mutableStateOf(prefs.getBoolean("mapOverviewVehiclesOn", false)) }
    var showSharing by remember { mutableStateOf(prefs.getBoolean("mapSharing", true)) }
    // The notices' effects (UI rework step 9): on by default, as the web map shows them with its stops.
    var showNotices by remember { mutableStateOf(prefs.getBoolean("mapNotices", true)) }
    // A "satellite" choice from before (EOX imagery, no longer loaded) shows the Transit look.
    var base by remember { mutableStateOf((prefs.getString("mapBase", "muted") ?: "muted").takeIf { it != "satellite" } ?: "muted") }
    var layers by remember { mutableStateOf(false) }
    // Back closes the layers sheet first, before it leaves the map (UI rework, 2026-12-10).
    androidx.activity.compose.BackHandler(enabled = layers) { layers = false }
    var tracks by remember { mutableStateOf(emptyList<io.github.elija7580.publit.data.VehicleTrack>()) }
    var shapes by remember { mutableStateOf(emptyList<io.github.elija7580.publit.data.LineShape>()) }
    var hubs by remember { mutableStateOf(emptyList<io.github.elija7580.publit.data.MapHub>()) }
    var liveHidden by remember { mutableStateOf(false) }
    var rentals by remember { mutableStateOf(io.github.elija7580.publit.data.RentalsResponse()) }
    var tick by remember { mutableStateOf(java.time.Instant.now()) }
    var selected by remember { mutableStateOf<String?>(null) }
    // The ride of the vehicle picked on the map, for "Plan from this vehicle" (VehicleTripView on iOS, Publit#192;
    // idea: BudapestGO, BKK). Loaded once per picked vehicle; without it the card stays as it is.
    var vehicleRide by remember { mutableStateOf<Pair<String, Leg>?>(null) }
    LaunchedEffect(selected) {
        val id = selected?.takeIf { it.startsWith("v|") }?.removePrefix("v|")
        if (id == null || onPlanFromVehicle == null) { vehicleRide = null; return@LaunchedEffect }
        if (vehicleRide?.first == id) return@LaunchedEffect
        vehicleRide = null
        try {
            // Live times from every source the departure board uses, not only the trip's ends (wish #58).
            val trip = client.trip(id).let { t -> t.copy(legs = t.legs.map { l -> if (l.isTransit) io.github.elija7580.publit.data.TripLive.merge(l, null) else l }) }
            OnBoardPlan.vehicleRide(trip, java.time.Instant.now())?.let { vehicleRide = id to it }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { /* the card stays without the entry */ }
    }
    val lifecycle = androidx.lifecycle.compose.LocalLifecycleOwner.current.lifecycle
    // Vehicles move twice a second (every 2 s in battery saver) and are fetched again every 30 s, only while the map is in front.
    LaunchedEffect(region, showLines, showVehicles, filter, overviewLines, overviewVehicles) {
        val r = region ?: return@LaunchedEffect
        lifecycle.repeatOnLifecycle(androidx.lifecycle.Lifecycle.State.RESUMED) {
            while (true) {
                // Zoomed out: trains only, as dots on thin lines; wider than a region only long-distance trains,
                // wider than a large country nothing live.
                val overview = r.latSpan > MAX_LIVE_SPAN
                val wide = r.latSpan > REGIONAL_SPAN
                // Over a city vehicles follow the normal "Vehicles" switch (Dec 2026); only wider "Vehicles when zoomed out".
                val wanted = (showLines && (!overview || overviewLines)) || (showVehicles && (r.latSpan <= CITY_SPAN || overviewVehicles))
                val tier = if (!overview) io.github.elija7580.publit.data.LiveMap.Tier.DETAIL
                    else if (r.latSpan <= CITY_SPAN) io.github.elija7580.publit.data.LiveMap.Tier.CITY else io.github.elija7580.publit.data.LiveMap.Tier.OVERVIEW
                if (r.latSpan > MAX_OVERVIEW_SPAN || !wanted) { liveHidden = r.latSpan > MAX_OVERVIEW_SPAN; tracks = emptyList(); shapes = emptyList(); hubs = emptyList()}
                else {
                    liveHidden = false
                    val dl = r.latSpan * 0.75; val dn = r.lonSpan * 0.75
                    val now = java.time.Instant.now()
                    // The map's live vehicles at their reported positions (`realtime/vehicles`): no line shapes, no stations
                    // between and no zoom levels, so the lines under the vehicles and the hubs zoomed out are not drawn.
                    runCatching { client.mapTrips(LatLon(r.center.lat - dl, r.center.lon - dn), LatLon(r.center.lat + dl, r.center.lon + dn), now.minusSeconds(io.github.elija7580.publit.data.LiveMap.LOOK_BACK_SECONDS), now.plusSeconds(io.github.elija7580.publit.data.LiveMap.windowSeconds(tier, wide))) }
                        .onSuccess { found ->
                            tracks = found.filter { filter.allows(it.mode) && (!overview || io.github.elija7580.publit.data.ModeStyle.isTrain(it.mode)) }
                            shapes = emptyList(); hubs = emptyList()
                        }
                }
                // Zoomed out a dot moves a pixel in minutes: fetch less often, it saves battery and data.
                delay(if (wide) 120_000 else if (overview) 60_000 else 30_000)
            }
        }
    }
    // Before, the dots jumped every 2 s (with the whole map redrawn), "like pigeons" (Munich, Nov. 2026). Now only the
    // vehicles' own layer is updated, often enough that they glide.
    LaunchedEffect(Unit) {
        lifecycle.repeatOnLifecycle(androidx.lifecycle.Lifecycle.State.RESUMED) {
            while (true) {
                tick = java.time.Instant.now()
                val saver = appContext.getSystemService(android.os.PowerManager::class.java)?.isPowerSaveMode == true
                delay(io.github.elija7580.publit.data.LiveMap.frameMillis(saver))
            }
        }
    }
    LaunchedEffect(region, showSharing) {
        val r = region ?: return@LaunchedEffect
        if (!showSharing || r.latSpan > 0.03) { rentals = io.github.elija7580.publit.data.RentalsResponse(); return@LaunchedEffect }
        delay(300)
        val dl = r.latSpan * 0.75; val dn = r.lonSpan * 0.75
        runCatching { client.rentals(LatLon(r.center.lat - dl, r.center.lon - dn), LatLon(r.center.lat + dl, r.center.lon + dn)) }.onSuccess { rentals = it }
    }
    // What the notices change in view (`notices/effects`, as the web map's notice layer): asked again for each view, never kept
    // from an old one. A failed answer shows nothing and says so, with Try again.
    var effects by remember { mutableStateOf(emptyList<io.github.elija7580.publit.data.NoticeEffect>()) }
    var effectsFailed by remember { mutableStateOf(false) }
    var effectsTruncated by remember { mutableStateOf(false) }
    var effectsRetry by remember { mutableStateOf(0) }
    /** The notice mark picked on the map: kept as it was tapped, since the next view's answer numbers its marks anew. */
    var pickedEffect by remember { mutableStateOf<io.github.elija7580.publit.data.NoticeEffect?>(null) }
    LaunchedEffect(region, showNotices, effectsRetry) {
        val r = region ?: return@LaunchedEffect
        if (!showNotices || r.latSpan > MAX_NOTICE_SPAN) { effects = emptyList(); effectsFailed = false; effectsTruncated = false; return@LaunchedEffect }
        delay(400)
        // The circle around the view: half its diagonal in km.
        val latKm = r.latSpan * 111.0
        val lonKm = r.lonSpan * 111.0 * kotlin.math.cos(Math.toRadians(r.center.lat))
        val radiusKm = kotlin.math.sqrt(latKm * latKm + lonKm * lonKm) / 2
        try {
            val found = client.noticeEffects(r.center, radiusKm)
            effects = found.items; effectsTruncated = found.truncated; effectsFailed = false
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            effects = emptyList(); effectsTruncated = false; effectsFailed = true
        }
    }
    // The planner's routes on this map (UI rework step 4): all of them, the recommended one strong; framed once per search.
    val noPlan = remember { kotlinx.coroutines.flow.MutableStateFlow(PlanState()) }
    val planState by (plan?.state ?: noPlan).collectAsStateWithLifecycle()
    val planRoutes = if (planning && !planState.loading) planState.sorted else emptyList()
    val planKeys = planRoutes.map { it.routeKey }
    val strongRoute = if (planRoutes.isEmpty()) null else mapPlanStrongRoute(planState)
    LaunchedEffect(planKeys) {
        if (planRoutes.isNotEmpty()) camera = MapCamera.Fit(io.github.elija7580.publit.data.RoutesOnMap.frame(planRoutes))
    }

    LaunchedEffect(region) {
        val r = region ?: return@LaunchedEffect
        delay(250)
        if (r.latSpan > MAX_STATION_SPAN) { hidden = true; raw = emptyList(); return@LaunchedEffect }
        hidden = false
        val zoom = max(14, min(16, log2(360 / max(r.lonSpan, 0.0001)).roundToInt()))
        val dl = r.latSpan * 0.8; val dn = r.lonSpan * 0.8
        try {
            raw = client.mapStops(LatLon(r.center.lat - dl, r.center.lon - dn), LatLon(r.center.lat + dl, r.center.lon + dn), zoom)
            error = null
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            error = L10n.t("Stations could not be loaded.")
        }
    }
    LaunchedEffect(query) {
        val text = query.trim()
        if (text.length < 2) { results = emptyList(); return@LaunchedEffect }
        delay(300)
        results = runCatching { client.geocode(text, region?.center ?: start, L10n.locale.language.ifEmpty { "en" }) }.getOrDefault(emptyList())
    }

    val separate = (region?.latSpan ?: 1.0) <= MapStation.POLE_SPAN
    val stations = remember(raw, separate, filter) {
        MapStation.group(raw, separate).filter { s -> !filter.isActive || s.modes.any { filter.allows(it) } }
    }
    val vehicles = remember(tracks, tick, showVehicles, region, filter, overviewVehicles) {
        val r = region
        if (!showVehicles || r == null || ((r.latSpan > CITY_SPAN) && !overviewVehicles)) emptyList() else io.github.elija7580.publit.data.LiveMap.vehicles(tracks, tick,
            LatLon(r.center.lat - r.latSpan, r.center.lon - r.lonSpan), LatLon(r.center.lat + r.latSpan, r.center.lon + r.lonSpan), filter)
        // Every dot keeps its line number (09.12.2026, as TransitGraph's map page): no names are thinned out any more.
    }
    val overview = (region?.latSpan ?: 0.0) > MAX_LIVE_SPAN
    val mapTier = when {
        !overview -> io.github.elija7580.publit.data.LiveMap.Tier.DETAIL
        (region?.latSpan ?: 0.0) <= CITY_SPAN -> io.github.elija7580.publit.data.LiveMap.Tier.CITY
        else -> io.github.elija7580.publit.data.LiveMap.Tier.OVERVIEW
    }
    // As TransitGraph's map page (09.12.2026): a dot in the colour of its kind of transport (MapPalette) at every zoom,
    // growing from zoom 14 with the line number inside; before, a white or line-coloured dot with the name under it.
    val vehicleDots = remember(vehicles) { vehicles.map(MapSymbols::vehicle) }
    // The city view's stations (MapHub): above the stations' own pins only, closer in those show the stations.
    val hubsShown = showStations && showLines && overviewLines && (region?.latSpan ?: 0.0) in MAX_STATION_SPAN..OVERVIEW_HUB_SPAN
    val content = remember(stations, focus, ink.dark, shapes, showLines, rentals, showStations, region?.center, filter, mapTier, overviewLines, hubs, hubsShown, effects) {
        // Like Apple Maps' transit view (LiveMap.lineWidth): thin lines zoomed out, the grey web a little transparent,
        // rail blue and grey in their night shades on a dark map.
        val lines = if (showLines && (!overview || overviewLines)) io.github.elija7580.publit.data.LiveMap.shapes(shapes, filter).map {
            MapContent.Line(it.points, hexColor(io.github.elija7580.publit.data.LiveMap.strokeHex(it.colorHex, ink.dark))
                .copy(alpha = io.github.elija7580.publit.data.LiveMap.lineAlpha(it.colorHex, mapTier, it.mode)),
                io.github.elija7580.publit.data.LiveMap.lineWidth(it.mode, mapTier))
        } else emptyList()
        // Small equal dots on the lines, blue where trains stop, light where only the metro does; the big stations named
        // in bold beside the dot, the main one bigger.
        val rim = if (ink.dark) Color(0xFF1A1A1A) else Color.White
        val hubDots = if (hubsShown) hubs.map { h ->
            val fill = if (h.rail) hexColor(io.github.elija7580.publit.data.LiveMap.strokeHex(io.github.elija7580.publit.data.LiveMap.RAIL_BLUE_HEX, ink.dark))
                else if (ink.dark) Color(0xFFE0E0E0) else Color.White
            MapContent.Dot(h.coordinate, fill, if (h.rail || ink.dark) rim else Color(0xFF737373), if (h.labeled) 7f else 6f, 1f, id = "h|" + h.id,
                label = if (h.labeled) h.name else null, labelSize = if (h.primary) 16f else 13f, labelBold = h.labeled)
        } else emptyList()
        // Docks with the vehicles there now inside, bikes and scooters in their own colours (MapPalette).
        val rentalDots = rentals.stations.map(MapSymbols::dock) + rentals.vehicles.filter { it.isAvailable }.map(MapSymbols::freeVehicle)
        // Stops as their symbols by kind of transport (a train and bus stop shows both, train first), as TransitGraph's
        // map page draws them; the name under them for the bigger stations, and for every stop close in.
        val dots = (if (showStations) stations else emptyList()).map { s ->
            MapSymbols.stop(s, label = if (s.isMajor || separate) MapStation.shortName(s.name) else null)
        } + hubDots + rentalDots + listOfNotNull(focus?.let { MapContent.Dot(LatLon(it.lat, it.lon), ink.ink, Color.White, 18f, 3f, label = it.name) })
        // The notices' effects, as on the web map: a dashed line for each trip a notice adds (its mark in the middle) and a pin
        // for each stop it changes, red-rimmed where it skips or closes the stop.
        val effectLines = effects.filter { it.isTrip }.map { MapContent.Line(it.path, NOTICE_COLOR, 3f, dash = true) }
        val effectDots = effects.mapIndexed { i, e ->
            MapContent.Dot(e.at, NOTICE_COLOR, if (e.closes) NOTICE_CLOSED_RIM else Color.White, if (e.isTrip) 10f else 14f, 2f, id = "n|$i")
        }
        MapContent(lines = lines + effectLines, dots = dots + effectDots)
    }
    // Planning (owner, 10.12.2026): only the stops that matter show, each route's boarding, change and alighting stops and the two
    // ends; the normal layer (stations, hubs, docks, scooters, notice pins, lines) is hidden and comes back when the routes clear.
    val routeContent = remember(planKeys, strongRoute?.routeKey, ink.dark) {
        if (planRoutes.isEmpty()) null else routesMapContent(planRoutes, strongRoute, ink, legEnds = true)
    }
    val shownContent = routeContent?.let { rc -> rc } ?: content

    Box(Modifier.fillMaxSize()) {
        // The compass above the layers and location buttons, never under the search bar or a rounded corner (Publit#335).
        PublitMap(shownContent, camera, Modifier.fillMaxSize(), moving = if (planning) emptyList() else vehicleDots, compassBottom = 148.dp, onRegion = { region = it }, base = base,
            bottomInset = if (planning && planRoutes.isNotEmpty()) MAP_PLAN_SHEET_PEEK else 0.dp,
            onLongPress = { p -> if (!planning) focus = GeocodeMatch(name = L10n.t("Dropped pin"), lat = p.lat, lon = p.lon) }, onTap = { id ->
            when {
                id == null -> selected = null
                // While planning only the route's own stops show, and none opens; the rest belongs to the plain map.
                planning && (routeContent != null || !id.startsWith("s|")) -> Unit
                id.startsWith("n|") -> { pickedEffect = id.removePrefix("n|").toIntOrNull()?.let { effects.getOrNull(it) }; selected = id }
                id.startsWith("s|") -> stations.firstOrNull { it.id == id.removePrefix("s|") }?.let { s -> onOpenStation(s.id, s.name, s.isPole) }
                // A station on the city view: zoom in to it, where its pin and departures are.
                id.startsWith("h|") -> hubs.firstOrNull { it.id == id.removePrefix("h|") }?.let { h -> camera = MapCamera.Around(h.coordinate, 1250.0 + (System.nanoTime() % 7)) }
                else -> selected = id
            }
        })
        // The planner over the map (UI rework step 4): its panel, sheet and pages replace the map's own keys.
        if (planning && planner != null) planner() else {
        Column(Modifier.statusBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Surface(shape = RoundedCornerShape(14.dp), color = ink.surface, shadowElevation = 3.dp) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    // As the Map tab's first screen there is no back arrow; while searching it still closes the search.
                    if (showsBack || searching) IconButton(onClick = { if (searching) { searching = false; query = "" } else onBack() }) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back"))
                    }
                    TextField(query, { query = it; searching = true }, Modifier.weight(1f), singleLine = true,
                        placeholder = { Text(L10n.t("Search places, sights and stops"), maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        leadingIcon = { Icon(Icons.Filled.Search, null) },
                        colors = TextFieldDefaults.colors(focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
                            focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent))
                    // The planner over this map (UI rework step 4), from the search bar as on the web map; it replaced the "Plan" key.
                    if (!showsBack && onPlan != null && !searching) IconButton(onClick = onPlan) { Icon(Icons.Filled.Directions, L10n.t("Plan")) }
                }
            }
            if (searching && results.isNotEmpty()) {
                Surface(shape = RoundedCornerShape(14.dp), color = ink.surface, shadowElevation = 3.dp) {
                    LazyColumn {
                        items(results, key = { it.id + it.name }) { m ->
                            Row(Modifier.fillMaxWidth().clickable {
                                io.github.elija7580.publit.data.SearchPick.send(client, m, query)
                                searching = false; query = ""
                                // A stop: the map on it, then its departures, as a tap on it (UI rework step 3).
                                if (m.isStop) { camera = MapCamera.Around(LatLon(m.lat, m.lon), 600.0 + (System.nanoTime() % 7)); onOpenStation(m.id, m.name, false) } else {
                                    focus = m
                                    camera = MapCamera.Around(LatLon(m.lat, m.lon), if (m.type == "ADDRESS") 450.0 else 900.0)
                                }
                            }.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(if (m.isStop) modeIcon("BUS") else Icons.Filled.Place, null, tint = ink.muted, modifier = Modifier.size(20.dp))
                                Spacer(Modifier.width(12.dp))
                                Column {
                                    Text(m.name, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    if (m.subtitle.isNotEmpty()) Text(m.subtitle, fontSize = 13.sp, color = ink.muted, maxLines = 1)
                                }
                            }
                            HorizontalDivider(color = ink.hairline)
                        }
                    }
                }
            } else {
                ModeChips(ModeGroup.entries.filter { it != ModeGroup.OTHER }, filter.included, filter.isActive, onMap = true) { filter = filter.toggleOnly(it) }
                val hint = error ?: if (hidden && showStations) L10n.t("Zoom in to see stations") else if (liveHidden && (showLines || showVehicles)) L10n.t("Zoom in to see lines and vehicles") else null
                hint?.let {
                    Surface(shape = RoundedCornerShape(50), color = ink.surface, shadowElevation = 2.dp, modifier = Modifier.align(Alignment.CenterHorizontally)) {
                        Text(it, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
                    }
                }
                // The notice layer says when it could not load (a tap asks again) or when not all are shown.
                if (effectsFailed || effectsTruncated) Surface(shape = RoundedCornerShape(50), color = ink.surface, shadowElevation = 2.dp,
                    modifier = Modifier.align(Alignment.CenterHorizontally)) {
                    Text(if (effectsFailed) L10n.t("Notices could not be loaded. Tap to try again.") else L10n.t("Not all notices are shown. Zoom in to see more."),
                        fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                        modifier = (if (effectsFailed) Modifier.clickable { effectsRetry++ } else Modifier).padding(horizontal = 12.dp, vertical = 6.dp))
                }
            }
        }
        if (selected == null) focus?.let { f ->
            val at = LatLon(f.lat, f.lon)
            Surface(Modifier.align(Alignment.BottomCenter).padding(12.dp).padding(bottom = 64.dp).fillMaxWidth(), shape = RoundedCornerShape(14.dp), color = ink.surface, shadowElevation = 4.dp) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(f.name, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f))
                        IconButton(onClick = { focus = null }) { Icon(Icons.Filled.Close, L10n.t("Close")) }
                    }
                    start?.distanceTo(at)?.let { d -> Text(Fmt.distance(d) + " · " + L10n.f("%@ walk", Fmt.duration((d * 1.3 / 1.3).toInt().coerceAtLeast(60))), color = ink.muted) }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        androidx.compose.material3.TextButton({ onRoute?.invoke(f.name, at, true) }) { Text(L10n.t("Route here"), color = ink.ink) }
                        androidx.compose.material3.TextButton({ onRoute?.invoke(f.name, at, false) }) { Text(L10n.t("Route from here"), color = ink.ink) }
                    }
                }
            }
        }
        selected?.let { sel ->
            Surface(Modifier.align(Alignment.BottomCenter).padding(12.dp).padding(bottom = 64.dp).fillMaxWidth(), shape = RoundedCornerShape(14.dp), color = ink.surface, shadowElevation = 4.dp) {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    when {
                        sel.startsWith("v|") -> vehicles.firstOrNull { it.id == sel.removePrefix("v|") }?.let { v ->
                            // Its badge in the colour of its dot ([VehicleLine], MapPalette, 09.12.2026; was plain text).
                            LineBadge(io.github.elija7580.publit.data.VehicleLine(v))
                            if (v.nextStop.isNotBlank()) Text(L10n.f("Next: %@", v.nextStop), color = ink.muted)
                            Text(if (!v.realTime) L10n.t("Position estimated from the timetable.") else if (v.delayMinutes > 0) L10n.f("+%lld min", v.delayMinutes) else L10n.t("On time"),
                                color = if (v.delayMinutes > 0) ink.delay else ink.muted, fontSize = 13.sp)
                            // How full it is now (the map's live crowding), and what its trip says (cancelled, skips, readings).
                            val ride = vehicleRide?.takeIf { it.first == v.id }?.second
                            (ride?.crowding ?: v.crowding)?.let { CrowdingLine(it) }
                            RideFactsCompact(ride?.facts)
                            // You sit in this vehicle: plan on from it. Only while it has not arrived.
                            if (ride != null) androidx.compose.material3.TextButton({ onPlanFromVehicle?.invoke(ride, v.name) }) {
                                Text(L10n.t("Plan from this vehicle"), color = ink.ink)
                            }
                            Unit
                        } ?: Text(L10n.t("Trip"), color = ink.muted)
                        sel.startsWith("rs|") -> rentals.stations.firstOrNull { it.id == sel.removePrefix("rs|") }?.let { st ->
                            // The star saves the dock for its card on Nearby (10.12.2026).
                            Row(verticalAlignment = Alignment.Top) {
                                Text(st.name, fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f).padding(top = 12.dp))
                                (appContext as? io.github.elija7580.publit.PublitApplication)?.let { app -> DockStar(client, app.favorites, st) }
                            }
                            Text(rentals.groupName(st.providerGroupId), color = ink.muted)
                            st.numVehiclesAvailable?.let { n -> Text(L10n.t("Available now") + ": " + n, fontWeight = FontWeight.SemiBold, color = if (n > 0) ink.live else ink.muted) }
                            Text(L10n.t("Rent in the provider's app"), color = ink.muted, fontSize = 13.sp)
                            (st.rentalUriAndroid ?: st.rentalUriWeb)?.let { u -> androidx.compose.material3.TextButton({ runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(u)).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)) } }) { Text(L10n.t("Open in the provider's app"), color = ink.ink) } }
                        }
                        // A mark of the notice layer: the stop or trip and the reading, as on the web map (NoticeEffectCard).
                        sel.startsWith("n|") -> pickedEffect?.let { e ->
                            NoticeEffectCard(e) { id, name -> selected = null; onOpenStation(id, name, false) }
                        }
                        sel.startsWith("rv|") -> rentals.vehicles.firstOrNull { it.id == sel.removePrefix("rv|") }?.let { v ->
                            Text(rentals.groupName(v.providerGroupId), fontWeight = FontWeight.Bold, fontSize = 17.sp)
                            (v.rentalUriAndroid ?: v.rentalUriWeb)?.let { u -> androidx.compose.material3.TextButton({ runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(u)).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)) } }) { Text(L10n.t("Open in the provider's app"), color = ink.ink) } }
                        }
                    }
                }
            }
        }
        Surface(shape = CircleShape, color = ink.surface, shadowElevation = 3.dp,
            modifier = Modifier.align(Alignment.BottomEnd).padding(end = 12.dp, bottom = 88.dp)) {
            IconButton(onClick = { layers = !layers }) { Icon(androidx.compose.material.icons.Icons.Filled.Layers, L10n.t("Map layers")) }
        }
        if (layers) Surface(Modifier.align(Alignment.BottomEnd).padding(end = 64.dp, bottom = 28.dp).width(260.dp), shape = RoundedCornerShape(14.dp), color = ink.surface, shadowElevation = 4.dp) {
            Column(Modifier.padding(vertical = 8.dp)) {
                fun set(key: String, v: Boolean) = prefs.edit().putBoolean(key, v).apply()
                // The shared segment control (one line per label).
                BevelSegmented(base, listOf("muted" to L10n.t("Transit"), "standard" to L10n.t("Standard")),
                    Modifier.padding(horizontal = 12.dp, vertical = 4.dp)) { k -> base = k; prefs.edit().putString("mapBase", k).apply() }
                SwitchRow(L10n.t("Stations"), showStations) { showStations = it; set("mapStations", it) }
                // No "Lines" switches (owner, 2026-12-10): the map API sends no line shapes; they may come back with them.
                SwitchRow(L10n.t("Vehicles"), showVehicles) { showVehicles = it; set("mapVehicles", it) }
                SwitchRow(L10n.t("Vehicles when zoomed out"), overviewVehicles) { overviewVehicles = it; set("mapOverviewVehiclesOn", it) }
                SwitchRow(L10n.t("Bikes and scooters"), showSharing) { showSharing = it; set("mapSharing", it) }
                // As the web map's notice layer (UI rework step 9): what the notices change, read by AI.
                SwitchRow(L10n.t("Notices"), showNotices) { showNotices = it; set("mapNotices", it) }
            }
        }
        // Back to the departures around you (iOS #17): one key at the bottom while nothing is open on the map. As the Map tab's
        // first screen there is none: the departures are the Home tab, and the planner opens from the search bar (UI rework step 4).
        val planKey = !showsBack && onPlan != null
        if (selected == null && focus == null && !layers && !planKey) Surface(shape = RoundedCornerShape(50), color = ink.surface, shadowElevation = 3.dp,
            modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 30.dp)) {
            Row(Modifier.clickable(onClick = { if (planKey) onPlan?.invoke() else onBack() }).padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(if (planKey) Icons.Filled.Directions else Icons.AutoMirrored.Filled.List, null, Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text(L10n.t(if (planKey) "Plan" else "Departures nearby"), fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
            }
        }
        if (start != null) Surface(shape = CircleShape, color = ink.surface, shadowElevation = 3.dp,
            modifier = Modifier.align(Alignment.BottomEnd).padding(end = 12.dp, bottom = 28.dp)) {
            IconButton(onClick = { focus = null; onFocusChange?.invoke(null); camera = MapCamera.Around(start, 1200.0 + (System.nanoTime() % 7)) }) {
                Icon(Icons.Filled.MyLocation, L10n.t("My location"))
            }
        }
    }
    }
}
