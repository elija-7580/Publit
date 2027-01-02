// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.animation.core.tween
import androidx.compose.animation.animateBounds
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.zIndex
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.OpenInFull
import androidx.compose.material.icons.filled.QrCode2
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.composed
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.MapAtTop
import kotlinx.coroutines.launch

// Shared pieces of the design (docs/design/README.md), so one change reaches every screen that uses them
// (feedback 2026-12-06: "on Nearby the map flows in, on a stop it was a window again").

/** A list section as one flat card (iOS `.inkCard()`). Replaces the screens' own private `Card`s. */
@Composable
fun InkCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier.fillMaxWidth().padding(horizontal = 12.dp), shape = RoundedCornerShape(14.dp), color = LocalInk.current.surface) {
        Column(content = content)
    }
}

/**
 * The one way to list a stop's or a line's alerts (iOS `ServiceAlertsView`): the most important first, the
 * rest folded behind one "Show all alerts" row, like grouped notifications (wish #64: at a big station the
 * alerts pushed the departures off the screen).
 */
@Composable
fun AlertsCard(alerts: List<io.github.elija7580.publit.data.Alert>) {
    val ink = LocalInk.current
    var showsAll by remember(alerts) { mutableStateOf(false) }
    InkCard {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            io.github.elija7580.publit.data.Alerts.folded(alerts, showsAll).forEach {
                Text(it.headerText, color = ink.delay, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            }
            if (io.github.elija7580.publit.data.Alerts.needsFolding(alerts)) {
                TextButton(onClick = { showsAll = !showsAll }) {
                    Text(if (showsAll) L10n.t("Show fewer alerts") else L10n.f("Show all alerts (%lld)", alerts.size),
                        fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                }
            }
        }
    }
}

/**
 * The map as the picture at the top of a screen (iOS `MapHero`): edge to edge, no frame, fading into the
 * ground right above the first card, movable right there; the round key at the bottom opens the same map
 * full screen ([FullMap]). The same on every screen with a map at the top: a stop, a trip, a line, a route
 * and Go now. [map] draws the map; it gets the modifier to fill its place. The hide key takes the map away on
 * all of them ([MapAtTop], #510): then it is not composed at all and [ShowMapKey] stands in its place.
 */
@Composable
fun MapHero(description: String, title: String, height: androidx.compose.ui.unit.Dp = MapHeroDefaults.height,
            map: @Composable (Modifier, full: Boolean) -> Unit) {
    val ink = LocalInk.current
    var full by remember { mutableStateOf(false) }
    var shown by rememberMapAtTop()
    if (!shown) {
        ShowMapKey { shown = true }
        return
    }
    Box(Modifier.fillMaxWidth().height(height).semantics { contentDescription = description }) {
        map(Modifier.fillMaxSize(), false)
        // The lower part fades into the ground, so the map flows into the cards instead of ending in a frame.
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(MapHeroDefaults.fade)
            .background(Brush.verticalGradient(listOf(Color.Transparent, ink.ground))))
        Row(Modifier.align(Alignment.BottomEnd).padding(end = 20.dp, bottom = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MapRoundKey(L10n.t("Hide map"), icon = Icons.Filled.VisibilityOff) { shown = false }
            MapRoundKey(L10n.t("Map")) { full = true }
        }
    }
    if (full) FullMap(title, onDone = { full = false }) { map(Modifier.fillMaxSize(), true) }
}

/** The key that brings a hidden map back (#510), where the map's own keys were (iOS `MapHeroSpace` with the map hidden). */
@Composable
fun ShowMapKey(onShow: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 12.dp), contentAlignment = Alignment.CenterEnd) {
        InkChip(L10n.t("Show map"), icon = Icons.Filled.Map, onClick = onShow)
    }
}

/** [MapAtTop.shown] as state: a change here, on another screen or in Settings reaches every screen at once. */
@Composable
fun rememberMapAtTop(): MutableState<Boolean> {
    val context = LocalContext.current
    val prefs = remember(context) { context.getSharedPreferences("publit", Context.MODE_PRIVATE) }
    val setting = remember(prefs) { MapAtTop(prefs) }
    val shown = remember(setting) { mutableStateOf(setting.shown) }
    DisposableEffect(setting) {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
            if (key == MapAtTop.KEY) shown.value = setting.shown
        }
        prefs.registerOnSharedPreferenceChangeListener(listener)
        onDispose { prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }
    return remember(setting) {
        object : MutableState<Boolean> {
            override var value: Boolean
                get() = shown.value
                set(on) { setting.shown = on; shown.value = on }
            override fun component1() = value
            override fun component2(): (Boolean) -> Unit = { value = it }
        }
    }
}

