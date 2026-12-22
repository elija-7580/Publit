// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "To my flight" (#381): finding the airport, when to be there, flight search and train comparison.
final class FlightPlanTests: XCTestCase {
    func testFindsTheAirportOfADestination() {
        XCTAssertEqual(FlightPlan.airport(at: LatLon(lat: 48.1203, lon: 16.5631))?.iata, "VIE", "Flughafen Wien station")
        XCTAssertEqual(FlightPlan.airport(at: LatLon(lat: 50.0510, lon: 8.5706))?.iata, "FRA", "Frankfurt Fernbahnhof")
        XCTAssertNil(FlightPlan.airport(at: LatLon(lat: 48.2085, lon: 16.3721)), "Stephansplatz is no airport")
        XCTAssertEqual(FlightPlan.airport(at: LatLon(lat: 48.1300, lon: 16.6200), name: "Flughafen Wien Ost")?.iata, "VIE",
                       "outside the circle, named after the airport")
        XCTAssertNil(FlightPlan.airport(at: LatLon(lat: 48.1300, lon: 16.6200), name: "Fischamend"))
        XCTAssertTrue(FlightPlan.all.count > 400)
    }

    func testArriveEarlierOutsideSchengenAndLaterWithHandLuggage() throws {
        let vie = try XCTUnwrap(FlightPlan.airport("VIE")), muc = try XCTUnwrap(FlightPlan.airport("MUC"))
        let lhr = try XCTUnwrap(FlightPlan.airport("LHR"))
        let dep = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(FlightPlan.arriveBy(departure: dep, from: vie, to: muc, handLuggageOnly: false), dep.addingTimeInterval(-120 * 60))
        XCTAssertEqual(FlightPlan.arriveBy(departure: dep, from: vie, to: lhr, handLuggageOnly: false), dep.addingTimeInterval(-180 * 60))
        XCTAssertEqual(FlightPlan.arriveBy(departure: dep, from: vie, to: nil, handLuggageOnly: true), dep.addingTimeInterval(-90 * 60))
        XCTAssertFalse(FlightPlan.withinSchengen(from: lhr, to: vie))
    }

    func testSearchAndTrainComparison() throws {
        XCTAssertEqual(FlightPlan.search("muc").first?.iata, "MUC")
        XCTAssertEqual(FlightPlan.search("Zurich").first?.iata, "ZRH", "accents folded")
        XCTAssertTrue(FlightPlan.search("x").isEmpty)
        let vie = try XCTUnwrap(FlightPlan.airport("VIE"))
        XCTAssertTrue(FlightPlan.compareTrain(from: vie, to: try XCTUnwrap(FlightPlan.airport("MUC"))))
        XCTAssertFalse(FlightPlan.compareTrain(from: vie, to: try XCTUnwrap(FlightPlan.airport("LIS"))), "too far for the train")
        let url = FlightPlan.searchURL(from: vie, to: FlightPlan.airport("MUC"), on: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://duckduckgo.com/?q=flights%20VIE%20to%20MUC%202027-01-15"))
    }

    @MainActor
    func testFlightSetsArriveByAndGoesWithTheAirport() async throws {
        let plan = PlanModel()
        plan.to = .place(SavedPlace(id: "vie", name: "Flughafen Wien", subtitle: nil, lat: 48.1203, lon: 16.5631, stopId: nil))
        let vie = try XCTUnwrap(plan.destinationAirport)
        XCTAssertEqual(vie.iata, "VIE")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let flight = FlightInfo(departure: now.addingTimeInterval(5 * 3600), from: vie, to: FlightPlan.airport("LHR"), handLuggageOnly: false)
        plan.apply(flight, now: now)
        XCTAssertEqual(plan.timeMode, .arriveBy)
        XCTAssertEqual(plan.date, now.addingTimeInterval(2 * 3600), "3 h before a flight leaving Schengen")
        XCTAssertTrue(plan.searchStarted)
        plan.to = .place(SavedPlace(id: "x", name: "Stephansplatz", subtitle: nil, lat: 48.2085, lon: 16.3721, stopId: nil))
        XCTAssertNil(plan.flight, "another destination drops the flight")
        XCTAssertNil(plan.destinationAirport)
    }
}
