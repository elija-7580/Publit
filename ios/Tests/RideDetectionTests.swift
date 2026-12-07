// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Optional automatic ride detection (#239) with synthetic activity and departures.
final class RideDetectionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let stopA = LatLon(lat: 48.1370, lon: 11.5750)

    private func act(_ seconds: Double, _ kind: RideDetection.Activity.Kind, _ confidence: Int = 2) -> RideDetection.Activity {
        RideDetection.Activity(start: t0.addingTimeInterval(seconds), kind: kind, confidence: confidence)
    }

    // MARK: Riding?

    func testWalkThenVehicleIsARide() {
        let a = [act(0, .walking), act(120, .stationary), act(300, .automotive)]
        XCTAssertEqual(RideDetection.rideStart(a, now: t0.addingTimeInterval(500)), t0.addingTimeInterval(300))
    }

    func testTooShortInAVehicleIsNoRide() {
        let a = [act(0, .walking), act(300, .automotive)]
        XCTAssertNil(RideDetection.rideStart(a, now: t0.addingTimeInterval(340)))
    }

    func testStandAtAStopKeepsTheRide() {
        let a = [act(0, .walking), act(100, .automotive), act(250, .stationary), act(280, .automotive)]
        XCTAssertEqual(RideDetection.rideStart(a, now: t0.addingTimeInterval(400)), t0.addingTimeInterval(100))
    }

    func testWalkingAfterwardsEndsIt() {
        let a = [act(0, .automotive), act(300, .walking)]
        XCTAssertNil(RideDetection.rideStart(a, now: t0.addingTimeInterval(400)))
    }

    func testCyclingIsNoTransitRide() {
        XCTAssertNil(RideDetection.rideStart([act(0, .cycling)], now: t0.addingTimeInterval(600)))
    }

    func testLowConfidenceIsNotEnough() {
        XCTAssertNil(RideDetection.rideStart([act(0, .walking), act(60, .automotive, 0)], now: t0.addingTimeInterval(600)))
    }

    func testOldRideIsNotSuggested() {
        let a = [act(0, .walking), act(60, .automotive)]
        XCTAssertNil(RideDetection.rideStart(a, now: t0.addingTimeInterval(60 + RideDetection.maxAge + 60)))
    }

    // MARK: Which ride?

    /// A line going north from stop A, one stop every 600 m and 90 s.
    private func line(_ id: String, name: String, north: Bool = true, departs: Double) -> RideDetection.Candidate {
        let stops: [Place] = (0..<6).map { k in
            let t = t0.addingTimeInterval(departs + Double(k * 90))
            let lat = stopA.lat + (north ? 1 : -1) * Double(k) * 0.0054
            return Place(name: "\(name)\(k)", stopId: "\(id)\(k)", parentId: nil, lat: lat, lon: stopA.lon, tz: nil,
                         arrival: t, departure: t.addingTimeInterval(20), scheduledArrival: t,
                         scheduledDeparture: t.addingTimeInterval(20), scheduledTrack: nil)
        }
        return RideDetection.Candidate(tripId: id, lineName: name, headsign: "\(name)5", mode: "SUBWAY",
                                       stopName: "\(name)0", stop: stopA, departure: t0.addingTimeInterval(departs),
                                       stops: stops, path: stops.map(\.coordinate))
    }

    func testPicksTheLineYouAreOnInTheRightDirection() {
        let north = line("n", name: "U3", departs: 0)
        let south = line("s", name: "U6", north: false, departs: 20)
        // Three minutes later, about two stops north.
        let here = LatLon(lat: stopA.lat + 2 * 0.0054, lon: stopA.lon)
        let m = RideDetection.matches([south, north], setOff: stopA, at: t0.addingTimeInterval(10), here: here,
                                      now: t0.addingTimeInterval(200))
        XCTAssertEqual(m.map(\.candidate.tripId), ["n"])
        XCTAssertTrue(m[0].onLine)
        XCTAssertEqual(m[0].boardIndex, 0)
    }

    func testNearTheStopBothDirectionsStayAndTheCloserTimeWins() {
        let a = line("a", name: "U3", departs: 0)
        let b = line("b", name: "U6", north: false, departs: 200)
        let m = RideDetection.matches([b, a], setOff: stopA, at: t0.addingTimeInterval(20), here: stopA,
                                      now: t0.addingTimeInterval(240))
        XCTAssertEqual(m.map(\.candidate.tripId), ["a", "b"])
        XCTAssertFalse(m[0].onLine)
    }

    func testDeparturesFarAwayOrAtAnotherTimeAreLeftOut() {
        var far = line("f", name: "Bus", departs: 0)
        far = RideDetection.Candidate(tripId: far.tripId, lineName: far.lineName, headsign: far.headsign, mode: far.mode,
                                      stopName: far.stopName, stop: LatLon(lat: stopA.lat + 0.01, lon: stopA.lon),
                                      departure: far.departure)
        let late = line("l", name: "Tram", departs: 20 * 60)
        XCTAssertTrue(RideDetection.matches([far, late], setOff: stopA, at: t0, here: nil, now: t0.addingTimeInterval(120)).isEmpty)
    }

    func testOffTheLineIsNotThatRide() {
        let a = line("a", name: "U3", departs: 0)
        let elsewhere = LatLon(lat: stopA.lat + 0.01, lon: stopA.lon + 0.03)
        XCTAssertTrue(RideDetection.matches([a], setOff: stopA, at: t0, here: elsewhere, now: t0.addingTimeInterval(200)).isEmpty)
    }

    func testSameTripOnlyOnceAndWalkingLegsNever() {
        let a = line("a", name: "U3", departs: 0)
        let walk = RideDetection.Candidate(tripId: "w", lineName: "", headsign: "", mode: "WALK", stopName: "", stop: stopA, departure: t0)
        let m = RideDetection.matches([a, a, walk], setOff: stopA, at: t0, here: nil, now: t0.addingTimeInterval(120))
        XCTAssertEqual(m.map(\.candidate.tripId), ["a"])
    }

    func testWithoutASetOffPointOnlyARideYouAreClearlyOnCounts() {
        let north = line("n", name: "U3", departs: 0)
        let south = line("s", name: "U6", north: false, departs: 0)
        let here = LatLon(lat: stopA.lat + 2 * 0.0054, lon: stopA.lon)
        let now = t0.addingTimeInterval(200)
        XCTAssertEqual(RideDetection.matches([north, south], setOff: nil, at: t0, here: here, now: now).map(\.candidate.tripId), ["n"])
        // Still at the stop: without knowing where you set off, nothing to go by.
        XCTAssertTrue(RideDetection.matches([north, south], setOff: nil, at: t0, here: stopA, now: now).isEmpty)
        XCTAssertTrue(RideDetection.matches([north], setOff: nil, at: t0, here: nil, now: now).isEmpty)
    }

    // MARK: When to ask

    func testSuggestsOnceAndNeverDuringATrip() throws {
        let m = try XCTUnwrap(RideDetection.match(line("a", name: "U3", departs: 0), setOff: stopA, at: t0, here: nil, now: t0.addingTimeInterval(100)))
        let now = t0.addingTimeInterval(100)
        XCTAssertTrue(RideDetection.shouldSuggest(m, lastTripId: nil, lastSuggested: nil, tripRunning: false, now: now))
        XCTAssertFalse(RideDetection.shouldSuggest(m, lastTripId: nil, lastSuggested: nil, tripRunning: true, now: now))
        XCTAssertFalse(RideDetection.shouldSuggest(m, lastTripId: "a", lastSuggested: nil, tripRunning: false, now: now))
        XCTAssertFalse(RideDetection.shouldSuggest(m, lastTripId: "b", lastSuggested: now.addingTimeInterval(-60), tripRunning: false, now: now))
        XCTAssertTrue(RideDetection.shouldSuggest(m, lastTripId: "b", lastSuggested: now.addingTimeInterval(-RideDetection.cooldown - 1), tripRunning: false, now: now))
    }

    func testOffByDefault() {
        let defaults = UserDefaults.standard
        let old = defaults.object(forKey: RideDetection.defaultsKey)
        defaults.removeObject(forKey: RideDetection.defaultsKey)
        XCTAssertFalse(RideDetection.isEnabled)
        if let old { defaults.set(old, forKey: RideDetection.defaultsKey) }
    }
}