object MapHeroDefaults {
    val height = 280.dp
    val fade = 56.dp
}

/** The map of a screen over the whole display, with "Done" (iOS full-screen cover with the same map). */
@Composable
fun FullMap(title: String, onDone: () -> Unit, map: @Composable BoxScope.() -> Unit) {
    val ink = LocalInk.current
    Dialog(onDismissRequest = onDone, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(ink.ground)) {
            map()
            // Title on the left, "Done" pinned to the right edge (two weighted children split the row in half and left "Done" in the middle).
            Row(Modifier.align(Alignment.TopCenter).fillMaxWidth().statusBarsPadding().padding(8.dp),
                horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Surface(shape = RoundedCornerShape(50), color = ink.surface, modifier = Modifier.weight(1f, fill = false).shadow(5.dp, RoundedCornerShape(50))) {
                    Text(title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp))
                }
                androidx.compose.foundation.layout.Spacer(Modifier.width(8.dp))
                Surface(shape = RoundedCornerShape(50), color = ink.surface, modifier = Modifier.shadow(5.dp, RoundedCornerShape(50))) {
                    TextButton(onClick = onDone) { Text(L10n.t("Done"), fontWeight = FontWeight.SemiBold, color = ink.ink) }
                }
            }
        }
    }
}

/**
 * Press: every key gives way under the finger (iOS `PressFeel` / `.pressable`): it shrinks a little with a
 * quick spring while held and springs back on release (feedback 10 Dec 2026: "the button click itself").
 * One piece for [InkButton], [SoftButton], [InkChip], [MapRoundKey] and [MoreRoutesButton] (with [pressClick]), so a change here
 * reaches every key. With animations off in the system settings Compose skips the spring.
 */
fun Modifier.pressFeel(interaction: androidx.compose.foundation.interaction.InteractionSource, scale: Float = 0.96f): Modifier =
    composed {
        val pressed by interaction.collectIsPressedAsState()
        val s by androidx.compose.animation.core.animateFloatAsState(if (pressed) scale else 1f,
            androidx.compose.animation.core.spring(dampingRatio = 0.62f, stiffness = 900f), label = "press")
        this.then(Modifier.graphicsLayer {
            scaleX = s
            scaleY = s
            alpha = if (pressed) 0.75f else 1f
        })
    }

/**
 * The click half of the press: [clickable] on the same [source] that [pressFeel] watches. Put [pressFeel]
 * first in the chain (before background and border) so the whole key shrinks, and this one where the
 * click belongs.
 */
fun Modifier.pressClick(source: androidx.compose.foundation.interaction.MutableInteractionSource, role: Role = Role.Button,
                        enabled: Boolean = true, onClick: () -> Unit): Modifier =
    composed {
        this.clickable(interactionSource = source, indication = androidx.compose.foundation.LocalIndication.current,
            enabled = enabled, role = role, onClick = onClick)
    }

/** A round white 44-dp control floating over a map (iOS `.mapControl`). */
@Composable
fun MapRoundKey(label: String, modifier: Modifier = Modifier, icon: ImageVector = Icons.Filled.OpenInFull, onClick: () -> Unit) {
    val ink = LocalInk.current
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    Box(modifier.pressFeel(source, 0.92f).size(44.dp).shadow(5.dp, CircleShape).background(ink.surface, CircleShape).border(1.dp, ink.ink.copy(alpha = 0.09f), CircleShape)
        .pressClick(source, onClick = onClick).semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        Icon(icon, null, Modifier.size(20.dp), tint = ink.ink)
    }
}

/**
 * Two or three choices in a soft well; the chosen one is a raised white key (iOS `BevelSegmented`, replaces
 * Material's segmented buttons). [large] for a main control.
 */
