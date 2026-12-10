// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.MapPalette
import io.github.elija7580.publit.data.MapPalette.StopFamily
import io.github.elija7580.publit.data.MapStation
import io.github.elija7580.publit.data.MapStop
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StationsGeoJsonDto
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitGraphMapping
import io.github.elija7580.publit.data.apiJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** The station map's palette, stop symbols and docks, as TransitGraph's map page draws them (route-colors.js, map-layers.js). */
class MapPaletteTest {

    @Test fun everyRouteTypeHasTheMapPagesColourAndText() {
        val expected = mapOf(
            "Tram" to ("3070A1" to "FFFFFF"), "Subway" to ("D1234F" to "FFFFFF"), "Train" to ("9A112F" to "FFFFFF"),
            "Bus" to ("126400" to "FFFFFF"), "Ferry" to ("640959" to "FFFFFF"), "CableTram" to ("2E2E2E" to "FFFFFF"),
            "CableCar" to ("2E2E2E" to "FFFFFF"), "Funicular" to ("2E2E2E" to "FFFFFF"), "Trolleybus" to ("3FA535" to "111111"),
            "Monorail" to ("F07C8C" to "111111"), "Bicycle" to ("00A878" to "111111"), "Scooter" to ("006B4F" to "FFFFFF"),
            "Airplane" to ("C66804" to "111111"),
        )
        for ((type, colours) in expected) {
            assertEquals(type, MapPalette.Swatch(colours.first, colours.second), MapPalette.swatch(type))
            assertEquals(type, MapPalette.swatch(type), MapPalette.swatch(type.uppercase()))
        }
    }

    @Test fun unknownTypesAreGreyAndAnUnknownVehicleIsGreyBlue() {
        assertEquals(MapPalette.Swatch("888888", "111111"), MapPalette.swatch("Hovercraft"))
        assertEquals(MapPalette.DEFAULT, MapPalette.swatch(null))
        // A grey-blue unlike the default: a gap in the data reads as unknown.
        assertEquals("A8B0BC", MapPalette.vehicle(null).fill)
        assertEquals("A8B0BC", MapPalette.vehicle("constructor").fill)
        assertEquals("9A112F", MapPalette.vehicle("Train").fill)
    }

    @Test fun aircraftAreTheirOwnDot() {
        assertTrue(MapPalette.isAir("Airplane"))
        assertTrue(MapPalette.isAir("air"))
        assertFalse(MapPalette.isAir("Bus"))
        assertFalse(MapPalette.isAir(null))
    }

    @Test fun aVehicleWithoutRouteTypeFallsBackToItsMode() {
        assertEquals("Train", MapPalette.routeTypeOfMode("RAIL"))
        assertEquals("Subway", MapPalette.routeTypeOfMode("SUBWAY"))
        assertEquals("Trolleybus", MapPalette.routeTypeOfMode("TROLLEYBUS"))
        assertNull(MapPalette.routeTypeOfMode("OTHER"))
    }

    @Test fun stopFamiliesFollowTheMapPage() {
        assertEquals(StopFamily.BUS, MapPalette.family("Trolleybus"))
        for (t in listOf("Train", "Subway", "CableTram", "CableCar", "Monorail")) assertEquals(t, StopFamily.TRAIN, MapPalette.family(t))
        assertEquals("its own symbol (10.12.2026)", StopFamily.FUNICULAR, MapPalette.family("Funicular"))
        assertEquals(StopFamily.TRAM, MapPalette.family("Tram"))
        assertEquals(StopFamily.FERRY, MapPalette.family("Ferry"))
        assertEquals(StopFamily.PLANE, MapPalette.family("Airplane"))
        // Bikes, scooters and unknown types read as a bus stop, as on the map page.
        assertEquals(StopFamily.BUS, MapPalette.family("Bicycle"))
        assertEquals(StopFamily.BUS, MapPalette.family("Whatever"))
    }

    @Test fun severalFamiliesAreRankedTrainBeforeBus() {
        assertEquals(listOf(StopFamily.TRAIN, StopFamily.BUS), MapPalette.stopFamilies(listOf("Bus", "Train")))
        assertEquals(listOf(StopFamily.TRAIN, StopFamily.FERRY, StopFamily.TRAM, StopFamily.BUS),
            MapPalette.stopFamilies(listOf("Trolleybus", "Tram", "Ferry", "Subway", "Bus", "Train")))
        // A subway and train stop is one train symbol.
        assertEquals(listOf(StopFamily.TRAIN), MapPalette.stopFamilies(listOf("Subway", "Train")))
        assertEquals(listOf(StopFamily.BUS), MapPalette.stopFamilies(emptyList()))
    }

    @Test fun anAirportIsAPlaneWhateverItsRoutes() {
        assertEquals(listOf(StopFamily.PLANE), MapPalette.stopFamilies(listOf("Bus"), airport = true))
        assertEquals(listOf(StopFamily.PLANE), MapPalette.stopFamilies(emptyList(), airport = true))
    }

    @Test fun iconKeysRoundTrip() {
        val families = listOf(StopFamily.TRAIN, StopFamily.BUS)
        assertEquals("stop-train+bus", MapPalette.stopIconKey(families))
        assertEquals(families, MapPalette.familiesOfKey("stop-train+bus"))
        assertEquals(emptyList<StopFamily>(), MapPalette.familiesOfKey("stop-train+boat"))
        assertEquals(emptyList<StopFamily>(), MapPalette.familiesOfKey("bus"))
    }

