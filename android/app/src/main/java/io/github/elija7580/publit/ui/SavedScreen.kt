package io.github.elija7580.publit.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onPlaced
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Work
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.PlaceRole
import io.github.elija7580.publit.data.SavedLine
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant

/** The Saved tab (FavoritesView on iOS): Home and Work, lines, stops, places. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SavedScreen(store: FavoritesStore, trips: io.github.elija7580.publit.data.TripStore, onOpenTrip: (String) -> Unit, onPastTrips: () -> Unit,
                onRoute: (SavedPlace) -> Unit, onOpenStop: (SavedPlace) -> Unit,
                onOpenLine: (SavedLine) -> Unit, onSearch: (title: String, (SavedPlace) -> Unit) -> Unit, onSettings: () -> Unit,
                onConnection: (io.github.elija7580.publit.data.SavedConnection) -> Unit = {}, client: TransitousClient? = null,
                onCommute: (io.github.elija7580.publit.data.SavedConnection, io.github.elija7580.publit.data.Commute) -> Unit = { c, _ -> onConnection(c) }) {
    val ink = LocalInk.current
    val s by store.state.collectAsStateWithLifecycle()
    val context = androidx.compose.ui.platform.LocalContext.current
    var removed by remember { mutableStateOf<IndexedValue<SavedPlace>?>(null) }
    val accessibility = androidx.compose.ui.platform.LocalAccessibilityManager.current
    LaunchedEffect(removed) {
        if (removed == null) return@LaunchedEffect
        kotlinx.coroutines.delay(accessibility?.calculateRecommendedTimeoutMillis(8000L, containsText = true, containsControls = true) ?: 8000L)
        removed = null
    }
    fun remove(p: SavedPlace) {
        val items = store.state.value.items
        val index = items.indexOfFirst { it.id == p.id }
        if (index < 0) return
        removed = IndexedValue(index, items[index])
        store.remove(p.id)
    }
    // The quiet "Support Publit" card at the end (`SupportNudge`): only after ten arrived trips.
    var showSupport by remember { mutableStateOf(io.github.elija7580.publit.core.SupportNudge.shouldShow(context)) }
    // Smart Commute (#444): commutes per connection, a learned regular trip, and the connection being set up.
    val commutes = (context.applicationContext as? io.github.elija7580.publit.PublitApplication)?.commutes
    var commuteTick by remember { mutableStateOf(0) }
    var editing by remember { mutableStateOf<Pair<io.github.elija7580.publit.data.SavedConnection, io.github.elija7580.publit.data.Commute?>?>(null) }
    val prefs = remember { context.getSharedPreferences("publit", android.content.Context.MODE_PRIVATE) }
    val tripState by trips.state.collectAsStateWithLifecycle()
    val commuteMap = remember(commuteTick, s.connections) { commutes?.commutes().orEmpty() }
    val suggestion = remember(tripState.travelLog.size, commuteTick, s.connections) {
        if (commutes == null || !prefs.getBoolean(io.github.elija7580.publit.data.CommuteLearning.ENABLED, true)) null
        else {
            val skip = commutes.dismissed() + s.connections.filter { commuteMap[it.id] != null }
                .map { io.github.elija7580.publit.data.CommuteLearning.key(it.from, it.to) }
            io.github.elija7580.publit.data.CommuteLearning.suggest(tripState.travelLog, skip, Instant.now())
        }
    }
    LaunchedEffect(s.connections) { commutes?.keepOnly(s.connections.map { it.id }.toSet()) }
    // "New commute": the start, then the destination (each its own search screen, this screen is away meanwhile), then the sheet.
    val newFrom by NewCommute.from
    val newPair by NewCommute.pair
    LaunchedEffect(newFrom) {
        val f = newFrom ?: return@LaunchedEffect
        NewCommute.from.value = null
        onSearch(L10n.t("Destination")) { to -> if (to.id != f.id) NewCommute.pair.value = f to to }
    }
    LaunchedEffect(newPair) {
        val (f, t) = newPair ?: return@LaunchedEffect
        NewCommute.pair.value = null
        editing = io.github.elija7580.publit.data.SavedConnection.of(f.name, f.coordinate, t.name, t.coordinate) to null
    }
    val plainConnections = s.connections.filter { commuteMap[it.id] == null }
    val commuteScope = androidx.compose.runtime.rememberCoroutineScope()
    val askNotifications = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { }
    Column(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.weight(1f).fillMaxWidth().statusBarsPadding(), verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(bottom = 24.dp)) {
            item("title") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(L10n.t("Saved"), fontWeight = FontWeight.Bold, fontSize = 32.sp, modifier = Modifier.weight(1f).padding(horizontal = 16.dp, vertical = 12.dp))
                    IconButton(onClick = onSettings) { Icon(Icons.Filled.Settings, L10n.t("Settings")) }
                    IconButton(onClick = { onSearch(L10n.t("Save a place")) { p -> if (!store.state.value.contains(p)) store.toggle(p) } },
                        modifier = Modifier.padding(end = 8.dp)) { Icon(Icons.Filled.Add, L10n.t("Add")) }
                }
            }
            item("roles") {
                Section(L10n.t("Home and Work")) {
                    PlaceRole.entries.forEachIndexed { i, role ->
                        if (i > 0) Divider()
                        val p = s.place(role)
                        val icon = if (role == PlaceRole.HOME) Icons.Filled.Home else Icons.Filled.Work
                        val change = { onSearch(L10n.f("Set %@", role.title)) { picked -> store.set(picked, role) } }
                        if (p == null) Box(Modifier.tourTarget(if (i == 0) TourTarget.HOME_WORK else TourTarget.HOME_WORK_END)) {
                            KeyRow(Icons.Filled.Add, L10n.f("Set %@", role.title), null, onClick = change)
                        } else {
                            var menu by remember { mutableStateOf(false) }
                            Box(Modifier.tourTarget(if (i == 0) TourTarget.HOME_WORK else TourTarget.HOME_WORK_END)) {
                                KeyRow(icon, role.title, p.name, onClick = { onRoute(p) }, onLong = { menu = true })
                                DropdownMenu(menu, { menu = false }) {
                                    // Commute from Home to Work and back, once both are set (iOS the same).
                                    val other = s.place(if (role == PlaceRole.HOME) PlaceRole.WORK else PlaceRole.HOME)
                                    if (other != null) DropdownMenuItem({ Text(L10n.t("Commute")) }, {
                                        menu = false
                                        editing = io.github.elija7580.publit.data.SavedConnection.of(p.name, p.coordinate, other.name, other.coordinate) to null
                                    })
                                    DropdownMenuItem({ Text(L10n.t("Change")) }, { menu = false; change() })
                                    DropdownMenuItem({ Text(L10n.t("Remove"), color = LocalInk.current.danger) }, { menu = false; store.clear(role) })
                                }
                            }
                        }
                    }
                    // Smart Commute (#444) where people look for it: with Home and Work set and no commute between them yet,
                    // one row sets it up (Elijá 20.12.2026: "nowhere to see how it works"). iOS the same.
                    val home = s.place(PlaceRole.HOME)
                    val work = s.place(PlaceRole.WORK)
                    if (home != null && work != null) {
                        val there = io.github.elija7580.publit.data.SavedConnection.of(home.name, home.coordinate, work.name, work.coordinate)
                        val back = io.github.elija7580.publit.data.SavedConnection.of(work.name, work.coordinate, home.name, home.coordinate)
                        if (commuteMap[there.id] == null && commuteMap[back.id] == null) {
                            Divider()
                            Box(Modifier.testTag("commuteSetUp")) {
                                KeyRow(Icons.Filled.CalendarMonth, L10n.t("Set up a commute"),
                                    "${PlaceRole.HOME.title} → ${PlaceRole.WORK.title}", onClick = { editing = there to null })
                            }
                        }
                    }
                    // Own shortcuts next to Home and Work (iOS Publit#22).
                    s.shortcuts.forEachIndexed { i, p ->
                        Divider()
                        var menu by remember { mutableStateOf(false) }
                        var symbols by remember { mutableStateOf(false) }
                        Box {
                            KeyRow(ShortcutSymbol.icon(p.symbol), p.name, p.subtitle, onClick = { onRoute(p) }, onLong = { menu = true })
                            DropdownMenu(menu, { menu = false }) {
                                DropdownMenuItem({ Text(L10n.t("Symbol")) }, { menu = false; symbols = true })
                                moveActions(i, s.shortcuts.size) { up -> store.moveShortcut(i, up) }.forEach { (t, a) -> DropdownMenuItem({ Text(t) }, { menu = false; a() }) }
                                DropdownMenuItem({ Text(L10n.t("Remove shortcut")) }, { menu = false; store.removeShortcut(p.id) })
                                DropdownMenuItem({ Text(L10n.t("Remove"), color = LocalInk.current.danger) }, { menu = false; store.remove(p.id) })
                            }
                            DropdownMenu(symbols, { symbols = false }) {
                                ShortcutSymbol.all.forEach { (name, icon) ->
                                    DropdownMenuItem({ Icon(icon, name, tint = if (name == (p.symbol ?: ShortcutSymbol.DEFAULT)) LocalInk.current.ink else LocalInk.current.muted) },
                                        { symbols = false; store.setSymbol(p.id, name) })
                                }
                            }
                        }
                    }
                    Divider()
                    KeyRow(Icons.Filled.Add, L10n.t("Add shortcut"), null,
                        onClick = { onSearch(L10n.t("Add shortcut")) { picked -> store.addShortcut(picked, ShortcutSymbol.DEFAULT) } })
                }
            }
            item("trips") {
                val ts by trips.state.collectAsStateWithLifecycle()
                val now by produceState(Instant.now()) {
                    while (true) { value = Instant.now(); delay(60_000 - value.toEpochMilli() % 60_000) }
                }
                val upcoming = remember(ts, now) { trips.upcoming(now) }
                val past = remember(ts, now) { trips.past(now) }
                // No section while nothing is saved, and no explaining line (UI polish 10.12.2026, as iOS).
                if (upcoming.isNotEmpty() || past.isNotEmpty() || ts.lostTime.isNotEmpty()) Section(L10n.t("Upcoming trips")) {
                    upcoming.forEachIndexed { i, t ->
                        if (i > 0) Divider()
                        RemovableRow(onClick = { onOpenTrip(t.id) }, onRemove = { TripSession.forget(context, trips, t) }) { SavedTripRow(t, now = now) }
                    }
                    if (past.isNotEmpty() || ts.lostTime.isNotEmpty() || ts.travelLog.isNotEmpty()) {
                        if (upcoming.isNotEmpty()) Divider()
                        Text(L10n.t("Your statistics"), fontSize = 17.sp, modifier = Modifier.fillMaxWidth().combinedClickable(onClick = onPastTrips).padding(16.dp))
                    }
                }
            }
            if (suggestion != null) item("commuteSuggestion") {
                CommuteSuggestionCard(suggestion, open = {
                    // Its commute opens; Save there also saves the connection, with your saved place where one is close (iOS the same).
                    fun end(e: io.github.elija7580.publit.data.TravelLog.End): Pair<String, io.github.elija7580.publit.core.LatLon> {
                        val near = s.items.minByOrNull { it.coordinate.distanceTo(e.coordinate) }?.takeIf { it.coordinate.distanceTo(e.coordinate) <= 250 }
                        return if (near != null) near.name to near.coordinate else e.name to e.coordinate
                    }
                    val (fn, fc) = end(suggestion.from); val (tn, tc) = end(suggestion.to)
                    val c = io.github.elija7580.publit.data.SavedConnection.of(fn, fc, tn, tc)
                    editing = c to suggestion.commute
                }, dismiss = { commutes?.dismiss(suggestion.key); commuteTick++ })
            }
            // Commutes (#444, Elijá 21.12.2026: their own place), each with the next connections live, and "New commute".
            item("commutes") {
                Section(L10n.t("Commutes")) {
                    s.connections.filter { commuteMap[it.id] != null }.forEach { c ->
                        val cm = commuteMap[c.id] ?: return@forEach
                        RemovableRow(onClick = { onCommute(c, cm) }, onRemove = {
                            commutes?.set(c.id, null); io.github.elija7580.publit.notify.CommuteAlerts.cancel(context, c.id); commuteTick++
                        }, extra = listOf(L10n.t("Edit") to { editing = c to null }, L10n.t("Way back") to { onConnection(c.reversed) })) {
                            CommuteRow(c, cm, client)
                        }
                        Divider()
                    }
                    KeyRow(Icons.Filled.Add, L10n.t("New commute"), null,
                        onClick = { onSearch(L10n.t("Start")) { from -> NewCommute.from.value = from } })
                }
            }
            if (plainConnections.isNotEmpty()) item("connections") {
                Section(L10n.t("Connections")) {
                    plainConnections.forEachIndexed { i, c ->
                        if (i > 0) Divider()
                        RemovableRow(onClick = { onConnection(c) }, onRemove = { store.removeConnection(c.id) },
                            extra = listOf(L10n.t("Way back") to { onConnection(c.reversed) }, L10n.t("Commute") to { editing = c to null }) +
                                // Moving needs the whole list: not while commutes are listed apart.
                                (if (plainConnections.size == s.connections.size) moveActions(i, s.connections.size) { up -> store.moveConnection(i, up) } else emptyList())) {
                            Icon(Icons.Filled.Route, null, Modifier.size(20.dp), tint = ink.muted)
                            Spacer(Modifier.width(12.dp))
                            Column {
                                Text(c.fromName, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text("→ " + c.toName, color = ink.muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                commuteMap[c.id]?.let { cm ->
                                    Text(io.github.elija7580.publit.data.CommuteSchedule.summary(cm), color = ink.muted, fontSize = 13.sp, maxLines = 1,
                                        overflow = TextOverflow.Ellipsis, modifier = Modifier.testTag("commuteSummary"))
                                }
                            }
                        }
                    }
                }
            }
            if (s.lines.isNotEmpty()) item("lines") {
                Section(L10n.t("Lines")) {
                    s.lines.forEachIndexed { i, line ->
                        if (i > 0) Divider()
                        RemovableRow(onClick = { onOpenLine(line) }, onRemove = { store.removeLine(line.id) },
                            extra = moveActions(i, s.lines.size) { up -> store.moveLine(i, up) }) {
                            LineBadge(line)
                            Spacer(Modifier.width(10.dp))
                            Column {
                                Text(L10n.f("At %@", line.stopName), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                line.headsign?.let { Text("→ $it", color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                            }
                        }
                    }
                }
            }
            if (s.stops.isEmpty() && s.places.isEmpty() && s.lines.isEmpty() && s.connections.isEmpty()) item("empty") {
                Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Filled.Star, null, tint = ink.muted, modifier = Modifier.size(32.dp))
                    Text(L10n.t("Nothing else saved yet"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
                    Text(L10n.t("Save stops from their departure board, lines from a trip, or add places with +."), color = ink.muted, fontSize = 15.sp)
                }
            }
            if (s.stops.isNotEmpty()) item("stops") {
                Section(L10n.t("Stops")) {
                    FavoriteRows(s.stops, store::drop) { i, p ->
                        if (i > 0) Divider()
                        RemovableRow(onClick = { onOpenStop(p) }, onRemove = { remove(p) },
                            extra = moveActions(i, s.stops.size) { up -> store.moveStop(i, up) }) { SavedStopRow(p, client) }
                    }
                }
            }
            if (s.places.isNotEmpty()) item("places") {
                Section(L10n.t("Places")) {
                    FavoriteRows(s.places, store::drop) { i, p ->
                        if (i > 0) Divider()
                        RemovableRow(onClick = { onRoute(p) }, onRemove = { remove(p) },
                            extra = listOf(L10n.t("Home") to { store.set(p, PlaceRole.HOME) }, L10n.t("Work") to { store.set(p, PlaceRole.WORK) },
                                L10n.t("Make a shortcut") to { store.addShortcut(p, ShortcutSymbol.DEFAULT) }) +
                                moveActions(i, s.places.size) { up -> store.movePlace(i, up) }) {
                            PlaceText(Icons.Filled.Place, p)
                        }
                    }
                }
            }
            // Last, after everything that is the user's own: never between their places and trips.
            if (showSupport) item("support") {
                SupportNudgeCard(
                    open = {
                        runCatching { context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW,
                            android.net.Uri.parse(io.github.elija7580.publit.core.SupportNudge.PAGE)).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)) }
                    },
                    dismiss = { io.github.elija7580.publit.core.SupportNudge.dismiss(context); showSupport = false })
            }
        }
        androidx.compose.animation.AnimatedContent(removed, label = "undoFavorite") { entry ->
            if (entry != null) {
                InkButton(L10n.t("Save") + " · " + entry.value.name, Modifier.fillMaxWidth().padding(12.dp),
                    icon = Icons.AutoMirrored.Filled.Undo) {
                    if (removed == entry) { store.restore(entry); removed = null }
                }
            }
        }
    }
    editing?.let { (c, proposed) ->
        CommuteSheet(c, commuteMap[c.id], proposed, currentBack = commuteMap[c.reversed.id], onSave = { cm, back ->
            // A suggested connection is saved only now: Cancel leaves Saved as it was.
            if (cm != null && !s.containsConnection(c)) store.toggle(c)
            commutes?.set(c.id, cm)
            // The way back is a commute of its own on the reversed connection (saved with it).
            if (cm != null && back != null) {
                if (!s.containsConnection(c.reversed)) store.toggle(c.reversed)
                commutes?.set(c.reversed.id, back)
                io.github.elija7580.publit.notify.CommuteAlerts.cancel(context, c.reversed.id)
            } else if (commuteMap[c.reversed.id] != null && (cm == null || back == null)) {
                commutes?.set(c.reversed.id, null)
                io.github.elija7580.publit.notify.CommuteAlerts.cancel(context, c.reversed.id)
            }
            if (cm?.alerts == true && android.os.Build.VERSION.SDK_INT >= 33 && !io.github.elija7580.publit.notify.TripNotifications.allowed(context))
                askNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            io.github.elija7580.publit.notify.CommuteAlerts.cancel(context, c.id)
            io.github.elija7580.publit.notify.LineAlerts.schedule(context)
            commuteScope.launch { runCatching { io.github.elija7580.publit.notify.CommuteAlerts.check(context) } }
            commuteTick++
            editing = null
        }, onClose = { editing = null })
    }
}

/**
 * "Support Publit" at the end of Saved, once Publit has helped for a while (iOS `SupportNudgeCard`): a row
 * that opens publit.eu (heart, why support matters in one sentence) and under it "Not now", which puts
 * it away for half a year.
 */