@Composable
fun <T> BevelSegmented(selection: T, options: List<Pair<T, String>>, modifier: Modifier = Modifier, large: Boolean = false,
                       onSelect: (T) -> Unit) {
    val ink = LocalInk.current
    val radius = if (large) 23.dp else 19.dp
    val index = options.indexOfFirst { it.first == selection }
    Box(modifier.fillMaxWidth().background(ink.fill, RoundedCornerShape(radius)).padding(3.dp)) {
        // Match the measured row, so font scale and rotation cannot leave a stale pixel offset.
        // BiasAlignment mirrors automatically in RTL. Retarget the same key on a rapid reversal.
        if (index >= 0) {
            val to = if (options.size == 1) 0f else 2f * index / options.lastIndex - 1f
            val bias = if (rememberReduceMotion()) to else animateFloatAsState(to, tween(220), label = "segment").value
            val shape = RoundedCornerShape(if (large) 20.dp else 16.dp)
            Box(Modifier.matchParentSize(), contentAlignment = BiasAlignment(bias, 0f)) {
                Box(Modifier.fillMaxWidth(1f / options.size).fillMaxHeight().shadow(3.dp, shape).background(ink.surface, shape))
            }
        }
        Row(Modifier.fillMaxWidth().selectableGroup()) {
            options.forEach { (value, title) ->
                val chosen = value == selection
                val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
                Box(Modifier.weight(1f).heightIn(min = if (large) 40.dp else 32.dp)
                    .pressFeel(source).pressClick(source, role = Role.Tab) { onSelect(value) }
                    .semantics { selected = chosen }, contentAlignment = Alignment.Center) {
                    Text(title, fontSize = if (large) 16.sp else 14.sp, fontWeight = if (chosen) FontWeight.Bold else FontWeight.Medium,
                        color = if (chosen) ink.ink else ink.muted, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = 6.dp))
                }
            }
        }
    }
}

/** Keep row identity and state while positions change within an existing card. */
@OptIn(androidx.compose.animation.ExperimentalSharedTransitionApi::class)
@Composable
internal fun <T> MovingRows(rows: List<T>, id: (T) -> String, liftedId: String? = null,
                            content: @Composable (Int, T) -> Unit) {
    val reduce = rememberReduceMotion()
    LookaheadScope {
        Column {
            rows.forEachIndexed { index, row ->
                androidx.compose.runtime.key(id(row)) {
                    val placement = when {
                        id(row) == liftedId -> Modifier.zIndex(1f)
                        reduce -> Modifier
                        else -> Modifier.animateBounds(this@LookaheadScope)
                    }
                    Box(placement) {
                        Column { content(index, row) }
                    }
                }
            }
        }
    }
}

/** The primary action (iOS `.buttonStyle(.ink)`): ink fill, on-ink label, one shape and height everywhere. */
@Composable
fun InkButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true,
               icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    val ink = LocalInk.current
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    androidx.compose.material3.Button(onClick, modifier.heightIn(min = 48.dp).pressFeel(source, 0.97f), enabled = enabled, shape = RoundedCornerShape(14.dp),
        colors = androidx.compose.material3.ButtonDefaults.buttonColors(containerColor = ink.ink, contentColor = ink.onInk,
            disabledContainerColor = ink.fill, disabledContentColor = ink.muted), interactionSource = source) {
        if (icon != null) { Icon(icon, null, Modifier.size(18.dp)); androidx.compose.foundation.layout.Spacer(Modifier.size(8.dp)) }
        Text(text, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, maxLines = 2)
    }
}

/**
 * The primary action with its own content (a spinner while it works, two texts, a trailing arrow): the same key
 * as [InkButton] with a text, so no screen builds a Material button of its own.
 */
@Composable
fun InkButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
              content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) {
    val ink = LocalInk.current
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    androidx.compose.material3.Button(onClick, modifier.heightIn(min = 48.dp).pressFeel(source, 0.97f), enabled = enabled, shape = RoundedCornerShape(14.dp),
        colors = androidx.compose.material3.ButtonDefaults.buttonColors(containerColor = ink.ink, contentColor = ink.onInk,
            disabledContainerColor = ink.fill, disabledContentColor = ink.muted), interactionSource = source, content = content)
}

/** The secondary action with its own content (see the [InkButton] with content). Replaces Material's outlined button. */
@Composable
fun SoftButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
               content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) {
    val ink = LocalInk.current
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    androidx.compose.material3.Button(onClick, modifier.heightIn(min = 48.dp).pressFeel(source, 0.97f), enabled = enabled, shape = RoundedCornerShape(14.dp),
        colors = androidx.compose.material3.ButtonDefaults.buttonColors(containerColor = ink.fill, contentColor = ink.ink,
            disabledContainerColor = ink.fill, disabledContentColor = ink.muted),
        elevation = null, interactionSource = source, content = content)
}

