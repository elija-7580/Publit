// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorNode
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.graphics.vector.toPath
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.MapPalette
import io.github.elija7580.publit.data.MapStation
import io.github.elija7580.publit.data.ModeSymbol
import io.github.elija7580.publit.data.LiveVehicle
import io.github.elija7580.publit.data.RentalsResponse
import kotlin.math.roundToInt

/**
 * The station map's marks as TransitGraph's map page draws them (`map-layers.js`, 09.12.2026): stops as symbols by kind
 * of transport, live vehicles as coloured dots with their line number inside, bike and scooter docks as dots with their
 * count. Every colour comes from [MapPalette]; the glyphs are the app's own mode icons ([symbolIcon]).
 */
object MapSymbols {
    /** One symbol tile (dp): the map page's 64 px images at 0.35. */
    private const val TILE_DP = 22f
    private const val CORNER_DP = 4f
    /** Share of the tile the glyph fills. */
    private const val GLYPH = 0.72f

    private fun color(hex: String): Color = hexColor(hex)

    /** A station's pin: its symbols standing on the point, its name under them when it has one to show. */
    fun stop(s: MapStation, label: String?): MapContent.Dot =
        MapContent.Dot(s.coordinate, Color.White, Color.White, TILE_DP, 0f, id = "s|" + s.id, label = label,
            kind = MapContent.Kind.STOP, icon = MapPalette.stopIconKey(s.stopFamilies))

    /** A live vehicle: the colour of its kind, its line number inside (from zoom 14), aircraft smaller and without one. */
    fun vehicle(v: LiveVehicle): MapContent.Dot {
        val type = v.routeType ?: MapPalette.routeTypeOfMode(v.mode)
        val air = MapPalette.isAir(type)
        return MapContent.Dot(v.coordinate, color(MapPalette.vehicle(type).fill), Color.White, 12f, 2f, id = "v|" + v.id,
            label = if (air) null else v.routeShortName,
            kind = if (air) MapContent.Kind.AIRCRAFT else MapContent.Kind.VEHICLE)
    }

    /** A bike or scooter dock: the Bicycle colour, the Scooter one for scooters, the vehicles there now inside. */
    fun dock(st: RentalsResponse.Station): MapContent.Dot {
        val swatch = MapPalette.dock(st.formFactors?.firstOrNull())
        return MapContent.Dot(LatLon(st.lat, st.lon), color(swatch.fill), Color.White, 18f, 2f, id = "rs|" + st.id,
            label = st.numVehiclesAvailable?.toString() ?: "", kind = MapContent.Kind.DOCK, labelColor = color(swatch.text))
    }

    /** A free bike or scooter: a small dot in the colour of its kind. */
    fun freeVehicle(v: RentalsResponse.Vehicle): MapContent.Dot =
        MapContent.Dot(LatLon(v.lat, v.lon), color(MapPalette.freeVehicle(v.formFactor).fill), Color.White, 7f, 1f, id = "rv|" + v.id)

    private fun glyph(family: MapPalette.StopFamily): ImageVector = symbolIcon(when (family) {
        MapPalette.StopFamily.PLANE -> ModeSymbol.AIRPLANE
        MapPalette.StopFamily.TRAIN -> ModeSymbol.TRAIN
        MapPalette.StopFamily.FUNICULAR -> ModeSymbol.FUNICULAR
        MapPalette.StopFamily.FERRY -> ModeSymbol.FERRY
        MapPalette.StopFamily.TRAM -> ModeSymbol.TRAM
        MapPalette.StopFamily.BUS -> ModeSymbol.BUS
    })

    /**
     * The map image for a stop symbol key (`stop-train+bus`): one rounded tile per family in the family's colour with
     * its glyph in white, side by side and touching, as the map page joins its icons. Null for a key that is not one.
     */
    fun stopIcon(key: String, density: Float): Bitmap? {
        val families = MapPalette.familiesOfKey(key)
        if (families.isEmpty()) return null
        val tile = (TILE_DP * density).roundToInt().coerceAtLeast(8)
        val bitmap = Bitmap.createBitmap(tile * families.size, tile, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL; color = android.graphics.Color.WHITE }
        val corner = CORNER_DP * density
        families.forEachIndexed { i, family ->
            val left = (i * tile).toFloat()
            fill.color = color(family.swatch.fill).toArgb()
            canvas.drawRoundRect(RectF(left, 0f, left + tile, tile.toFloat()), corner, corner, fill)
            drawVector(canvas, glyph(family), left + tile * (1 - GLYPH) / 2, tile * (1 - GLYPH) / 2, tile * GLYPH, ink)
        }
        return bitmap
    }

    /** Draws [vector]'s paths filled with [paint] into a square of [size] px at ([x], [y]). */
    private fun drawVector(canvas: Canvas, vector: ImageVector, x: Float, y: Float, size: Float, paint: Paint) {
        val matrix = Matrix().apply {
            setScale(size / vector.viewportWidth, size / vector.viewportHeight)
            postTranslate(x, y)
        }
        fun draw(node: VectorNode) {
            when (node) {
                is VectorGroup -> node.forEach { draw(it) }
                is VectorPath -> {
                    val path = node.pathData.toPath().asAndroidPath()
                    path.fillType = if (node.pathFillType == PathFillType.EvenOdd) android.graphics.Path.FillType.EVEN_ODD
                        else android.graphics.Path.FillType.WINDING
                    path.transform(matrix)
                    canvas.drawPath(path, paint)
                }
            }
        }
        draw(vector.root)
    }
}
