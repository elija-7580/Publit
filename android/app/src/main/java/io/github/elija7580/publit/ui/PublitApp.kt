package io.github.elija7580.publit.ui

import kotlinx.coroutines.launch
import io.github.elija7580.publit.ui.map.OurMapScreen

import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.Tram
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Work
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import android.Manifest
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.material.icons.filled.Clear
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Flag
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.layout.offset
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.compose.composable
import androidx.compose.material3.NavigationBarItem
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.ModeFilter
import io.github.elija7580.publit.data.ModeGroup
import io.github.elija7580.publit.data.Reach
import io.github.elija7580.publit.location.LocationAccess
import kotlinx.coroutines.delay
import java.time.Instant
import io.github.elija7580.publit.ui.home.HomeActions
import io.github.elija7580.publit.ui.home.HomeScreen
import io.github.elija7580.publit.ui.profile.AppearanceScreen
import io.github.elija7580.publit.ui.profile.ChangePasswordScreen
import io.github.elija7580.publit.ui.profile.LanguageScreen
import io.github.elija7580.publit.ui.profile.PersonalInfoScreen
import io.github.elija7580.publit.ui.profile.ProfileScreen
import io.github.elija7580.publit.sherlane.toDraft
import io.github.elija7580.publit.ui.profile.SavedTravellersScreen
import io.github.elija7580.publit.ui.profile.SignInMethodsScreen
import io.github.elija7580.publit.ui.trips.TripsActions
import io.github.elija7580.publit.ui.trips.TripsScreen
import androidx.compose.material.icons.filled.Person