@Composable
private fun SupportNudgeCard(open: () -> Unit, dismiss: () -> Unit) {
    val ink = LocalInk.current
    val openSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val hideSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    InkCard(Modifier.padding(top = 8.dp)) {
        Row(Modifier.fillMaxWidth().pressFeel(openSource, 0.985f).pressClick(openSource, onClick = open).padding(14.dp),
            verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(36.dp).background(Signature, androidx.compose.foundation.shape.CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Favorite, null, Modifier.size(18.dp), tint = LightInk.ink)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(L10n.t("Support Publit"), color = ink.ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                Text(L10n.t("Publit has no ads and no tracking. Your support pays for servers and keeps development going."),
                    color = ink.muted, fontSize = 13.sp)
            }
        }
        Divider()
        Box(Modifier.fillMaxWidth().pressFeel(hideSource, 0.985f).pressClick(hideSource, onClick = dismiss).padding(vertical = 12.dp),
            contentAlignment = Alignment.Center) {
            Text(L10n.t("Not now"), color = ink.muted, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

/** "New commute" across the two place searches (this screen leaves the composition meanwhile). */
private object NewCommute {
    val from = mutableStateOf<SavedPlace?>(null)
    val pair = mutableStateOf<Pair<SavedPlace, SavedPlace>?>(null)
}

/** A commute in Saved (iOS `CommuteRow`): start → destination, "Mon–Fri · arrive 8:30 · U1" and the next three connections
 *  from now (on its line first, when one is set), live times in the live colour. */
@Composable
private fun CommuteRow(c: io.github.elija7580.publit.data.SavedConnection, cm: io.github.elija7580.publit.data.Commute, client: TransitousClient?) {
    val ink = LocalInk.current
    var next by remember(c.id, cm.line) { mutableStateOf<List<io.github.elija7580.publit.data.Itinerary>?>(null) }
    LaunchedEffect(c.id, cm.line) {
        val routes = client?.let { cl -> runCatching { cl.plan(c.from, c.to, null, arriveBy = false).itineraries }.getOrNull() }.orEmpty()
        val now = Instant.now().minusSeconds(60)
        val upcoming = routes.filter { !it.isCancelled && (it.transitLegs.firstOrNull()?.startTime ?: it.startTime) > now }
        val onLine = cm.line?.let { l -> upcoming.filter { it.transitLegs.firstOrNull()?.lineName == l } }.orEmpty()
        next = onLine.ifEmpty { upcoming }.take(3)
    }
    Box(Modifier.size(36.dp).background(Signature, androidx.compose.foundation.shape.CircleShape), contentAlignment = Alignment.Center) {
        Icon(Icons.Filled.CalendarMonth, null, Modifier.size(18.dp), tint = LightInk.ink)
    }
    Spacer(Modifier.width(12.dp))
    Column(Modifier.testTag("commuteRow")) {
        Text(c.fromName, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text("→ " + c.toName, color = ink.muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(io.github.elija7580.publit.data.CommuteSchedule.summary(cm), color = ink.muted, fontSize = 13.sp, maxLines = 1,
            overflow = TextOverflow.Ellipsis, modifier = Modifier.testTag("commuteSummary"))
        next?.takeIf { it.isNotEmpty() }?.let { list ->
            Row(Modifier.padding(top = 4.dp).testTag("commuteNext"), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                list.first().transitLegs.firstOrNull()?.let { LineBadge(it) }
                list.forEach { it ->
                    val ride = it.transitLegs.firstOrNull()
                    Text(io.github.elija7580.publit.core.Fmt.time(ride?.startTime ?: it.startTime, ride?.from?.tz), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                        color = if (ride?.realTime == true) ink.live else ink.ink)
                }
            }
        }
    }
}

@Composable
private fun Section(title: String, content: @Composable () -> Unit) {
    val ink = LocalInk.current
    Column {
        Text(title, color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 28.dp, top = 8.dp, bottom = 6.dp))
        Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) { Column { content() } }
    }
}

@Composable private fun Divider() = HorizontalDivider(color = LocalInk.current.hairline, modifier = Modifier.padding(horizontal = 16.dp))

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun KeyRow(icon: ImageVector, title: String, detail: String?, onClick: () -> Unit, onLong: (() -> Unit)? = null) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().combinedClickable(onClick = onClick, onLongClick = onLong).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        Spacer(Modifier.weight(1f))
        detail?.let { Text(it, color = ink.muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 12.dp)) }
    }
}

/** Drag only by the handle. Keep scrolling and the accessible long-press menu on the row.
 * Measure actual heights (subtitles, large fonts), and persist just once on release. */
@Composable
private fun FavoriteRows(rows: List<SavedPlace>, drop: (SavedPlace, Int) -> Unit,
                         content: @Composable (Int, SavedPlace) -> Unit) {
    val heights = remember(rows) { IntArray(rows.size) }
    val indices = remember(rows) { rows.indices.associateBy { rows[it].id } }
    var from by remember(rows) { mutableStateOf(-1) }
    var target by remember(rows) { mutableStateOf(-1) }
    var dy by remember(rows) { mutableStateOf(0f) }

    // Keep the handle attached to its original item while neighbours make room.
    // Keying pointerInput by the original index lets the same drag cross several rows.
    val preview = remember(rows, from, target) {
        if (from < 0 || from == target) rows
        else rows.toMutableList().apply { add(target, removeAt(from)) }
    }
    MovingRows(preview, { it.id }, liftedId = rows.getOrNull(from)?.id) { slot, p ->
        val i = indices.getValue(p.id)
        Row(Modifier.fillMaxWidth().onPlaced { heights[i] = it.size.height }
            .graphicsLayer {
                translationY = if (from == i) dy - slotOffset(heights, i, slot) else 0f
            }.background(LocalInk.current.surface), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) { content(i, p) }
            if (rows.size > 1) {
                Icon(Icons.Filled.DragHandle, null, tint = LocalInk.current.muted,
                    modifier = Modifier.size(48.dp).pointerInput(rows, i) {
                        detectVerticalDragGestures(
                            onDragStart = { from = i; target = i; dy = 0f },
                            onDragCancel = { from = -1; dy = 0f },
                            onDragEnd = {
                                if (from == i && target != i) drop(p, target)
                                from = -1
                                dy = 0f
                            }
                        ) { change, delta ->
                            change.consume()
                            dy = (dy + delta).coerceIn(slotOffset(heights, i, 0), slotOffset(heights, i, heights.lastIndex))
                            target = dropIndex(heights, i, dy)
                        }
                    }.padding(12.dp))
            }
        }
    }
}

