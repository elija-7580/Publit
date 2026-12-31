// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class OSMRestaurantTests: XCTestCase {
    func testAdjacentRestaurantsHaveDistinctEditorTargetsAndHours() throws {
        let data = Data(#"""
        {"elements":[
          {"type":"node","id":4200000012,"lat":48.2,"lon":16.37,"tags":{"amenity":"restaurant","name":"Nord","opening_hours":"Mo-Fr 10:00-20:00; PH off"}},
          {"type":"way","id":4200000012,"center":{"lat":48.20001,"lon":16.37},"tags":{"amenity":"restaurant","name":"Süd"}}
        ]}
        """#.utf8)
        let places = try OSMRestaurant.parse(data)
        XCTAssertEqual(places.map(\.match.name), ["Nord", "Süd"])
        XCTAssertNotEqual(places[0].match.id, places[1].match.id)
        XCTAssertEqual(places[0].openingHours, "Mo-Fr 10:00-20:00; PH off")
        XCTAssertNil(places[1].openingHours)
        XCTAssertEqual(places[0].editURL.absoluteString, "https://www.openstreetmap.org/edit?editor=id&node=4200000012")
        XCTAssertEqual(places[1].editURL.absoluteString, "https://www.openstreetmap.org/edit?editor=id&way=4200000012")
    }

    func testUnclearHoursAndUnusableObjects() throws {
        let data = Data(#"""
        {"elements":[
          {"type":"relation","id":3,"center":{"lat":48,"lon":16},"tags":{"amenity":"restaurant","name":"A","opening_hours":"by appointment"}},
          {"type":"area","id":2,"lat":48,"lon":16,"tags":{"amenity":"restaurant","name":"B"}},
          {"type":"node","id":0,"lat":48,"lon":16,"tags":{"amenity":"restaurant","name":"C"}}
        ]}
        """#.utf8)
        let places = try OSMRestaurant.parse(data)
        XCTAssertEqual(places.count, 1)
        XCTAssertEqual(places.first?.openingHours, "by appointment")
        XCTAssertEqual(places.first?.editURL.absoluteString, "https://www.openstreetmap.org/edit?editor=id&relation=3")
        XCTAssertThrowsError(try OSMRestaurant.parse(Data(#"{"elements":[],"remark":"runtime error"}"#.utf8)))
    }
}