@Composable
fun PublitApp(vm: NearbyViewModel, plan: PlanViewModel, client: io.github.elija7580.publit.data.TransitousClient,
              favorites: io.github.elija7580.publit.data.FavoritesStore, prefs: android.content.SharedPreferences, trips: io.github.elija7580.publit.data.TripStore, passes: io.github.elija7580.publit.tickets.PassStore,
              openTrip: kotlinx.coroutines.flow.MutableStateFlow<String?>, crashReport: String?, goNow: PlanViewModel = plan) {
    PublitTheme {
        val ink = LocalInk.current
        // Five tabs (Home, Trips, Map, Tickets, Profile), one back stack each: a tab keeps its own screens, tapping it again goes to its top.
        var tab by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(PublitTab.HOME.id) }
        val homeNav = androidx.navigation.compose.rememberNavController()
        val tripsNav = androidx.navigation.compose.rememberNavController()
        val mapNav = androidx.navigation.compose.rememberNavController()
        val ticketsNav = androidx.navigation.compose.rememberNavController()
        val profileNav = androidx.navigation.compose.rememberNavController()
        fun navOf(id: String) = when (PublitTab.of(id)) {
            PublitTab.HOME -> homeNav
            PublitTab.TRIPS -> tripsNav
            PublitTab.MAP -> mapNav
            PublitTab.TICKETS -> ticketsNav
            PublitTab.PROFILE -> profileNav
        }
        val nav = navOf(tab)
        val entry by nav.currentBackStackEntryAsState()
        val route = entry?.destination?.route ?: tab
        // A route on another tab waits until that tab's screens are shown (its navigation graph is set when it is composed).
        var queued by remember { mutableStateOf<Pair<String, (androidx.navigation.NavController) -> Unit>?>(null) }
        /** Opens a tab, then runs [then] on its back stack. */
        fun openTab(id: String, then: (androidx.navigation.NavController) -> Unit = {}) { tab = PublitTab.of(id).id; queued = PublitTab.of(id).id to then }
        LaunchedEffect(queued) {
            val q = queued ?: return@LaunchedEffect
            queued = null
            q.second(navOf(q.first))
        }
        /** Plan, the native planner, on Home's stack: from "Where to?", an appointment, a planned connection. */
        fun openPlan() = openTab(PublitTab.HOME.id) { c ->
            runCatching { c.popBackStack(PublitTab.HOME.id, false) }
            c.navigate("plan") { launchSingleTop = true }
        }
        var savedLine by remember { mutableStateOf<io.github.elija7580.publit.data.SavedLine?>(null) }
        var pickFor by remember { mutableStateOf<Pair<String, (io.github.elija7580.publit.data.SavedPlace) -> Unit>?>(null) }
        val appContext = androidx.compose.ui.platform.LocalContext.current
        // Android's Auto Backup restores "onboarding done" on a reinstall, which skipped the onboarding and with it
        // the permission prompts. A fresh install (installed and never updated) whose stored install time is not this
        // one gets the onboarding again; an ordinary update keeps it done.
        val installTime = remember {
            runCatching { appContext.packageManager.getPackageInfo(appContext.packageName, 0) }.getOrNull()
        }
        val restoredOnFreshInstall = remember {
            installTime != null && installTime.firstInstallTime == installTime.lastUpdateTime &&
                prefs.getLong(ONBOARDING_INSTALL_KEY, -1L) != installTime.firstInstallTime
        }
        var onboarding by remember { mutableStateOf(!prefs.getBoolean(ONBOARDING_DONE_KEY, false) || restoredOnFreshInstall) }
        /** A fresh install gets the onboarding, not the "What's new" note. */
        val freshInstall = remember { onboarding }
        /** The "What's new" story opened from Profile, Settings or publit://whatsnew (without "Try it", as on iOS). */
        var storyOpen by remember { mutableStateOf(false) }
        val askLocation = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { vm.permissionResult() }
        val tripLink by openTrip.collectAsStateWithLifecycle()
        val linkContext = androidx.compose.ui.platform.LocalContext.current
        // Tickets from Wallet passes that update themselves (Publit#325), each at most every 6 hours, when the app comes to the front.
        val passUpdateScope = androidx.compose.runtime.rememberCoroutineScope()
        LifecycleResumeEffect(Unit) {
            passUpdateScope.launch { io.github.elija7580.publit.tickets.WalletPassUpdates.refresh(passes) }
            onPauseOrDispose { }
        }
        // P8: saved Transitous ids are dropped once on the first start of this build, with a one-line notice.
        var p8Notice by remember { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            io.github.elija7580.publit.sherlane.TransitousMigration.runOnce(linkContext, trips, favorites)
            p8Notice = io.github.elija7580.publit.sherlane.TransitousMigration.noticePending(linkContext)
        }
        // Trips saved on this phone are pushed to the account once it is signed in (the server's journeys).
        val accountState = io.github.elija7580.publit.data.SherlaneAuth.state.collectAsStateWithLifecycle().value
        LaunchedEffect(accountState) {
            if (accountState is io.github.elija7580.publit.data.AuthState.SignedIn) {
                io.github.elija7580.publit.sherlane.SherlaneJourneySync.pushMissing(trips.state.value.trips)
                io.github.elija7580.publit.sherlane.UsualRouteAlarms.rearmAll(linkContext)
            }
        }
        io.github.elija7580.publit.sherlane.UpdateNotice(build = io.github.elija7580.publit.BuildConfig.VERSION_CODE)
        if (p8Notice) {
            androidx.compose.material3.AlertDialog(
                onDismissRequest = { io.github.elija7580.publit.sherlane.TransitousMigration.noticeShown(linkContext); p8Notice = false },
                text = { androidx.compose.material3.Text(L10n.t(io.github.elija7580.publit.sherlane.TransitousMigration.NOTICE_TEXT)) },
                confirmButton = {
                    androidx.compose.material3.TextButton(onClick = {
                        io.github.elija7580.publit.sherlane.TransitousMigration.noticeShown(linkContext); p8Notice = false
                    }) { androidx.compose.material3.Text(L10n.t("OK")) }
                },
            )
        }
        var sharedRoute by remember { mutableStateOf<io.github.elija7580.publit.data.SharedRoute?>(null) }
        var pendingPass by remember { mutableStateOf<PendingImport?>(null) }
        /** A Wallet pass from another app waits for the Tickets tab's screens before its editor opens. */
        var openPassEditor by remember { mutableStateOf(false) }
        LaunchedEffect(tab, openPassEditor) {
            if (openPassEditor && tab == PublitTab.TICKETS.id) { openPassEditor = false; runCatching { ticketsNav.navigate("passedit?new=true") } }
        }
        val planScope = androidx.compose.runtime.rememberCoroutineScope()
        /** Plan around a ticket (iOS Publit#23, #24): to its start, arriving before it leaves, or on from its end. */
        fun planAround(pass: io.github.elija7580.publit.tickets.TicketPass, onward: Boolean) {
            val station = (if (onward) pass.destination else pass.origin) ?: return
            planScope.launch {
                val match = runCatching { client.geocode(station, null, L10n.locale.language.ifEmpty { "en" }) }.getOrNull()
                    ?.let { list -> list.firstOrNull { it.isStop } ?: list.firstOrNull() }
                if (match == null) {
                    android.widget.Toast.makeText(linkContext, L10n.f("No place found for %@.", station), android.widget.Toast.LENGTH_LONG).show()
                    return@launch
                }
                val at = Endpoint.At(match.name, io.github.elija7580.publit.core.LatLon(match.lat, match.lon))
                if (onward) {
                    plan.setTime(io.github.elija7580.publit.tickets.TicketPlan.onwardFrom(pass), false)
                    plan.route(at, null); plan.requestSearch()
                } else {
                    val by = io.github.elija7580.publit.tickets.TicketPlan.arriveBy(pass)
                    plan.setTime(by, by != null)
                    plan.route(Endpoint.Here, at)
                }
                openPlan()
            }
        }
        LaunchedEffect(tripLink) {
            val link = tripLink ?: return@LaunchedEffect
            openTrip.value = null
            if (link.startsWith("pkpass:")) {
                // A Wallet pass opened from another app: straight to the ticket editor.
                val file = java.io.File(linkContext.cacheDir, "opened.pkpass")
                val read = if (link == "pkpass:") runCatching {
                    io.github.elija7580.publit.tickets.WalletPassImport.read(file.readBytes())
                }.also { file.delete() } else null
                val r = read?.getOrNull()
                if (r != null) {
                    pendingPass = PendingImport(r.pass, null, null, 0, null); openTab(PublitTab.TICKETS.id); openPassEditor = true
                } else android.widget.Toast.makeText(linkContext, read?.exceptionOrNull()?.message ?: L10n.t("This file is not a Wallet pass Publit can read."), android.widget.Toast.LENGTH_LONG).show()
            } else if (link.startsWith("route:")) {
                sharedRoute = io.github.elija7580.publit.data.SharedRoute.parse(link.removePrefix("route:"))
                if (sharedRoute != null) openTab(PublitTab.HOME.id) { it.navigate("sharedroute") { launchSingleTop = true } }
            } else if (link.startsWith("place:")) {
                val parts = link.removePrefix("place:").split("|")
                if (parts.size == 3) {
                    plan.route(Endpoint.Here, Endpoint.At(parts[0], io.github.elija7580.publit.core.LatLon(parts[1].toDouble(), parts[2].toDouble())))
                    openPlan()
                } else android.widget.Toast.makeText(linkContext, L10n.t("No place found in what was shared. Share a place or a pin from a map app."), android.widget.Toast.LENGTH_LONG).show()
            } else if (link.startsWith("plan:")) {
                val planLink = io.github.elija7580.publit.data.PlanLink.parse(link.removePrefix("plan:"))
                if (planLink != null) { openPlan(); planScope.launch { plan.openLink(planLink) } }
            } else if (link.startsWith("alt:")) {
                val p = link.removePrefix("alt:").split("|")
                val to = p.getOrNull(4)?.toDoubleOrNull()?.let { lat -> p[5].toDoubleOrNull()?.let { lon -> Endpoint.At(p[3], io.github.elija7580.publit.core.LatLon(lat, lon)) } }
                val from = p.getOrNull(1)?.toDoubleOrNull()?.let { lat -> p[2].toDoubleOrNull()?.let { lon -> Endpoint.At(p[0], io.github.elija7580.publit.core.LatLon(lat, lon)) } }
                if (to != null) { plan.route(from ?: Endpoint.Here, to); openPlan() }
            } else if (link.startsWith("go:")) {
                val role = if (link == "go:work") io.github.elija7580.publit.data.PlaceRole.WORK else io.github.elija7580.publit.data.PlaceRole.HOME
                val p = favorites.state.value.place(role)
                if (p == null) openTab(PublitTab.HOME.id) else { plan.route(Endpoint.Here, Endpoint.At(role.title, p.coordinate)); openPlan() }
            } else if (link == "whatsnew:") {
                // publit://whatsnew: the story of this version, as from Settings (e.g. for the CI view check).
                storyOpen = true
            } else if (link == "map:") {
                // publit://map: the Map tab, e.g. for the website screenshots.
                openTab(PublitTab.MAP.id)
            } else if (link.startsWith("stop:")) {
                val (id, name) = link.removePrefix("stop:").split("|", limit = 2).let { it[0] to it.getOrElse(1) { "" } }
                openTab(PublitTab.HOME.id) { it.navigate("stop?id=${Uri.encode(id)}&name=${Uri.encode(name)}&exact=false") }
            } else openTab(PublitTab.TRIPS.id) { it.navigate("savedtrip?id=$link") { launchSingleTop = true } }
        }
        var tripTarget by remember { mutableStateOf<TripTarget?>(null) }
        /** The ride you are on and its line, for "Plan from this vehicle". */
        var onBoard by remember { mutableStateOf<Pair<io.github.elija7580.publit.data.Leg, String>?>(null) }
        val openTrip = { t: TripTarget -> tripTarget = t; nav.navigate("trip") }
        // Each open trip screen keeps its own trip: a stop's departures opened from a trip can open another trip, and back returns to the first.
        val tripTargets = remember { mutableMapOf<String, TripTarget>() }
        val tabs = listOf(
            Triple(PublitTab.HOME.id, L10n.t("Home"), androidx.compose.material.icons.Icons.Filled.Home),
            Triple(PublitTab.TRIPS.id, L10n.t("Trips"), androidx.compose.material.icons.Icons.Filled.DateRange),
            Triple(PublitTab.MAP.id, L10n.t("Map"), androidx.compose.material.icons.Icons.Filled.Map),
            Triple(PublitTab.TICKETS.id, L10n.t("Tickets"), androidx.compose.material.icons.Icons.Filled.ConfirmationNumber),
            Triple(PublitTab.PROFILE.id, L10n.t("Profile"), androidx.compose.material.icons.Icons.Filled.Person),
        )
        androidx.compose.material3.Scaffold(
            containerColor = ink.ground,
            contentWindowInsets = androidx.compose.foundation.layout.WindowInsets(0),
            bottomBar = { androidx.compose.foundation.layout.Column {
                if (!route.startsWith("savedtrip")) LiveTripBar(trips, client) { t -> nav.navigate("savedtrip?id=${t.id}") { launchSingleTop = true } }
                androidx.compose.material3.NavigationBar(containerColor = ink.surface, tonalElevation = 0.dp) {
                    tabs.forEach { (r, title, icon) ->
                        val selected = tab == r
                        NavigationBarItem(
                            selected = selected,
                            onClick = { if (selected) runCatching { nav.popBackStack(r, false) } else tab = r },
                            icon = { androidx.compose.material3.Icon(icon, null) }, label = { Text(title) },
                            colors = androidx.compose.material3.NavigationBarItemDefaults.colors(
                                selectedIconColor = ink.ink, selectedTextColor = ink.ink, indicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                                unselectedIconColor = ink.muted, unselectedTextColor = ink.muted),
                        )
                    }
                }
            } },
        ) { padding ->
            // Back on a tab's top screen goes to Home, as leaving a tab on iOS.
            androidx.activity.compose.BackHandler(enabled = tab != PublitTab.HOME.id && entry?.destination?.route == tab) { tab = PublitTab.HOME.id }
            androidx.compose.runtime.key(tab) {
            androidx.navigation.compose.NavHost(nav, startDestination = tab, modifier = Modifier.padding(padding)) {
                composable(PublitTab.HOME.id) {
                    HomeScreen(vm, client, favorites, HomeActions(
                        onOpenMap = { tab = PublitTab.MAP.id },
                        onRoute = { name, at -> goNow.route(Endpoint.Here, Endpoint.At(name, at)); nav.navigate("gonow") { launchSingleTop = true } },
                        onOpenStop = { id, name, exact -> nav.navigate("stop?id=${Uri.encode(id)}&name=${Uri.encode(name)}&exact=$exact") },
                        onOpenDeparture = { st, g -> openTrip(TripTarget(st, g.name, g.id, g.coordinate)) },
                    ))
                }
                composable("placepick") {
                    val pick = pickFor
                    if (pick == null) LaunchedEffect(Unit) { nav.popBackStack() } else
                    PlaceSearch(plan, allowHere = false, onBack = { pickFor = null; nav.popBackStack() },
                        onMatch = { m -> pick.second(io.github.elija7580.publit.data.SavedPlace.of(m)); pickFor = null; nav.popBackStack() }) { }
                }
                composable("stop?id={id}&name={name}&exact={exact}") { e ->
                    val a = e.arguments
                    StopScreen(client, favorites, a?.getString("id").orEmpty(), a?.getString("name").orEmpty(), a?.getString("exact") == "true", onBack = { nav.popBackStack() },
                        onOpenTrip = { st -> openTrip(TripTarget(st, a?.getString("name").orEmpty(), a?.getString("id").orEmpty(), st.place.coordinate)) },
                        onOpenLine = { l -> savedLine = l; nav.navigate("line") })
                }
                // The Map tab: our map page in a web view (its planner, stops and vehicles).
                composable(PublitTab.MAP.id) {
                    val favouriteScope = androidx.compose.runtime.rememberCoroutineScope()
                    // A "See on map" or "Show alternatives" request from a trip screen, handed over once.
                    val mapInputs = androidx.compose.runtime.remember { io.github.elija7580.publit.sherlane.PendingMapInputs.take() }
                    // The favourite stops of the account flag their stars on the map.
                    var flagged by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf<List<String>>(emptyList()) }
                    androidx.compose.runtime.LaunchedEffect(Unit) {
                        if (io.github.elija7580.publit.data.SherlaneAuth.state.value is io.github.elija7580.publit.data.AuthState.SignedIn) {
                            flagged = try {
                                io.github.elija7580.publit.sherlane.SherlaneFavourites.list().map { it.stationOnestopId }
                            } catch (e: kotlinx.coroutines.CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                emptyList()
                            }
                        }
                    }
                    androidx.compose.foundation.layout.Box(Modifier.fillMaxSize().tourTarget(TourTarget.STATION_MAP)) {
                    OurMapScreen(onBack = { tab = PublitTab.HOME.id },
                        // The planner's chosen route opens its prices (P7, fares/price).
                        onJourney = { legs -> io.github.elija7580.publit.sherlane.PendingJourneyLegs.json = legs; nav.navigate("journeyprice") },
                        // The star: the server's favourite stops when signed in, else the app's own favourites on this phone.
                        onStopStar = { stationId, onestopId, name, isDock ->
                            if (io.github.elija7580.publit.data.SherlaneAuth.state.value is io.github.elija7580.publit.data.AuthState.SignedIn) {
                                // The account's list decides; the phone's list (what Home shows) follows it.
                                favouriteScope.launch {
                                    try {
                                        val nowFavourite = io.github.elija7580.publit.sherlane.SherlaneFavourites.toggle(stationId, onestopId, name, isDock)
                                        val local = favorites.state.value.items.firstOrNull { it.id == onestopId || it.stopId == onestopId }
                                        if (nowFavourite && local == null && !isDock) {
                                            io.github.elija7580.publit.sherlane.GuestFavourites.toggle(favorites, stationId, onestopId, name)
                                        } else if (!nowFavourite && local != null) {
                                            favorites.toggle(local)
                                        }
                                    } catch (e: kotlinx.coroutines.CancellationException) {
                                        throw e
                                    } catch (e: Exception) {
                                        android.util.Log.w("PublitApp", "favourite stop not saved: ${e.javaClass.simpleName}")
                                    }
                                }
                            } else {
                                io.github.elija7580.publit.sherlane.GuestFavourites.launchToggle(favouriteScope, favorites, stationId, onestopId, name)
                            }
                        },
                        onReport = { id -> nav.navigate("feedback?station=$id") },
                        extraQuery = io.github.elija7580.publit.sherlane.MapLinks.pageQuery(flagged, mapInputs?.plan),
                        fragment = mapInputs?.fragment.orEmpty())
                    }
                }
                composable("usual") {
                    io.github.elija7580.publit.sherlane.UsualRoutesScreen(savedTrips = trips.state.collectAsStateWithLifecycle().value.trips, onBack = { nav.popBackStack() })
                }
                composable("importtickets") { io.github.elija7580.publit.sherlane.TicketImportScreen(onBack = { nav.popBackStack() }) }
                composable("shop") { io.github.elija7580.publit.sherlane.ShopScreen(onBack = { nav.popBackStack() }) }
                composable("feedback?station={station}") { e ->
                    io.github.elija7580.publit.sherlane.FeedbackScreen(stationId = e.arguments?.getString("station")?.toIntOrNull(), onBack = { nav.popBackStack() })
                }
                composable("journeyprice") {
                    io.github.elija7580.publit.sherlane.JourneyPriceScreen(legsJson = io.github.elija7580.publit.sherlane.PendingJourneyLegs.json, onBack = { nav.popBackStack() })
                }
                composable("trip") { e ->
                    val t = tripTargets[e.id] ?: tripTarget?.also { tripTargets[e.id] = it }
                    if (t == null) LaunchedEffect(Unit) { nav.popBackStack() } else
                    TripScreen(client, favorites, t, onBack = { nav.popBackStack() }, onTrack = { tripTarget = t; nav.navigate("trackvehicle") },
                        onPlanFromVehicle = { leg -> onBoard = leg to t.stopTime.lineName; nav.navigate("onboard") },
                        onDepartures = { p -> p.boardId?.let { id -> nav.navigate("stop?id=${Uri.encode(id)}&name=${Uri.encode(p.name)}&exact=false") } }) { from, to ->
                        fun ep(p: io.github.elija7580.publit.data.Place) = Endpoint.At(p.name, p.coordinate)
                        plan.route(from?.let(::ep) ?: Endpoint.Here, to?.let(::ep))
                        openPlan()
                    }
                }
                composable("plan") {
                    PlanScreen(plan, onSettings = { openTab(PublitTab.PROFILE.id) { c -> c.navigate("settings") { launchSingleTop = true } } }, saved = favorites.state.collectAsStateWithLifecycle().value.items, favorites = favorites, onSetRole = { role, p -> favorites.set(p, role) }) { it, from, to -> TripActionBar(trips, it, from, to) { t -> nav.navigate("savedtrip?id=${t.id}") } }
                }
                composable("savedtrip?id={id}&details={details}", arguments = listOf(
                    androidx.navigation.navArgument("details") { type = androidx.navigation.NavType.BoolType; defaultValue = false })) { e ->
                    SavedTripScreen(client, trips, e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() },
                        detailsFirst = e.arguments?.getBoolean("details") ?: false,
                        onPlanFromVehicle = { ride, lineName -> onBoard = ride to lineName; nav.navigate("onboard") },
                        // "See on map" and "Show alternatives" open the Map tab with the trip's request.
                        onOpenMap = { request ->
                            io.github.elija7580.publit.sherlane.PendingMapInputs.set(request)
                            openTab(PublitTab.MAP.id) { it.navigate(PublitTab.MAP.id) { launchSingleTop = true } }
                        }) {
                        TripPasses(passes, it.id, it.startTime, onOpen = { id -> nav.navigate("pass?id=$id") }, onAdd = { nav.navigate("passimport?trip=${it.id}") })
                    }
                }
                composable(PublitTab.TRIPS.id) {
                    TripsScreen(trips, passes, TripsActions(
                        onOpenTrip = { id -> nav.navigate("savedtrip?id=$id&details=true") },
                        onOpenUsual = { nav.navigate("usual") },
                        onPlanTrip = { openPlan() },
                        onFromTickets = { tab = PublitTab.TICKETS.id },
                        onOpenPass = { id -> openTab(PublitTab.TICKETS.id) { it.navigate("pass?id=$id") } },
                        // A dated journey with no trip saved on this phone: its prices (the legs travel as the price screen reads them).
                        onOpenJourney = { journey ->
                            io.github.elija7580.publit.sherlane.PendingJourneyLegs.json = io.github.elija7580.publit.sherlane.RouteLegs.toJson(journey.routeLegs)
                            nav.navigate("journeyprice")
                        },
                    ))
                }
                composable(PublitTab.TICKETS.id) {
                    val signedIn = io.github.elija7580.publit.data.SherlaneAuth.state.collectAsStateWithLifecycle().value is io.github.elija7580.publit.data.AuthState.SignedIn
                    TicketsTab(passes, onAddFromPhoto = if (signedIn) ({ nav.navigate("importtickets") }) else null, onOpen = { id -> nav.navigate("pass?id=$id") }, onAdd = { nav.navigate("passimport?trip=") },
                        onArchive = { nav.navigate("passarchive") },
                        // A ready AI reading: the ticket editor opens with what the reading gave, to be checked and saved as a new ticket.
                        onOpenReading = { form ->
                            pendingPass = PendingImport(io.github.elija7580.publit.tickets.TicketPass.of(form.toDraft(), null), null, null, 0, null)
                            nav.navigate("passedit?new=true")
                        })
                }
                composable("pass?id={id}") { e ->
                    PassDetailScreen(passes, e.arguments?.getString("id").orEmpty(), onBack = { nav.popBackStack() },
                        onPlan = { pass, onward -> planAround(pass, onward) }) { id ->
                        passes.pass(id)?.let { pendingPass = PendingImport(it, null, null, 0, null); nav.navigate("passedit?new=false") }
                    }
                }
                composable("passarchive") { PassArchiveScreen(passes, onBack = { nav.popBackStack() }) { nav.navigate("pass?id=$it") } }
                composable("passimport?trip={trip}") { e ->
                    PassImportScreen(passes, e.arguments?.getString("trip")?.takeIf { it.isNotEmpty() }, onBack = { nav.popBackStack() }) {
                        pendingPass = it; nav.navigate("passedit?new=true") { popUpTo("passimport?trip={trip}") { inclusive = true } }
                    }
                }
                composable("passedit?new={new}") { e ->
                    val pending = pendingPass
                    if (pending == null) LaunchedEffect(Unit) { nav.popBackStack() } else {
                        val isNew = e.arguments?.getString("new") == "true"
                        PassEditorScreen(passes, pending, isNew, onCancel = { nav.popBackStack() }) { saved ->
                            pendingPass = null
                            nav.popBackStack()
                            if (isNew) nav.navigate("pass?id=${saved.id}")
                        }
                    }
                }
                composable("aboard") {
                    // "I'm already on board": pick the vehicle nearby, then Plan from this vehicle replaces this page.
                    AboardScreen(client, vm.state.value.fix?.coordinate, onBack = { nav.popBackStack() }) { ride, lineName ->
                        onBoard = ride to lineName
                        nav.navigate("onboard") { popUpTo("aboard") { inclusive = true } }
                    }
                }
                composable("onboard") {
                    val o = onBoard
                    if (o == null) LaunchedEffect(Unit) { nav.popBackStack() } else
                    OnBoardPlanScreen(client, plan, trips, o.first, o.second, onBack = { nav.popBackStack() }) { t -> nav.navigate("savedtrip?id=${t.id}") }
                }
                composable("trackvehicle") {
                    val t = tripTarget
                    if (t == null) LaunchedEffect(Unit) { nav.popBackStack() } else VehicleTrackingScreen(client, t) { nav.popBackStack() }
                }
                composable("line") {
                    val l = savedLine
                    if (l == null) LaunchedEffect(Unit) { nav.popBackStack() } else
                    LineDetailScreen(client, favorites, l, onBack = { nav.popBackStack() }) { st -> openTrip(TripTarget(st, l.stopName, l.stopId, l.coordinate)) }
                }
                composable("gonow") {
                    GoNowScreen(goNow, onBack = { goNow.open(null); nav.popBackStack() }, saved = favorites.state.collectAsStateWithLifecycle().value.items,
                        onSetRole = { role, p -> favorites.set(p, role) }) { it, from, to -> TripActionBar(trips, it, from, to) { t -> nav.navigate("savedtrip?id=${t.id}") } }
                }
                composable("sharedroute") {
                    val r = sharedRoute
                    if (r == null) LaunchedEffect(Unit) { nav.popBackStack() } else
                    SharedRouteScreen(client, trips, r, onBack = { nav.popBackStack() },
                        onSearch = { plan.route(Endpoint.At(r.fromName, r.from), Endpoint.At(r.toName, r.to)); openPlan() },
                        onStarted = { t -> nav.navigate("savedtrip?id=${t.id}") })
                }
                composable(PublitTab.PROFILE.id) {
                    ProfileScreen(onOpen = { r -> nav.navigate(r) { launchSingleTop = true } }, onWhatsNew = { storyOpen = true },
                        onTour = { TourGuide.start() })
                }
                composable("settings?page={page}", arguments = listOf(
                    androidx.navigation.navArgument("page") { type = androidx.navigation.NavType.StringType; defaultValue = "" })) { e ->
                    val page = e.arguments?.getString("page").orEmpty()
                    SettingsScreen(prefs, initialPage = SettingsCategory.entries.firstOrNull { it.name == page }, onStory = { storyOpen = true }) { nav.popBackStack() }
                }
                composable("account") { AccountScreen(onBack = { nav.popBackStack() }) }
                composable("personal") { PersonalInfoScreen(onBack = { nav.popBackStack() }) }
                composable("password") { ChangePasswordScreen(onBack = { nav.popBackStack() }) }
                composable("travellers") { SavedTravellersScreen(onBack = { nav.popBackStack() }) }
                composable("signinmethods") { SignInMethodsScreen(onBack = { nav.popBackStack() }) }
                composable("language") { LanguageScreen(onBack = { nav.popBackStack() }) }
                composable("appearance") { AppearanceScreen(onBack = { nav.popBackStack() }) }
            }
            }
        }
        // Location, and on Android 13+ notifications (trip reminders, disruptions), asked together at the start.
        val requestLocation = {
            val wanted = mutableListOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
            if (android.os.Build.VERSION.SDK_INT >= 33) wanted += Manifest.permission.POST_NOTIFICATIONS
            askLocation.launch(wanted.toTypedArray())
        }
        val nearbyAccess by vm.state.collectAsStateWithLifecycle()
        val needsLocation = nearbyAccess.access == LocationAccess.NOT_ASKED
        // The guided tour (onboarding, or again from Profile) over the tabs; it opens the tabs itself.
        LaunchedEffect(Unit) {
            TourGuide.showTab = { t -> openTab(t) { c -> runCatching { c.popBackStack(t, false) } } }
            TourGuide.onEnd = {
                prefs.edit().putBoolean(TourGuide.DONE_KEY, true).apply()
                // Ended before its location step: the location is asked now.
                if (vm.state.value.access == LocationAccess.NOT_ASKED) requestLocation()
            }
        }
        TourOverlay(needsLocation, onAskLocation = requestLocation)
        if (onboarding) androidx.compose.material3.Surface(Modifier.fillMaxSize(), color = ink.ground) {
            fun done() {
                prefs.edit().putBoolean(ONBOARDING_DONE_KEY, true)
                    .putLong(ONBOARDING_INSTALL_KEY, installTime?.firstInstallTime ?: -1L).apply()
                onboarding = false
            }
            OnboardingScreen(
                onSkip = { requestLocation(); done() },
                onTour = { done(); TourGuide.start() })
        }
        // A moment of the logo while location and the first departures load underneath.
        var splash by remember { mutableStateOf(!onboarding) }
        val nearbyState by vm.state.collectAsStateWithLifecycle()
        LaunchedEffect(Unit) { kotlinx.coroutines.delay(2500); splash = false }
        LaunchedEffect(nearbyState.groups.isNotEmpty()) { if (nearbyState.groups.isNotEmpty()) { kotlinx.coroutines.delay(900); splash = false } }
        androidx.compose.animation.AnimatedVisibility(splash, enter = androidx.compose.animation.EnterTransition.None,
            exit = androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(250))) { LaunchSplash() }
        CrashDialog(crashReport)
        // After each update: what's new; never over the onboarding.
        WhatsNewAfterUpdate(prefs, freshInstall, ready = !onboarding && !splash,
            onTry = { _ -> openTab(PublitTab.HOME.id) })
        if (storyOpen) io.github.elija7580.publit.data.ReleaseStory.all.firstOrNull()?.let { story ->
            ReleaseStoryScreen(story, onTry = null) { storyOpen = false }
        }
    }
}