// A tall row can travel only the height of its shorter neighbours. Compare the
// moving edge with their midpoints, not the distance between the original centres.
internal fun slotOffset(heights: IntArray, from: Int, to: Int): Float {
    var offset = 0f
    if (from < to) for (i in from + 1..to) offset += heights[i]
    else for (i in to until from) offset -= heights[i]
    return offset
}

internal fun dropIndex(heights: IntArray, from: Int, dy: Float): Int {
    val step = if (dy < 0f) -1 else 1
    var remaining = kotlin.math.abs(dy)
    var slot = from
    while (slot + step in heights.indices) {
        val height = heights[slot + step]
        if (height <= 0 || remaining <= height / 2f) break
        remaining -= height
        slot += step
    }
    return slot
}

/** "Move up" and "Move down" for the row at `index` of `count`, where there is a place to move to (dragging on iOS, Publit#124). */
private fun moveActions(index: Int, count: Int, move: (up: Boolean) -> Unit): List<Pair<String, () -> Unit>> = buildList {
    if (index > 0) add(L10n.t("Move up") to { move(true) })
    if (index < count - 1) add(L10n.t("Move down") to { move(false) })
}

/** Tap opens; long press offers Remove (swipe-to-delete on iOS) and the row's other actions. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun RemovableRow(onClick: () -> Unit, onRemove: () -> Unit, extra: List<Pair<String, () -> Unit>> = emptyList(),
                         content: @Composable () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.fillMaxWidth().combinedClickable(onClick = onClick, onLongClick = { menu = true }).padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically) { content() }
        DropdownMenu(menu, { menu = false }) {
            extra.forEach { (t, a) -> DropdownMenuItem({ Text(t) }, { menu = false; a() }) }
            DropdownMenuItem({ Text(L10n.t("Remove"), color = LocalInk.current.danger) }, { menu = false; onRemove() })
        }
    }
}

@Composable
private fun PlaceText(icon: ImageVector, p: SavedPlace) {
    val ink = LocalInk.current
    Icon(icon, null, Modifier.size(20.dp), tint = ink.muted)
    Spacer(Modifier.width(12.dp))
    Column {
        Text(p.name, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        p.subtitle?.takeIf { it.isNotEmpty() }?.let { Text(it, color = ink.muted, fontSize = 13.sp, maxLines = 1) }
    }
}

/**
 * A saved stop (iOS `SavedStopRow`): its name and, at the right, the next two departures from there (line
 * and time, green when live). Loaded each time the row appears; the client keeps answers for 15 s, so scrolling back asks nothing new.
 */
