// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.OSMPlaces
import io.github.elija7580.publit.data.PlaceCategory
import org.junit.Assert.*
import org.junit.Test

class OSMPlacesTest {
    @Test fun nearbyRestaurantsKeepTheirOwnHoursAndEditTargetsAcrossReordering() {
        val places = OSMPlaces.parse("""{"elements":[
          {"type":"node","id":4200000012,"lat":48.2,"lon":16.37,"tags":{"amenity":"restaurant","name":"Nord","opening_hours":"Mo-Fr 10:00-20:00; PH off"}},
          {"type":"way","id":4200000012,"center":{"lat":48.20001,"lon":16.37},"tags":{"amenity":"restaurant","name":"Süd"}}
        ]}""", PlaceCategory.RESTAURANT)
        assertEquals(listOf("Nord", "Süd"), places.map { it.name })
        assertNotEquals(places[0].markerId, places[1].markerId)
        val selected = places[0].markerId
        val first = places.reversed().single { it.markerId == selected }
        assertEquals("Mo-Fr 10:00-20:00; PH off", first.openingHours)
        assertNull(places[1].openingHours)
        assertEquals("https://www.openstreetmap.org/edit?editor=id&node=4200000012", first.editUrl)
        assertEquals("https://www.openstreetmap.org/edit?editor=id&way=4200000012", places[1].editUrl)
    }

    @Test fun unrecognizedObjectsAndUnclearHours() {
        val place = OSMPlaces.parse("""{"elements":[
          {"type":"relation","id":3,"center":{"lat":48,"lon":16},"tags":{"amenity":"restaurant","name":"A","opening_hours":"by appointment"}},
          {"type":"area","id":2,"lat":48,"lon":16,"tags":{"amenity":"restaurant","name":"B"}},
          {"type":"node","id":0,"lat":48,"lon":16,"tags":{"amenity":"restaurant","name":"C"}}
        ]}""", PlaceCategory.RESTAURANT).single()
        assertEquals("by appointment", place.openingHours)
        assertEquals("https://www.openstreetmap.org/edit?editor=id&relation=3", place.editUrl)
    }
}
