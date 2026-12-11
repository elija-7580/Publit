// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.TravelStats
import io.github.elija7580.publit.data.YearReview
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.DayOfWeek
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.roundToInt

private const val MAX_CONTENT_WIDTH = 560
private const val PICTURE_WIDTH = 360
private const val PICTURE_HEIGHT = 640
private const val PICTURE_SCALE = 0.82f

/**
 * "Your year in review" (Dec 2026, iOS `YearReviewView`): the year of "Your statistics" as a story, one fact per page,
 * in the frame of "What's new" (`StoryHeader`, `StoryKeys`). The last page is a picture of the year to share; it
 * leaves the device only when the user shares it.
 */
@Composable
fun YearReviewScreen(review: YearReview, onClose: () -> Unit) {
    CompositionLocalProvider(LocalInk provides DarkInk) {
        val ink = LocalInk.current
        val pages = remember(review) { review.pages }
        val pager = rememberPagerState { pages.size }
        val scope = rememberCoroutineScope()
        val context = LocalContext.current
        val picture = rememberGraphicsLayer()
        val year = review.year.toString()
        BackHandler { if (pager.currentPage > 0) scope.launch { pager.animateScrollToPage(pager.currentPage - 1) } else onClose() }
        Surface(Modifier.fillMaxSize().testTag("yearReview"), color = Color.Black) {
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
                StoryHeader(L10n.f("Your %@ in review", year), pager.currentPage, pages.size, onClose)
                HorizontalPager(pager, Modifier.weight(1f).fillMaxWidth()) { index ->
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                        Column(Modifier.widthIn(max = MAX_CONTENT_WIDTH.dp).fillMaxWidth().verticalScroll(rememberScrollState())
                            .padding(start = 24.dp, end = 24.dp, top = 12.dp, bottom = 24.dp)) {
                            ReviewPage(review, pages[index], active = pager.settledPage == index, picture)
                        }
                    }
                }
                val first = pager.currentPage == 0
                val last = pager.currentPage == pages.lastIndex
                StoryKeys(first, last, L10n.t(if (first) "Let's go" else if (last) "Done" else "Next"),
                    onBack = { scope.launch { pager.animateScrollToPage(pager.currentPage - 1) } },
                    onNext = { if (last) onClose() else scope.launch { pager.animateScrollToPage(pager.currentPage + 1) } }) {
                    if (pages[pager.currentPage] == YearReview.Page.SHARE) {
                        Button({ scope.launch { sharePicture(context, picture, year) } }, Modifier.weight(1f).height(50.dp).testTag("yearReviewShare"),
                            shape = RoundedCornerShape(14.dp), colors = ButtonDefaults.buttonColors(containerColor = ink.fill, contentColor = ink.ink)) {
                            Icon(Icons.Filled.Share, null, Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(L10n.t("Share"), fontWeight = FontWeight.SemiBold, maxLines = 1)
                        }
                    }
                }
            }
        }
    }
}

/** The picture as a PNG through the share sheet (cache/share, the app's FileProvider). */
private suspend fun sharePicture(context: Context, layer: GraphicsLayer, year: String) {
    val bitmap = runCatching { layer.toImageBitmap().asAndroidBitmap() }.getOrNull() ?: return
    val file = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "share").apply { mkdirs() }
        File(dir, "publit-$year.png").apply { outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) } }
    }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

private fun km(meters: Double) = "${number(meters / 1000)} km"