@Composable
private fun SavedStopRow(p: SavedPlace, client: TransitousClient?) {
    val ink = LocalInk.current
    val next by produceState(emptyList<StopTime>(), p.id, client) {
        if (client == null) return@produceState
        try {
            value = StopTime.upcoming(client.departures(p.stopId ?: p.id, 12, if (p.exact == true) null else 150).stopTimes)
                .filter { !it.isCancelled }.take(2)
        } catch (e: CancellationException) { throw e } catch (e: Exception) { }
    }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Icon(modeIcon("BUS"), null, Modifier.size(20.dp), tint = ink.muted)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(p.name, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            p.subtitle?.takeIf { it.isNotEmpty() }?.let { Text(it, color = ink.muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        }
        if (next.isNotEmpty()) Column(Modifier.padding(start = 8.dp), horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) {
            next.forEach { st ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    LineBadge(st, compact = true)
                    Text(io.github.elija7580.publit.core.Fmt.time(st.departureTime, st.place.tz), fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                        color = if (st.realTime) ink.live else ink.muted)
                }
            }
        }
    }
}

/** Next departures of one saved line at its saved stop (LineDeparturesView on iOS). */
@Composable
fun LineDeparturesScreen(client: TransitousClient, line: SavedLine, onBack: () -> Unit, onOpenTrip: (StopTime) -> Unit) {
    val ink = LocalInk.current
    var departures by remember { mutableStateOf(emptyList<StopTime>()) }
    var error by remember { mutableStateOf<String?>(null) }
    var loaded by remember { mutableStateOf(false) }
    val now by produceState(Instant.now()) { while (true) { value = Instant.now(); delay(15_000) } }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(line.id) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (true) {
                try {
                    departures = StopTime.upcoming(client.departures(line.stopId, 100, 150).stopTimes).filter(line::matches)
                    error = null
                } catch (e: CancellationException) { throw e } catch (e: Exception) { error = e.message ?: e.javaClass.simpleName }
                loaded = true
                delay(30_000)
            }
        }
    }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
            Text(line.lineName, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp)) {
            item {
                Row(Modifier.padding(start = 28.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    LineBadge(line); Spacer(Modifier.width(8.dp))
                    Text(L10n.f("At %@", line.stopName), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
                Surface(Modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = ink.surface) {
                    Column {
                        when {
                            error != null && departures.isEmpty() -> Text(error!!, color = ink.muted, modifier = Modifier.padding(16.dp))
                            !loaded -> Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { LogoLoader() }
                            departures.isEmpty() -> Text(L10n.f("No departures of %@ in the next hours.", line.lineName), color = ink.muted, modifier = Modifier.padding(16.dp))
                        }
                        departures.forEachIndexed { i, st ->
                            if (i > 0) Divider()
                            DepartureRow(st, now) { onOpenTrip(st) }
                        }
                    }
                }
            }
        }
    }
}

/**
 * "Your statistics" (PastTripsView on iOS): the charts of the user's own trips, the "Lost time" card (Publit#321)
 * and the trips that are over, newest first.
 */
@Composable
fun PastTripsScreen(trips: io.github.elija7580.publit.data.TripStore, onBack: () -> Unit, onOpenTrip: (String) -> Unit) {
    val ink = LocalInk.current
    val ts by trips.state.collectAsStateWithLifecycle()
    val past = remember(ts) { trips.past().take(50) }
    LaunchedEffect(Unit) { trips.recordLostTime() }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L10n.t("Back")) }
            Text(L10n.t("Your statistics"), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp)) {
            item("stats") { TravelStatsCard(ts.travelLog, ts.lostTime, onReset = trips::resetStatistics) }
            // Lost time (Publit#321): what delays cost these trips.
            item("lostTime") { LostTimeCard(ts.lostTime, onReset = trips::resetLostTime) }
            if (past.isNotEmpty()) item("past") {
                Text(L10n.t("Past trips"), color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(start = 28.dp, top = 16.dp, bottom = 6.dp))
                InkCard {
                    past.forEachIndexed { i, t ->
                        if (i > 0) Divider()
                        RemovableRow(onClick = { onOpenTrip(t.id) }, onRemove = { trips.remove(t.id) }) { SavedTripRow(t, faded = true) }
                    }
                }
            }
        }
    }
}