    @Test fun scooterDocksTakeTheScooterColourAndTheRestTheBicycleOne() {
        assertEquals(MapPalette.Swatch("006B4F", "FFFFFF"), MapPalette.dock("scooter_standing"))
        assertEquals(MapPalette.Swatch("006B4F", "FFFFFF"), MapPalette.dock("scooter_seated"))
        assertEquals(MapPalette.Swatch("00A878", "111111"), MapPalette.dock("bicycle"))
        assertEquals(MapPalette.Swatch("00A878", "111111"), MapPalette.dock("cargo_bicycle"))
        assertEquals(MapPalette.Swatch("00A878", "111111"), MapPalette.dock(null))
        assertEquals("006B4F", MapPalette.freeVehicle("scooter").fill)
        assertEquals("00A878", MapPalette.freeVehicle("bicycle").fill)
    }

    @Test fun theGeoJsonStationListCarriesKindsAndSymbols() {
        val body = """{"type":"FeatureCollection","features":[
            {"type":"Feature","geometry":{"type":"Point","coordinates":[15.98,45.80]},
             "properties":{"id":7,"globalId":"gt-zg-gk","name":"ZAGREB GLAVNI KOLODVOR","stationType":"Station",
                           "primaryRouteType":"Train","routeTypes":["Train","Tram","Bus"]}},
            {"type":"Feature","geometry":{"type":"Point","coordinates":[16.07,45.74]},
             "properties":{"id":8,"globalId":"gt-zag","name":"ZAGREB AIRPORT","stationType":"Airport","primaryRouteType":"Bus","routeTypes":[]}},
            {"type":"Feature","geometry":{"type":"Point","coordinates":[16.0,45.8]},"properties":{"id":9,"name":"NO ID"}}]}"""
        val dto = apiJson.decodeFromString(StationsGeoJsonDto.serializer(), body)
        val stops = dto.features.mapNotNull { TransitGraphMapping.mapStation(it)?.second }
        assertEquals(2, stops.size)
        val main = stops[0]
        assertEquals("gt-zg-gk", main.stopId)
        assertEquals(45.80, main.lat, 1e-9)
        assertEquals(15.98, main.lon, 1e-9)
        assertEquals(listOf("Train", "Tram", "Bus"), main.routeTypes)
        assertEquals(listOf("RAIL", "TRAM", "BUS"), main.modes)
        assertFalse(main.airport)
        // No set: the primary route type stands in, and the airport mark makes it a plane.
        assertEquals(listOf("Bus"), stops[1].routeTypes)
        assertTrue(stops[1].airport)
        val pins = MapStation.group(stops)
        assertEquals(listOf(StopFamily.TRAIN, StopFamily.TRAM, StopFamily.BUS), pins.first { it.id == "gt-zg-gk" }.stopFamilies)
        assertEquals(listOf(StopFamily.PLANE), pins.first { it.id == "gt-zag" }.stopFamilies)
    }

    @Test fun aGroupedPinJoinsItsStopsRouteTypes() {
        val a = MapStop("Hauptbahnhof", "a", null, 48.0, 16.0, routeTypes = listOf("Train"), modes = listOf("RAIL"))
        val b = MapStop("Hauptbahnhof", "b", null, 48.0001, 16.0001, routeTypes = listOf("Bus"), modes = listOf("BUS"))
        val pin = MapStation.group(listOf(b, a)).single()
        assertEquals(listOf(StopFamily.TRAIN, StopFamily.BUS), pin.stopFamilies)
    }

    /** A cable tram and a scooter lose their kind in the app's mode ("TRAM", "RENTAL"); their badge keeps the map's colour. */
    @Test fun badgesTakeTheServersRouteTypeBeforeTheMode() {
        val place = Place(name = "Stop", lat = 45.0, lon = 16.0)
        val cableTram = StopTime(place = place, mode = "TRAM", tripId = "t1", mapRouteType = "CableTram")
        assertEquals(MapPalette.swatch("CableTram"), cableTram.paletteSwatch)
        assertEquals("2E2E2E", cableTram.lineColors.background)

        val scooter = Leg(mode = "RENTAL", from = place, to = place, duration = 60, startTime = Instant.EPOCH,
            endTime = Instant.EPOCH.plusSeconds(60), mapRouteType = "Scooter")
        assertEquals(MapPalette.swatch("Scooter"), scooter.paletteSwatch)

        // No route type (an older cached row) or an unknown one: by mode, as before.
        assertEquals(MapPalette.swatch("Tram"), StopTime(place = place, mode = "TRAM", tripId = "t2").paletteSwatch)
        assertEquals(MapPalette.swatch("Tram"),
            StopTime(place = place, mode = "TRAM", tripId = "t3", mapRouteType = "Hovercraft").paletteSwatch)
    }

    @Test fun modesTheMapPaletteKnowsLikeTheIPhone() {
        assertEquals("CableTram", MapPalette.routeTypeOfMode("CABLETRAM"))
        assertEquals("Scooter", MapPalette.routeTypeOfMode("SCOOTER"))
        assertEquals("Bicycle", MapPalette.routeTypeOfMode("BICYCLE"))
    }
}