@Composable
private fun ReviewPage(r: YearReview, page: YearReview.Page, active: Boolean, picture: GraphicsLayer) {
    val ink = LocalInk.current
    val s = r.summary
    Column(Modifier.fillMaxWidth().testTag("yearReview-${page.name.lowercase()}"), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        when (page) {
            YearReview.Page.INTRO -> {
                StoryChip(L10n.t("Year in review"), highlighted = true)
                Text(L10n.f("Your %@", r.year.toString()), color = ink.ink, fontSize = 52.sp, lineHeight = 56.sp, fontWeight = FontWeight.Black,
                    modifier = Modifier.semantics { heading() })
                Row(Modifier.height(IntrinsicSize.Min).padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StoryStat("${s.trips}", if (s.trips == 1) L10n.t("Trip") else L10n.t("Trips"), Modifier.weight(1f))
                    StoryStat(number(s.meters / 1000), L10n.t("Kilometres"), Modifier.weight(1f))
                    StoryStat("${r.daysWithTrips}", L10n.t("Days with a trip"), Modifier.weight(1f))
                }
            }
            YearReview.Page.DISTANCE -> {
                val share = r.earthShare
                StoryChip(L10n.t("Distance"), highlighted = false)
                Headline(s.meters, active) { km(it) }
                Lead(if (share >= 1) L10n.f("%@ times around the Earth", String.format(Locale.getDefault(), "%.1f", share))
                     else L10n.f("%@ of the way around the Earth", percent(maxOf(0.01, share))))
                ReviewCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        val sweep by animateFloatAsState(if (active) minOf(1.0, maxOf(0.02, share)).toFloat() else 0f, tween(1100), label = "earth")
                        Box(Modifier.size(84.dp), contentAlignment = Alignment.Center) {
                            Canvas(Modifier.size(84.dp)) {
                                val w = 10.dp.toPx()
                                drawCircle(ink.fill, radius = size.minDimension / 2 - w / 2, style = Stroke(w))
                                drawArc(ink.ink, -90f, 360f * sweep, false, Offset(w / 2, w / 2), Size(size.width - w, size.height - w),
                                    style = Stroke(w, cap = StrokeCap.Round))
                            }
                            Icon(Icons.Filled.Public, null, Modifier.size(32.dp), tint = ink.ink)
                        }
                        Spacer(Modifier.width(16.dp))
                        Column(Modifier.semantics(mergeDescendants = true) {}) {
                            Text(L10n.t("Longest trip"), color = ink.muted, fontSize = 15.sp)
                            Text(km(r.longestMeters), color = ink.ink, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
            YearReview.Page.TIME -> {
                StoryChip(L10n.t("On board"), highlighted = false)
                Headline(s.rideSeconds / 3600, active) { "${number(it)} h" }
                Lead(if (r.daysWithTrips == 1) L10n.t("on 1 day") else L10n.f("on %lld days", r.daysWithTrips))
                ReviewCard { YearDaysGrid(r.days, r.firstWeekday) }
            }
            YearReview.Page.MONTHS -> {
                val busiest = r.busiestMonth
                StoryChip(L10n.t("Busiest month"), highlighted = false)
                Text(busiest?.let { Month.of(it.index).getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault()).replaceFirstChar { c -> c.titlecase() } } ?: "–",
                    color = ink.ink, fontSize = 52.sp, lineHeight = 56.sp, fontWeight = FontWeight.Black, maxLines = 1, modifier = Modifier.semantics { heading() })
                if (busiest != null) Lead(L10n.f("%lld trips", busiest.trips))
                ReviewCard { MonthBars(s.bars, busiest?.index, active) }
            }
            YearReview.Page.LINES -> {
                StoryChip(L10n.t("Line of the year"), highlighted = true)
                s.lines.firstOrNull()?.let { top ->
                    Box(Modifier.height(56.dp).padding(vertical = 6.dp).graphicsLayer(scaleX = 2f, scaleY = 2f, transformOrigin = TransformOrigin(0f, 0.5f)),
                        contentAlignment = Alignment.CenterStart) { LineBadge(top.ride) }
                    Headline(top.rides.toDouble(), active) { v -> v.roundToInt().let { if (it == 1) L10n.t("1 ride") else L10n.f("%lld rides", it) } }
                }
                if (s.lines.size > 1) ReviewCard {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        s.lines.drop(1).take(4).forEach { l ->
                            val rides = if (l.rides == 1) L10n.t("1 ride") else L10n.f("%lld rides", l.rides)
                            Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "${l.ride.lineName}, $rides" },
                                verticalAlignment = Alignment.CenterVertically) {
                                LineBadge(l.ride, compact = true)
                                Spacer(Modifier.weight(1f))
                                Text(rides, color = ink.muted, fontSize = 15.sp)
                            }
                        }
                    }
                }
            }
            YearReview.Page.MODES -> {
                StoryChip(L10n.t("By mode"), highlighted = false)
                r.topMode?.let { (top, share) ->
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.semantics(mergeDescendants = true) { heading() }) {
                        Icon(symbolIcon(top.group.symbol), null, Modifier.size(44.dp), tint = ink.ink)
                        Spacer(Modifier.width(10.dp))
                        Text(top.group.title, color = ink.ink, fontSize = 46.sp, fontWeight = FontWeight.Black, maxLines = 1)
                    }
                    Lead(L10n.f("%@ of your kilometres", percent(share)))
                }
                ReviewCard {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        ModeShareBar(s.modes, 18.dp)
                        s.modes.forEachIndexed { i, m ->
                            Row(Modifier.semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                                Box(Modifier.size(9.dp).clip(CircleShape).background(ink.ink.copy(alpha = modeShade(i))))
                                Spacer(Modifier.width(8.dp))
                                Icon(symbolIcon(m.group.symbol), null, Modifier.size(16.dp), tint = ink.ink)
                                Spacer(Modifier.width(6.dp))
                                Text(m.group.title, color = ink.ink, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                Text(km(m.meters), color = ink.muted, fontSize = 15.sp)
                            }
                        }
                    }
                }
            }
            YearReview.Page.WHEN -> {
                val parts = listOf("Mostly in the morning rush", "Mostly during the day", "Mostly in the evening rush", "Mostly in the evening and at night")
                StoryChip(L10n.t("When you travel"), highlighted = false)
                Text(DayOfWeek.of(r.favouriteWeekday + 1).getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault()).replaceFirstChar { it.titlecase() },
                    color = ink.ink, fontSize = 52.sp, lineHeight = 56.sp, fontWeight = FontWeight.Black, maxLines = 1, modifier = Modifier.semantics { heading() })
                Lead(L10n.t(parts[r.favouritePart]))
                ReviewCard { TravelHeatGrid(s.heat, cellHeight = 26.dp) }
            }
            YearReview.Page.COUNTRIES -> {
                StoryChip(L10n.t("Countries"), highlighted = false)
                Headline(s.countries.size.toDouble(), active) { v -> v.roundToInt().let { if (it == 1) L10n.t("1 country") else L10n.f("%lld countries", it) } }
                Text(s.countries.take(12).joinToString(" ") { TravelStats.flag(it.code) }, fontSize = 38.sp, modifier = Modifier.clearAndSetSemantics { })
                ReviewCard {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        s.countries.take(6).forEach { c ->
                            Row(Modifier.semantics(mergeDescendants = true) {}) {
                                Text(Locale("", c.code.uppercase()).displayCountry, color = ink.ink, fontSize = 15.sp, modifier = Modifier.weight(1f))
                                Text(if (c.trips == 1) L10n.t("1 trip") else L10n.f("%lld trips", c.trips), color = ink.muted, fontSize = 15.sp)
                            }
                        }
                    }
                }
            }
            YearReview.Page.PUNCTUALITY -> {
                val share = s.punctuality.share ?: 0.0
                StoryChip(L10n.t("Punctuality"), highlighted = false)
                Headline(share, active, if (share >= 0.9) ink.live else ink.ink) { percent(it) }
                Lead(L10n.t("of your arrivals on time"))
                ReviewCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        PunctualityRing(s.punctuality, 110.dp, 20.sp)
                        Spacer(Modifier.width(20.dp))
                        Column(Modifier.semantics(mergeDescendants = true) {}) {
                            Text(L10n.t("Lost to delays"), color = ink.muted, fontSize = 15.sp)
                            Text(duration(s.lostSeconds), color = ink.ink, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
            YearReview.Page.CO2 -> {
                StoryChip(L10n.t("CO₂"), highlighted = false)
                Headline(s.savedGrams / 1000, active, ink.live) { "${number(it)} kg" }
                Lead(L10n.t("CO₂ saved against the car"))
                ReviewCard {
                    Box(Modifier.fillMaxWidth().height(120.dp), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Eco, null, Modifier.size(64.dp), tint = ink.live)
                    }
                }
            }
            YearReview.Page.SHARE -> {
                StoryChip(L10n.t("Share"), highlighted = true)
                Box(Modifier.fillMaxWidth().height((PICTURE_HEIGHT * PICTURE_SCALE).dp), contentAlignment = Alignment.TopCenter) {
                    Box(Modifier.requiredSize(PICTURE_WIDTH.dp, PICTURE_HEIGHT.dp)
                        .graphicsLayer(scaleX = PICTURE_SCALE, scaleY = PICTURE_SCALE, transformOrigin = TransformOrigin(0.5f, 0f))
                        .clip(RoundedCornerShape(22.dp))
                        .drawWithContent { picture.record { this@drawWithContent.drawContent() }; drawLayer(picture) }) {
                        YearReviewPicture(r)
                    }
                }
            }
        }
    }
}

