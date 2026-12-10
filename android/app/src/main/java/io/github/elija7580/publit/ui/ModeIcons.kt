// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/**
 * U-Bahn / metro: a train front under a tunnel arch, like `tram.fill.tunnel` on iOS. Material's
 * `Icons.Filled.Subway` reads as a bus front at chip size, so U6 next to a bus looked like two buses
 * (Publit#245, CI screenshot of the route list).
 */
val SubwayTunnel: ImageVector by lazy {
    ImageVector.Builder("SubwayTunnel", 24.dp, 24.dp, 24f, 24f).apply {
        // The arch: a ring open at the bottom.
        path(fill = SolidColor(Color.Black), pathFillType = PathFillType.NonZero) {
            moveTo(2f, 22f); lineTo(2f, 12f)
            arcTo(10f, 10f, 0f, isMoreThanHalf = false, isPositiveArc = true, x1 = 22f, y1 = 12f)
            lineTo(22f, 22f); lineTo(20f, 22f); lineTo(20f, 12f)
            arcTo(8f, 8f, 0f, isMoreThanHalf = false, isPositiveArc = false, x1 = 4f, y1 = 12f)
            lineTo(4f, 22f); close()
        }
        // The train front with its window cut out, and two legs to the rails.
        path(fill = SolidColor(Color.Black), pathFillType = PathFillType.EvenOdd) {
            moveTo(9f, 7.5f); lineTo(15f, 7.5f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, x1 = 17f, y1 = 9.5f)
            lineTo(17f, 16f)
            arcTo(1.5f, 1.5f, 0f, isMoreThanHalf = false, isPositiveArc = true, x1 = 15.5f, y1 = 17.5f)
            lineTo(8.5f, 17.5f)
            arcTo(1.5f, 1.5f, 0f, isMoreThanHalf = false, isPositiveArc = true, x1 = 7f, y1 = 16f)
            lineTo(7f, 9.5f)
            arcTo(2f, 2f, 0f, isMoreThanHalf = false, isPositiveArc = true, x1 = 9f, y1 = 7.5f)
            close()
            // window
            moveTo(8.6f, 9.4f); lineTo(15.4f, 9.4f); lineTo(15.4f, 12.6f); lineTo(8.6f, 12.6f); close()
            // lamps
            moveTo(9f, 14.2f); lineTo(10.6f, 14.2f); lineTo(10.6f, 15.8f); lineTo(9f, 15.8f); close()
            moveTo(13.4f, 14.2f); lineTo(15f, 14.2f); lineTo(15f, 15.8f); lineTo(13.4f, 15.8f); close()
        }
        path(fill = SolidColor(Color.Black)) {
            moveTo(8.4f, 18f); lineTo(10f, 18f); lineTo(8.8f, 21f); lineTo(7.2f, 21f); close()
            moveTo(14f, 18f); lineTo(15.6f, 18f); lineTo(16.8f, 21f); lineTo(15.2f, 21f); close()
        }
    }.build()
}

/**
 * Funicular: a stepped car (level roof, floor along the slope) on an inclined track, so a funicular no longer shows
 * as a train or a cable car (10.12.2026). Material has no funicular icon; iOS draws the same shape (`FunicularShape`).
 */
val Funicular: ImageVector by lazy {
    ImageVector.Builder("Funicular", 24.dp, 24.dp, 24f, 24f).apply {
        // The track, rising from bottom left to top right.
        path(fill = SolidColor(Color.Black)) {
            moveTo(2f, 20.7f); lineTo(22f, 9.7f); lineTo(22f, 11.3f); lineTo(2f, 22.3f); close()
        }
        // The car: level roof, sloped floor, two windows cut out.
        path(fill = SolidColor(Color.Black), pathFillType = PathFillType.EvenOdd) {
            moveTo(5f, 5.5f); lineTo(17f, 5.5f); lineTo(17f, 11.25f); lineTo(5f, 17.85f); close()
            moveTo(7f, 7.5f); lineTo(10.6f, 7.5f); lineTo(10.6f, 10.5f); lineTo(7f, 10.5f); close()
            moveTo(11.4f, 7.5f); lineTo(15f, 7.5f); lineTo(15f, 10.5f); lineTo(11.4f, 10.5f); close()
        }
        // Two legs down to the track.
        path(fill = SolidColor(Color.Black)) {
            moveTo(7f, 16.75f); lineTo(8.4f, 15.98f); lineTo(8.4f, 17.2f); lineTo(7f, 17.97f); close()
            moveTo(13f, 13.45f); lineTo(14.4f, 12.68f); lineTo(14.4f, 13.9f); lineTo(13f, 14.67f); close()
        }
    }.build()
}