/**
 * The report of the last crash, shown at the next start. Send posts the cleaned text to the business API and
 * deletes the file; Don't send deletes it. Dismissing without answering keeps the file, so it is asked again.
 */
@Composable
private fun CrashDialog(report: String?) {
    val context = LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var shown by remember { mutableStateOf(report != null) }
    var sending by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    if (!shown || report == null) return
    val text = remember(report) { io.github.elija7580.publit.core.CrashReportText.clean(report) }
    AlertDialog(
        onDismissRequest = { shown = false },
        title = { Text(L10n.t("Publit closed unexpectedly")) },
        text = {
            Column {
                Text(L10n.t("Send a crash report so we can fix it? You can read it first."), fontSize = 14.sp)
                Spacer(Modifier.height(8.dp))
                Text(text, fontSize = 10.sp, lineHeight = 12.sp, fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
                    modifier = Modifier.height(220.dp).verticalScroll(rememberScrollState()))
                if (failed) {
                    Spacer(Modifier.height(8.dp))
                    Text(L10n.t("Couldn't send the report. We'll ask again next time."), fontSize = 14.sp)
                }
            }
        },
        confirmButton = {
            TextButton(enabled = !sending, onClick = {
                sending = true
                failed = false
                scope.launch {
                    try {
                        io.github.elija7580.publit.sherlane.SherlaneFeedback.sendCrash(report)
                        io.github.elija7580.publit.CrashLog(context).delete()
                        shown = false
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        failed = true
                    } finally {
                        sending = false
                    }
                }
            }) { Text(L10n.t("Send")) }
        },
        dismissButton = {
            TextButton(enabled = !sending, onClick = {
                io.github.elija7580.publit.CrashLog(context).delete()
                shown = false
            }) { Text(L10n.t("Don't send")) }
        },
    )
}


