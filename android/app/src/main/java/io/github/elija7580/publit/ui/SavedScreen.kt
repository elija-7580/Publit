package io.github.elija7580.publit.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.SavedLine
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import java.time.Instant

/** A row of a list: its icon, title and detail, a tap opens it and a long press offers its menu (the Saved rows of Home). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun KeyRow(icon: ImageVector, title: String, detail: String?, onClick: () -> Unit, onLong: (() -> Unit)? = null) {
    val ink = LocalInk.current
    Row(Modifier.fillMaxWidth().combinedClickable(onClick = onClick, onLongClick = onLong).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
        Spacer(Modifier.weight(1f))
        detail?.let { Text(it, color = ink.muted, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 12.dp)) }
    }
}

/** "Move up" and "Move down" for the row at `index` of `count`, where there is a place to move to (dragging on iOS, Publit#124). */
internal fun moveActions(index: Int, count: Int, move: (up: Boolean) -> Unit): List<Pair<String, () -> Unit>> = buildList {
    if (index > 0) add(L10n.t("Move up") to { move(true) })
    if (index < count - 1) add(L10n.t("Move down") to { move(false) })
}

/** Tap opens; long press offers Remove (swipe-to-delete on iOS) and the row's other actions. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun RemovableRow(onClick: () -> Unit, onRemove: () -> Unit, extra: List<Pair<String, () -> Unit>> = emptyList(),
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
internal fun PlaceText(icon: ImageVector, p: SavedPlace) {
    val ink = LocalInk.current
    Icon(icon, null, Modifier.size(20.dp), tint = ink.muted)
    Spacer(Modifier.width(12.dp))
    Column {
        Text(p.name, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        p.subtitle?.takeIf { it.isNotEmpty() }?.let { Text(it, color = ink.muted, fontSize = 13.sp, maxLines = 1) }
    }
}

@Composable private fun Divider() = HorizontalDivider(color = LocalInk.current.hairline, modifier = Modifier.padding(horizontal = 16.dp))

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
