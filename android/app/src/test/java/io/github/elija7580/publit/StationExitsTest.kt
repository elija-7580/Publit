package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.StationEntrance
import io.github.elija7580.publit.data.StationExits
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Exit numbers of underground stations from OpenStreetMap ("Take exit B2"). */
class StationExitsTest {
    private val path = listOf(LatLon(48.0, 11.0), LatLon(48.001, 11.0))
    private val near = StationEntrance(1, "A", LatLon(48.0005, 11.0))
    private val through = StationEntrance(2, "C", LatLon(48.0, 11.002))

    @Test fun mapAndSpokenDirectionsUseTheSameDoor() {
        val t = java.time.Instant.EPOCH
        val walk = io.github.elija7580.publit.data.Leg("WALK",
            io.github.elija7580.publit.data.Place("A", lat = 48.0, lon = 11.0),
            io.github.elija7580.publit.data.Place("B", lat = 48.001, lon = 11.0),
            120, t, t.plusSeconds(120))
        try {
            StationExits.store(listOf(StationEntrance(3, "D", LatLon(48.0009, 11.0)), near), walk)
            val route = io.github.elija7580.publit.data.WalkRoute(walk)
            assertEquals(near, route.exitDoor)
            assertEquals(near.label, route.maneuvers.first().exitRef)
        } finally { StationExits.clear() }
    }

    @Test fun entranceTheRoutePassesThroughWins() {
        assertEquals("C", StationExits.pick(listOf(near, through), path, LatLon(48.0005, 11.0), 55.0, setOf(2L))?.ref)
        assertEquals("A", StationExits.pick(listOf(near, through), path, LatLon(48.0005, 11.0), 55.0, emptySet())?.ref)
    }

    @Test fun withoutLevelsTheFirstEntranceNextToThePath() {
        val later = StationEntrance(3, "D", LatLon(48.0009, 11.0))
        assertEquals("A", StationExits.pick(listOf(later, near), path, null, null, emptySet())?.ref)
        assertNull(StationExits.pick(listOf(through), path, null, null, emptySet()))
    }

    @Test fun onlyShortRefsAreExitNumbers() {
        assertEquals("B2", StationExits.clean(" B2 "))
        assertNull(StationExits.clean("Ausgang Nord-West"))
        assertNull(StationExits.clean("A;B"))
    }

    @Test fun doorTowardsTheWalkWhenNoneIsOnTheWay() {
        val walk = listOf(LatLon(48.0, 11.0), LatLon(48.0027, 11.0))
        val north = StationEntrance(1, "3", LatLon(48.0003, 11.0005))
        val south = StationEntrance(2, "1", LatLon(47.9997, 11.0005))
        assertEquals("3", StationExits.pick(listOf(south, north), walk, null, null, emptySet())?.ref)
        assertNull(StationExits.pick(listOf(StationEntrance(4, "9", LatLon(48.0, 11.003))), walk, null, null, emptySet()))
    }

    @Test fun exitNamesAsOnTheSign() {
        assertEquals("Graben", StationExits.cleanName("Stephansplatz, Ausgang Graben"))
        assertEquals("3", StationExits.cleanName("Karlsplatz - Ausgang 3"))
        assertEquals("Nord", StationExits.cleanName("Ausgang Nord"))
        assertEquals("Mayor", StationExits.cleanName("Mayor"))
        assertNull(StationExits.cleanName("A very long description of where this door is"))
    }

    @Test fun signedDoorsShowTheirNameWhenTheyHaveNoNumber() {
        val named = StationEntrance(5, null, LatLon(48.0005, 11.0), name = "Graben")
        assertEquals("Graben", named.label)
        val plain = StationEntrance(6, null, LatLon(48.0005, 11.0))
        // Equally near: the signed door wins.
        assertEquals("Graben", StationExits.pick(listOf(plain, named), path, LatLon(48.0005, 11.0), 55.0, emptySet())?.label)
    }

    @Test fun tilesOfPublitsExitFile() {
        assertEquals("192_65", StationExits.tileKey(LatLon(48.2085, 16.3721)))
        assertEquals("161_-15", StationExits.tileKey(LatLon(40.4169, -3.7035)))
    }
}