/**
 * The bar above the tabs while a saved trip is on (LiveTripBar on iOS): 30 min before leaving until
 * 5 min after arrival, or the trip started by hand. ▶ starts the trip; a started trip is a dark live bar
 * with a ring for the trip so far, what to do now and a big countdown. Tap or swipe up opens the trip.
 */
@Composable
fun LiveTripBar(store: io.github.elija7580.publit.data.TripStore, client: io.github.elija7580.publit.data.TransitousClient? = null,
                onOpen: (io.github.elija7580.publit.data.SavedTrip) -> Unit) {
    val ink = LocalInk.current
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val prefs = remember { ctx.getSharedPreferences("publit", android.content.Context.MODE_PRIVATE) }
    var hiddenId by remember { mutableStateOf(prefs.getString("liveBarHiddenTrip", "") ?: "") }
    val state by store.state.collectAsStateWithLifecycle()
    val now by androidx.compose.runtime.produceState(java.time.Instant.now()) { while (true) { kotlinx.coroutines.delay(15_000); value = java.time.Instant.now() } }
    val active = state.activeId?.let { id -> state.trips.firstOrNull { it.id == id } }
        ?.takeIf { it.endTime.plusSeconds(300) >= now && it.startTime.minusSeconds(3 * 3600) <= now }
    // A started trip always shows, also when its bar was hidden before it was started (iOS build 99).
    val trip = io.github.elija7580.publit.data.LiveBar.shown(
        active ?: state.trips.filter { t -> t.startTime.minusSeconds(1800) <= now && t.endTime.plusSeconds(300) >= now }.minByOrNull { it.startTime },
        state.activeId, hiddenId) ?: return
    // Live times every 90 s while the app is open.
    if (client != null) LaunchedEffect(trip.id) {
        while (true) {
            val t = store.trip(trip.id) ?: break
            if (t.endTime <= java.time.Instant.now()) break
            runCatching { TripSession.refresh(ctx, client, store, t) }
            kotlinx.coroutines.delay(90_000)
        }
    }
    val it = trip.itinerary
    val started = active?.id == trip.id
    val status = io.github.elija7580.publit.data.TripStatus.at(now, it, countdown = !started)
    val leg = it.transitLegs.firstOrNull { l -> l.endTime > now }
    val total = maxOf(it.endTime.epochSecond - it.startTime.epochSecond, 60).toFloat()
    val progress = ((now.epochSecond - it.startTime.epochSecond) / total).coerceIn(0f, 1f)
    val cancelled = status.phase == io.github.elija7580.publit.data.TripStatus.Phase.CANCELLED
    val arrived = status.phase == io.github.elija7580.publit.data.TripStatus.Phase.ARRIVED
    val tint = if (cancelled) ink.danger else if (status.delayMinutes > 0) ink.delay else ink.ink
    var pull by remember { mutableStateOf(0f) }
    Surface(
        Modifier.fillMaxWidth().padding(horizontal = 10.dp).padding(bottom = 6.dp)
            .offset { androidx.compose.ui.unit.IntOffset(0, pull.toInt()) }
            .pointerInput(trip.id) {
                detectVerticalDragGestures(onDragEnd = { if (pull < -30) onOpen(trip); pull = 0f }, onDragCancel = { pull = 0f }) { _, d -> pull = (pull + d * 0.4f).coerceIn(-48f, 0f) }
            }
            .clickable { onOpen(trip) },
        shape = RoundedCornerShape(if (started) 24.dp else 22.dp), color = if (started) ink.ink else ink.surface,
        border = if (started) null else androidx.compose.foundation.BorderStroke(1.dp, if (cancelled || status.delayMinutes > 0) tint.copy(alpha = 0.35f) else ink.hairline),
        shadowElevation = 6.dp,
    ) {
        Box {
            Box(Modifier.align(Alignment.TopCenter).padding(top = 3.dp).width(24.dp).height(3.dp)
                .background(if (started) ink.onInk.copy(alpha = 0.35f) else ink.ink.copy(alpha = 0.2f), RoundedCornerShape(50)))
            Row(Modifier.padding(horizontal = 12.dp, vertical = if (started) 10.dp else 8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (started) {
                    // Like a running workout: a ring for the trip so far, what to do now, a big countdown.
                    Box(Modifier.size(42.dp), contentAlignment = Alignment.Center) {
                        androidx.compose.foundation.Canvas(Modifier.fillMaxSize()) {
                            val st = androidx.compose.ui.graphics.drawscope.Stroke(4.dp.toPx(), cap = androidx.compose.ui.graphics.StrokeCap.Round)
                            drawArc(ink.onInk.copy(alpha = 0.18f), 0f, 360f, false, style = st)
                            drawArc(androidx.compose.ui.graphics.Color(0xFFFFC21A), -90f, 360f * maxOf(progress, 0.02f), false, style = st)
                        }
                        androidx.compose.material3.Icon(when {
                            arrived -> androidx.compose.material.icons.Icons.Filled.Flag
                            cancelled -> androidx.compose.material.icons.Icons.Filled.Warning
                            leg != null && leg.startTime <= now -> modeIcon(leg.mode)
                            else -> androidx.compose.material.icons.Icons.AutoMirrored.Filled.DirectionsWalk
                        }, null, Modifier.size(18.dp), tint = ink.onInk)
                    }
                    Spacer(Modifier.width(12.dp))
                    androidx.compose.foundation.layout.Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(6.dp).background(if (cancelled) ink.danger else ink.live, androidx.compose.foundation.shape.CircleShape))
                            Spacer(Modifier.width(5.dp))
                            Text(L10n.t("Live trip").uppercase(), fontSize = 10.sp, fontWeight = FontWeight.Bold, color = ink.onInk.copy(alpha = 0.7f))
                            if (leg != null && leg.startTime <= now.plusSeconds(1800)) { Spacer(Modifier.width(6.dp)); LineBadge(leg) }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(status.headline, fontWeight = FontWeight.Bold, fontSize = 15.sp, color = ink.onInk, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                            if (status.delayMinutes > 0) Text(" +${status.delayMinutes}", fontWeight = FontWeight.Bold, fontSize = 12.sp, color = ink.delay)
                        }
                        Text(status.detail.ifEmpty { trip.toName }, fontSize = 12.sp, color = ink.onInk.copy(alpha = 0.7f), maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    }
                    val mins = ((status.nextEvent.epochSecond - now.epochSecond + 59) / 60)
                    if (!arrived && !cancelled && mins >= 0) {
                        androidx.compose.foundation.layout.Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(horizontal = 6.dp)) {
                            if (mins < 60) {
                                Text("$mins", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = ink.onInk)
                                Text(L10n.t("min"), fontSize = 10.sp, fontWeight = FontWeight.SemiBold, color = ink.onInk.copy(alpha = 0.7f))
                            } else Text(io.github.elija7580.publit.core.Fmt.time(status.nextEvent, it.legs.firstOrNull()?.from?.tz), fontWeight = FontWeight.Bold, color = ink.onInk)
                        }
                    }
                    androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Filled.KeyboardArrowUp, L10n.t("Open trip"), tint = ink.onInk.copy(alpha = 0.5f))
                    // Ends the trip, not only the bar: reminders and the live notification stop with it (iOS build 99).
                    androidx.compose.material3.IconButton(onClick = {
                        hiddenId = trip.id; prefs.edit().putString("liveBarHiddenTrip", trip.id).apply()
                        TripSession.stop(ctx, store, trip)
                    }, modifier = Modifier.size(32.dp)) {
                        androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Filled.Clear, L10n.t("End trip"), tint = ink.onInk.copy(alpha = 0.7f), modifier = Modifier.size(18.dp))
                    }
                } else {
                    if (leg != null) LineBadge(leg) else androidx.compose.material3.Icon(
                        if (arrived) androidx.compose.material.icons.Icons.Filled.Flag else androidx.compose.material.icons.Icons.AutoMirrored.Filled.DirectionsWalk, null, Modifier.width(28.dp))
                    Spacer(Modifier.width(10.dp))
                    androidx.compose.foundation.layout.Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(status.headline, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                            if (status.delayMinutes > 0) Text(" +${status.delayMinutes}", fontWeight = FontWeight.Bold, fontSize = 12.sp, color = ink.delay)
                        }
                        Text(status.detail.ifEmpty { trip.toName }, fontSize = 12.sp, color = ink.muted, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                        androidx.compose.material3.LinearProgressIndicator(progress = { progress }, color = tint, trackColor = ink.fill,
                            modifier = Modifier.fillMaxWidth().padding(top = 4.dp).height(4.dp))
                    }
                    if (!arrived && !cancelled) {
                        Spacer(Modifier.width(8.dp))
                        Box(Modifier.size(36.dp).background(androidx.compose.ui.graphics.Color(0xFFFFC21A), androidx.compose.foundation.shape.CircleShape)
                            .clickable { TripSession.start(ctx, store, trip); onOpen(trip) }, contentAlignment = Alignment.Center) {
                            androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Filled.PlayArrow, L10n.t("Start trip"), tint = androidx.compose.ui.graphics.Color.Black)
                        }
                    }
                    androidx.compose.material3.IconButton(onClick = { hiddenId = trip.id; prefs.edit().putString("liveBarHiddenTrip", trip.id).apply() }, modifier = Modifier.size(32.dp)) {
                        androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Filled.Clear, L10n.t("Hide"), tint = ink.muted, modifier = Modifier.size(18.dp))
                    }
                }
            }
        }
    }
}