/** The secondary action next to an ink one or alone (iOS `.buttonStyle(.soft)`): a soft well with an ink label. */
@Composable
fun SoftButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true,
               icon: androidx.compose.ui.graphics.vector.ImageVector? = null, onClick: () -> Unit) {
    val ink = LocalInk.current
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    androidx.compose.material3.Button(onClick, modifier.heightIn(min = 48.dp).pressFeel(source, 0.97f), enabled = enabled, shape = RoundedCornerShape(14.dp),
        colors = androidx.compose.material3.ButtonDefaults.buttonColors(containerColor = ink.fill, contentColor = ink.ink,
            disabledContainerColor = ink.fill, disabledContentColor = ink.muted),
        elevation = null, interactionSource = source) {
        if (icon != null) { Icon(icon, null, Modifier.size(18.dp)); androidx.compose.foundation.layout.Spacer(Modifier.size(8.dp)) }
        Text(text, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, maxLines = 2)
    }
}

/**
 * A place held for something that is not there yet (iOS `SoonBanner`; "Buy tickets in Publit" in the Tickets tab):
 * symbol, what is coming and a quiet "Coming soon" tag. Not a button: no ripple, no press.
 */
@Composable
fun SoonBanner(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, modifier: Modifier = Modifier) {
    val ink = LocalInk.current
    Row(modifier.fillMaxWidth().background(ink.surface, RoundedCornerShape(16.dp)).padding(14.dp)
        .semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(36.dp).background(ink.fill, CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(20.dp), tint = ink.ink)
        }
        Text(title, Modifier.weight(1f), color = ink.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        Text(L10n.t("Coming soon"), Modifier.background(ink.fill, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
            color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/** One empty, error and "not found" state for every screen (iOS `EmptyState`): symbol, title, a line, an optional action. */
@Composable
fun EmptyState(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, message: String? = null,
               modifier: Modifier = Modifier, action: (@Composable () -> Unit)? = null) {
    val ink = LocalInk.current
    Column(modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp)) {
        Icon(icon, null, Modifier.size(34.dp).padding(bottom = 2.dp), tint = ink.muted)
        Text(title, fontWeight = FontWeight.Bold, fontSize = 20.sp, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (!message.isNullOrBlank()) Text(message, color = ink.muted, fontSize = 15.sp, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        if (action != null) Box(Modifier.padding(top = 6.dp)) { action() }
    }
}

/**
 * Loading a page or a list (iOS `LogoLoader`): the "p" of the logo drawn like a line, then its yellow stop lands,
 * again and again. With animations off (Remove animations) the mark stands still. [label] under the mark.
 */
@Composable
fun LogoLoader(label: String? = null, size: androidx.compose.ui.unit.Dp = 56.dp, modifier: Modifier = Modifier) {
    val ink = LocalInk.current
    val context = androidx.compose.ui.platform.LocalContext.current
    val still = remember { android.provider.Settings.Global.getFloat(context.contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
    val drawn = remember { androidx.compose.animation.core.Animatable(if (still) 1f else 0f) }
    val landed = remember { androidx.compose.animation.core.Animatable(if (still) 1f else 0f) }
    if (!still) androidx.compose.runtime.LaunchedEffect(Unit) {
        while (true) {
            kotlinx.coroutines.coroutineScope {
                launch { drawn.animateTo(1f, tween(550)) }
                kotlinx.coroutines.delay(450)
                landed.animateTo(1f, androidx.compose.animation.core.spring(dampingRatio = 0.6f))
            }
            kotlinx.coroutines.delay(1000)
            landed.snapTo(0f); drawn.snapTo(0f)
            kotlinx.coroutines.delay(350)
        }
    }
    val loading = label ?: L10n.t("Loading…")
    Column(modifier.fillMaxWidth().padding(vertical = 14.dp).semantics { contentDescription = loading },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(10.dp)) {
        androidx.compose.foundation.Canvas(Modifier.size(size)) {
            val s = this.size.minDimension / 1024f
            fun pt(x: Float, y: Float) = androidx.compose.ui.geometry.Offset(x * s, y * s)
            val full = androidx.compose.ui.graphics.Path().apply {
                moveTo(362 * s, 772 * s); lineTo(362 * s, 402 * s)
                arcTo(androidx.compose.ui.geometry.Rect(pt(362f, 252f), pt(662f, 552f)), 180f, 270f, false)
                lineTo(362 * s, 552 * s)
            }
            val measure = androidx.compose.ui.graphics.PathMeasure().apply { setPath(full, false) }
            val part = androidx.compose.ui.graphics.Path()
            measure.getSegment(0f, measure.length * drawn.value, part, true)
            drawPath(part, ink.ink, style = androidx.compose.ui.graphics.drawscope.Stroke(96 * s,
                cap = androidx.compose.ui.graphics.StrokeCap.Round, join = androidx.compose.ui.graphics.StrokeJoin.Round))
            if (landed.value > 0f) drawCircle(Signature.copy(alpha = landed.value.coerceIn(0f, 1f)), radius = 58 * s * (0.1f + 0.9f * landed.value),
                center = androidx.compose.ui.geometry.Offset(this.size.width / 2, this.size.height / 2 + (402 - 512) * s))
        }
        if (label != null) Text(label, color = ink.muted, fontSize = 13.sp, fontWeight = FontWeight.Medium)
    }
}

/**
 * Pulse to confirm (docs/design §5, iOS `confirmPulse`): a save / favourite icon crossfades between outline
 * and filled, swells once and gives a confirm tap when it turns on. The first composition stays still.
 * With animations off in the system settings Compose skips the motion; the tap stays.
 */
@Composable
fun ConfirmIcon(on: Boolean, onIcon: androidx.compose.ui.graphics.vector.ImageVector,
                offIcon: androidx.compose.ui.graphics.vector.ImageVector, contentDescription: String?,
                modifier: Modifier = Modifier) {
    val haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
    val scale = androidx.compose.runtime.remember { androidx.compose.animation.core.Animatable(1f) }
    val last = androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(on) }
    androidx.compose.runtime.LaunchedEffect(on) {
        // A toggle during the swell cancels it: start from rest so the icon never stays enlarged.
        scale.snapTo(1f)
        if (last.value == on) return@LaunchedEffect
        last.value = on
        if (!on) return@LaunchedEffect
        haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.Confirm)
        scale.animateTo(1.18f, tween(120))
        scale.animateTo(1f, tween(220))
    }
    androidx.compose.animation.Crossfade(on, modifier.graphicsLayer { scaleX = scale.value; scaleY = scale.value },
        animationSpec = tween(180), label = "confirmIcon") { v ->
        Icon(if (v) onIcon else offIcon, contentDescription)
    }
}

/**
 * The time column of every timeline (route steps, the trip line, a ride's stops): wide enough for the
 * widest clock time on one line, "12:59 PM" with the 12-hour clock, "23:59" with 24 hours (iOS `TimelineTime`).
 */
object TimelineTime {
    val width: androidx.compose.ui.unit.Dp get() = if (io.github.elija7580.publit.core.Fmt.timePattern.startsWith("H")) 52.dp else 70.dp
}

/** A setting's switch (iOS `InkSwitchStyle`): the live green when on (an ink track vanished in dark mode), a soft well with a grey knob when off (a white knob vanished on white cards). */
@Composable
fun InkSwitch(on: Boolean, onChange: (Boolean) -> Unit, enabled: Boolean = true, modifier: Modifier = Modifier) {
    val ink = LocalInk.current
    androidx.compose.material3.Switch(on, onChange, modifier, enabled = enabled,
        colors = androidx.compose.material3.SwitchDefaults.colors(
            checkedTrackColor = ink.live, checkedThumbColor = Color.White, checkedBorderColor = Color.Transparent,
            uncheckedTrackColor = ink.fill, uncheckedThumbColor = ink.muted,
            uncheckedBorderColor = Color.Transparent,
            disabledCheckedTrackColor = ink.live.copy(alpha = 0.3f), disabledUncheckedTrackColor = ink.fill.copy(alpha = 0.5f),
            disabledUncheckedBorderColor = Color.Transparent, disabledCheckedBorderColor = Color.Transparent))
}

/**
 * A chip (iOS `.buttonStyle(.chip)` / `.chip(selected:)`): a soft capsule, ink when chosen, 34 dp high. On a map
 * ([onMap]) a white chip with a hairline and the map shadow. Used by [ModeChips], [TextChips] and small actions.
 */
@Composable
fun InkChip(text: String, selected: Boolean = false, onMap: Boolean = false,
            icon: androidx.compose.ui.graphics.vector.ImageVector? = null, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val ink = LocalInk.current
    val bg = when { selected -> ink.ink; onMap -> ink.surface; else -> ink.fill }
    val fg = if (selected) ink.onInk else ink.ink
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    Row(modifier.pressFeel(source, 0.94f).heightIn(min = 34.dp)
        .then(if (onMap) Modifier.shadow(5.dp, CircleShape) else Modifier)
        .background(bg, CircleShape)
        .then(if (onMap && !selected) Modifier.border(1.dp, ink.hairline, CircleShape) else Modifier)
        .pressClick(source, onClick = onClick).semantics { this.selected = selected }
        .padding(horizontal = 14.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (icon != null) Icon(icon, null, Modifier.size(16.dp), tint = fg)
        Text(text, color = fg, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/**
 * A small drawing of a paper ticket (main part, perforation, stub with a code) at the top of "Add ticket"
 * (iOS `TicketArt`). Decoration only.
 */
@Composable
fun TicketArt(modifier: Modifier = Modifier, width: androidx.compose.ui.unit.Dp = 220.dp) {
    val ink = LocalInk.current
    val height = width * 0.42f
    val stubShare = 0.3f
    Box(modifier.size(width, height)) {
        androidx.compose.foundation.Canvas(Modifier.matchParentSize()) {
            val split = size.width * (1 - stubShare)
            val notch = 9.dp.toPx()
            val corner = 16.dp.toPx()
            val outline = androidx.compose.ui.graphics.Path().apply {
                addRoundRect(androidx.compose.ui.geometry.RoundRect(0f, 0f, size.width, size.height,
                    androidx.compose.ui.geometry.CornerRadius(corner)))
            }
            val notches = androidx.compose.ui.graphics.Path().apply {
                addOval(androidx.compose.ui.geometry.Rect(androidx.compose.ui.geometry.Offset(split, 0f), notch))
                addOval(androidx.compose.ui.geometry.Rect(androidx.compose.ui.geometry.Offset(split, size.height), notch))
            }
            val ticket = androidx.compose.ui.graphics.Path().apply {
                op(outline, notches, androidx.compose.ui.graphics.PathOperation.Difference)
            }
            drawPath(ticket, ink.surface)
            drawPath(ticket, ink.hairline, style = androidx.compose.ui.graphics.drawscope.Stroke(1.dp.toPx()))
            // Main part: operator with the yellow dot, the route, a detail line.
            val left = 18.dp.toPx()
            val gap = 9.dp.toPx()
            val thin = 7.dp.toPx()
            val bold = 9.dp.toPx()
            val dot = 9.dp.toPx()
            val top = (size.height - (dot + bold + thin + 2 * gap)) / 2
            drawCircle(Signature, dot / 2, androidx.compose.ui.geometry.Offset(left + dot / 2, top + dot / 2))
            fun bar(x: Float, y: Float, w: Float, h: Float, c: Color) = drawRoundRect(c,
                androidx.compose.ui.geometry.Offset(x, y), androidx.compose.ui.geometry.Size(w, h),
                androidx.compose.ui.geometry.CornerRadius(h / 2))
            bar(left + dot + 6.dp.toPx(), top + (dot - thin) / 2, split * 0.34f, thin, ink.fill)
            bar(left, top + dot + gap, split * 0.62f, bold, ink.ink)
            bar(left, top + dot + gap + bold + gap, split * 0.44f, thin, ink.fill)
            // Perforation between main part and stub.
            drawLine(ink.muted.copy(alpha = 0.45f), androidx.compose.ui.geometry.Offset(split, 12.dp.toPx()),
                androidx.compose.ui.geometry.Offset(split, size.height - 12.dp.toPx()), strokeWidth = 1.5.dp.toPx(),
                cap = androidx.compose.ui.graphics.StrokeCap.Round,
                pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 5.dp.toPx())))
        }
        Box(Modifier.align(Alignment.CenterEnd).width(width * stubShare).height(height), contentAlignment = Alignment.Center) {
            Icon(Icons.Filled.QrCode2, null, Modifier.size(height * 0.46f), tint = ink.ink)
        }
    }
}