private fun duration(seconds: Long): String {
    val h = seconds / 3600
    val m = (seconds % 3600) / 60
    return if (h > 0) "$h h $m min" else "$m min"
}

/** A big number that rolls up from zero when its page comes on screen. */
@Composable
private fun Headline(value: Double, active: Boolean, color: Color = LocalInk.current.ink, format: (Double) -> String) {
    val reduceMotion = rememberReduceMotion()
    val shown by animateFloatAsState(if (active || reduceMotion) value.toFloat() else 0f, if (reduceMotion) tween(0) else tween(900), label = "figure")
    Text(format(shown.toDouble()), color = color, fontSize = 58.sp, lineHeight = 62.sp, fontWeight = FontWeight.Black, maxLines = 1,
        modifier = Modifier.clearAndSetSemantics { contentDescription = format(value); heading() })
}

@Composable
private fun Lead(text: String) {
    Text(text, color = LocalInk.current.muted, fontSize = 20.sp, lineHeight = 26.sp)
}

@Composable
private fun ReviewCard(content: @Composable () -> Unit) {
    Box(Modifier.padding(top = 6.dp).fillMaxWidth().background(LocalInk.current.surface, RoundedCornerShape(22.dp)).padding(16.dp)) { content() }
}

/** Twelve bars, the busiest month in ink, growing when the page comes on screen. */
@Composable
private fun MonthBars(bars: List<TravelStats.Bar>, busiest: Int?, active: Boolean) {
    val ink = LocalInk.current
    val grow by animateFloatAsState(if (active) 1f else 0f, tween(700), label = "bars")
    val top = maxOf(1, bars.maxOfOrNull { it.trips } ?: 1)
    Column(Modifier.clearAndSetSemantics { contentDescription = L10n.t("Trips over time") }) {
        Canvas(Modifier.fillMaxWidth().height(140.dp)) {
            val gap = 6.dp.toPx()
            val w = (size.width - gap * (bars.size - 1)) / bars.size
            bars.forEachIndexed { i, b ->
                val h = if (b.trips == 0) 2.dp.toPx() else size.height * b.trips / top * grow
                drawRoundRect(if (b.index == busiest) ink.ink else ink.ink.copy(alpha = 0.3f), Offset(i * (w + gap), size.height - h),
                    Size(w, h), CornerRadius(3.dp.toPx()))
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
            bars.forEach { b ->
                Text(Month.of(b.index).getDisplayName(TextStyle.NARROW_STANDALONE, Locale.getDefault()), color = ink.muted, fontSize = 11.sp,
                    modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            }
        }
    }
}

/** Every day of the year as a small square, a week per column (Monday on top), darker with more trips, two rows of half a year (iOS `YearDaysGrid`). */
@Composable
private fun YearDaysGrid(days: List<Int>, firstWeekday: Int) {
    val ink = LocalInk.current
    val columns = (firstWeekday + days.size + 6) / 7
    val half = (columns + 1) / 2
    val top = maxOf(1, days.maxOrNull() ?: 1)
    Canvas(Modifier.fillMaxWidth().aspectRatio(half / 15f).clearAndSetSemantics { }) {
        val gap = 2.dp.toPx()
        val cell = (size.width - gap * (half - 1)) / half
        days.forEachIndexed { i, n ->
            val k = i + firstWeekday
            val column = k / 7
            drawRoundRect(if (n == 0) ink.fill else ink.ink.copy(alpha = 0.35f + 0.65f * n / top),
                Offset((column % half) * (cell + gap), (k % 7 + if (column < half) 0 else 8) * (cell + gap)), Size(cell, cell), CornerRadius(cell * 0.25f))
        }
    }
}

private val PictureInk = Color(0xFF111111)
private val PictureGreen = Color(0xFF30D158)
private val PictureMuted = Color.White.copy(alpha = 0.6f)

/** The picture of the year to share (iOS `YearReviewPicture`): story-sized, logo colours, the big figures, publit.eu. */
@Composable
private fun YearReviewPicture(r: YearReview) {
    val s = r.summary
    Column(Modifier.requiredSize(PICTURE_WIDTH.dp, PICTURE_HEIGHT.dp).background(PictureInk).padding(28.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            PublitMark(Modifier.size(34.dp))
            Spacer(Modifier.width(10.dp))
            Text("Publit", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold)
        }
        Spacer(Modifier.weight(1f))
        Text(L10n.f("My %@", r.year.toString()), color = Color.White, fontSize = 56.sp, lineHeight = 60.sp, fontWeight = FontWeight.Black, maxLines = 1)
        Text(L10n.t("on public transport"), color = PictureMuted, fontSize = 20.sp, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.weight(1f))
        Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
            Row { PictureFigure("${s.trips}", if (s.trips == 1) L10n.t("Trip") else L10n.t("Trips"), Modifier.weight(1f)); PictureFigure(number(s.meters / 1000), L10n.t("Kilometres"), Modifier.weight(1f)) }
            Row { PictureFigure(number(s.rideSeconds / 3600), L10n.t("Hours on board"), Modifier.weight(1f)); PictureFigure("${r.daysWithTrips}", L10n.t("Days with a trip"), Modifier.weight(1f)) }
            Row {
                PictureFigure("${s.countries.size}", if (s.countries.size == 1) L10n.t("Country") else L10n.t("Countries"), Modifier.weight(1f))
                PictureFigure(number(s.savedGrams / 1000), L10n.t("kg CO₂ saved"), Modifier.weight(1f), PictureGreen)
            }
        }
        Spacer(Modifier.weight(1f))
        s.lines.firstOrNull()?.let { top ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                CompositionLocalProvider(LocalInk provides DarkInk) { LineBadge(top.ride) }
                Spacer(Modifier.width(10.dp))
                Text(L10n.t("Line of the year"), color = PictureMuted, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
            Spacer(Modifier.height(20.dp))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(7.dp).background(Signature, CircleShape))
            Spacer(Modifier.width(6.dp))
            Text("publit.eu", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun PictureFigure(value: String, label: String, modifier: Modifier, tint: Color = Color.White) {
    Column(modifier) {
        Text(value, color = tint, fontSize = 30.sp, fontWeight = FontWeight.Black, maxLines = 1)
        Text(label, color = PictureMuted, fontSize = 13.sp, maxLines = 1)
    }
}

/** The app icon: the white "p" with its yellow stop on a faint tile (geometry as `LogoLoader`). */
@Composable
private fun PublitMark(modifier: Modifier) {
    Canvas(modifier.background(Color.White.copy(alpha = 0.08f), RoundedCornerShape(8.dp))) {
        val s = size.minDimension / 1024f
        fun pt(x: Float, y: Float) = Offset(x * s, y * s)
        val path = Path().apply {
            moveTo(362 * s, 772 * s); lineTo(362 * s, 402 * s)
            arcTo(Rect(pt(362f, 252f), pt(662f, 552f)), 180f, 270f, false)
            lineTo(362 * s, 552 * s)
        }
        drawPath(path, Color.White, style = Stroke(96 * s, cap = StrokeCap.Round, join = StrokeJoin.Round))
        drawCircle(Signature, radius = 58 * s, center = Offset(size.width / 2, size.height / 2 + (402 - 512) * s))
    }
}