/** A route someone shared (SharedRouteView on iOS): fetched again with its live state. */
@Composable
fun SharedRouteScreen(client: io.github.elija7580.publit.data.TransitousClient, trips: io.github.elija7580.publit.data.TripStore,
                      route: io.github.elija7580.publit.data.SharedRoute, onBack: () -> Unit, onSearch: () -> Unit,
                      onStarted: (io.github.elija7580.publit.data.SavedTrip) -> Unit) {
    val ink = LocalInk.current
    var it by remember { mutableStateOf<io.github.elija7580.publit.data.Itinerary?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(route) {
        failed = false
        it = route.itineraryId?.let { id -> runCatching { client.refresh(id) }.getOrNull() }
            // No ID (a link from the publit.eu planner) or one that no longer works: the same connection by searching.
            ?: runCatching { route.match(client.plan(route.from, route.to, route.departure.minusSeconds(300), false).itineraries) }
                .getOrNull()
        if (it == null) failed = true
    }
    val loaded = it
    when {
        loaded != null -> ItineraryDetail(loaded, onBack, title = route.toName, tickets = { ConnectionTickets(loaded) },
            bar = { TripActionBar(trips, loaded, route.fromName, route.toName, onStarted) })
        else -> androidx.compose.foundation.layout.Column(Modifier.fillMaxSize().statusBarsPadding()) {
            androidx.compose.material3.IconButton(onClick = onBack) { androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
            androidx.compose.foundation.layout.Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(12.dp, Alignment.CenterVertically)) {
                if (!failed) LogoLoader() else {
                    Text(L10n.t("This route could not be loaded."), fontWeight = FontWeight.SemiBold, fontSize = 18.sp)
                    Text(route.fromName + " → " + route.toName, color = ink.muted)
                    Text(L10n.t("It may be too old or no longer in the timetable. You can search for it again."), color = ink.muted)
                    InkButton(L10n.t("Search this route"), onClick = onSearch)
                }
            }
        }
    }
}
