// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// On the wrong vehicle (#235) or past the stop (#236): synthetic GPS tracks laid onto a ride.
final class RideCheckTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna
    /// Metres per degree of latitude (the haversine radius of `LatLon.distance`).
    private let metresPerDegree = 6_371_000.0 * .pi / 180
    /// The ride: S0 … S5 due north along 16° E, 0.01° (about 1.1 km) apart, two minutes between stops.
    private let stopGap = 0.01
    private let minutesPerStop = 2

    private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: t0 + seconds) }

    private func place(_ n: Int) -> Place {
        let at = time(Double(n * minutesPerStop * 60))
        return Place(name: "S\(n)", stopId: "s\(n)", parentId: nil, lat: 48 + Double(n) * stopGap, lon: 16, tz: nil,
                     arrival: at, departure: at, scheduledArrival: at, scheduledDeparture: at,
                     track: nil, scheduledTrack: nil, cancelled: nil, alerts: nil)
    }

    private func ride(realTime: Bool = true, after: Bool = false) -> RideCheck.Ride {
        let path = (0...50).map { LatLon(lat: 48 + Double($0) * 0.001, lon: 16) }
        return RideCheck.Ride(stops: (0...5).map(place), path: path, realTime: realTime,
                              after: after ? [place(6), place(7)] : [])
    }

    /// How fast the planned vehicle goes (metres per second).
    private var vehicleSpeed: Double { stopGap * metresPerDegree / Double(minutesPerStop * 60) }

    /// Deterministic noise in -1…1 (a small linear congruential generator).
    private struct Noise {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53) * 2 - 1
        }
    }

    /// A fix every `every` seconds from `start` (seconds after t0): `north` metres along the line
    /// (and `east` beside it) as a function of the seconds since t0, jittered by up to ±`noise` metres.
    private func track(from start: Double, to end: Double, every: Double = 10, accuracy: Double = 20,
                       noise: Double = 0, seed: UInt64 = 7,
                       north: (Double) -> Double, east: (Double) -> Double = { _ in 0 }) -> [RideCheck.Fix] {
        var random = Noise(state: seed)
        return stride(from: start, through: end, by: every).map { s in
            let n = north(s) + noise * random.next(), e = east(s) + noise * random.next()
            let lat = 48 + n / metresPerDegree
            let lon = 16 + e / (metresPerDegree * cos(lat * .pi / 180))
            return RideCheck.Fix(at: time(s), point: LatLon(lat: lat, lon: lon), accuracy: accuracy)
        }
    }

    /// Exactly where the planned vehicle is.
    private func onVehicle(_ s: Double) -> Double { s * vehicleSpeed }

    // MARK: Wrong vehicle (#235)

    func testRidingThePlannedVehicleIsOnRide() {
        let fixes = track(from: 180, to: 420, north: onVehicle)
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(425)), .onRide)
    }

    func testGPSNoiseOfEightyMetresRaisesNoAlarm() {
        for seed in UInt64(1)...20 {
            let fixes = track(from: 180, to: 420, accuracy: 65, noise: 80, seed: seed, north: onVehicle)
            let verdict = RideCheck.verdict(fixes, ride: ride(), now: time(425))
            XCTAssertFalse(verdict.isMismatch, "seed \(seed): \(verdict)")
            XCTAssertEqual(verdict, .onRide, "seed \(seed)")
        }
    }

    func testGoingBackAlongTheLineIsTheWrongDirection() {
        // Boarded at S3 in the other direction: 4.4 km into the line and going back towards S0.
        let fixes = track(from: 360, to: 540, north: { 4_400 - ($0 - 360) * 9 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(545)), .wrongDirection)
    }

    func testWrongDirectionWithNoiseStillFound() {
        let fixes = track(from: 360, to: 540, accuracy: 65, noise: 80, north: { 4_400 - ($0 - 360) * 9 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(545)), .wrongDirection)
    }

    func testMovingAwayFromTheLineIsOffRoute() {
        // Left the line at S1 eastwards on another line: 400 m off and further.
        let fixes = track(from: 300, to: 480, north: { _ in 1_112 }, east: { 400 + ($0 - 300) * 8 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(485)), .offRoute)
    }

    func testParallelLineCloseByIsNotAnAlarm() {
        // A tram one street over (120 m) running the same way: counted as the ride.
        let close = track(from: 180, to: 420, north: onVehicle, east: { _ in 120 })
        XCTAssertEqual(RideCheck.verdict(close, ride: ride(), now: time(425)), .onRide)
        // Two streets over (200 m): neither clearly on nor clearly off the line, so nothing is said.
        let between = track(from: 180, to: 420, accuracy: 30, north: onVehicle, east: { _ in 200 })
        XCTAssertEqual(RideCheck.verdict(between, ride: ride(), now: time(425)), .unsure)
    }

    func testFarAheadOfThePlannedRunIsAnotherVehicle() {
        // Same line, same way, but 1.6 km ahead of where the live times put the planned tram: an earlier one.
        let fixes = track(from: 120, to: 300, north: { 1_600 + self.onVehicle($0) })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(305)), .otherVehicle)
        // Without live times the planned position is only the timetable's: no such claim.
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(realTime: false), now: time(305)), .onRide)
    }

    func testOnTheLineBeforeThePlannedDepartureIsAnotherVehicle() {
        // Riding the line from S0 four minutes before the planned tram leaves there.
        let fixes = track(from: -300, to: -60, north: { 1_600 + ($0 + 300) * 9 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(-55)), .otherVehicle)
    }

    // MARK: Unreliable data

    func testStandingStillWithNoiseIsUnsure() {
        let fixes = track(from: 0, to: 240, accuracy: 80, noise: 80, north: { _ in 2_224 }, east: { _ in 350 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(245)), .unsure)
    }

    func testWalkingIsUnsure() {
        let fixes = track(from: 0, to: 240, north: { _ in 3_000 }, east: { 400 + $0 * 1.4 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(245)), .unsure)
    }

    func testNoRecentFixInATunnelIsUnsure() {
        // Clearly off the route, but the last fix is three minutes old.
        let fixes = track(from: 300, to: 480, north: { _ in 1_112 }, east: { 400 + ($0 - 300) * 8 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(660)), .unsure)
    }

    func testInaccurateFixesAreLeftOut() {
        // A cell-tower position (500 m) far off the line says nothing.
        let fixes = track(from: 300, to: 480, accuracy: 500, north: { _ in 1_112 }, east: { 900 + ($0 - 300) * 8 })
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(485)), .unsure)
    }

    func testTooFewFixesAfterAGapAreUnsure() {
        // Fixes before the tunnel are older than the window; only two came after it.
        let before = track(from: 0, to: 60, north: onVehicle)
        let after = track(from: 400, to: 410, north: { 400 + self.onVehicle($0) }, east: { _ in 500 })
        XCTAssertEqual(RideCheck.verdict(before + after, ride: ride(), now: time(412)), .unsure)
    }

    func testAJumpOutOfATunnelIsNoWrongDirection() {
        // Fixes resume after the tunnel further on: no going back, still the ride.
        let before = track(from: 200, to: 240, north: onVehicle)
        let after = track(from: 380, to: 420, north: onVehicle)
        XCTAssertEqual(RideCheck.verdict(before + after, ride: ride(), now: time(422)), .onRide)
    }

    // MARK: Past the stop (#236)

    /// Up to the exit (S5, 5.56 km) at the vehicle's pace, then on beyond it.
    private func throughExit(until end: Double, beyond: @escaping (Double) -> (north: Double, east: Double)) -> [RideCheck.Fix] {
        let exitAt = 600.0
        let up = track(from: 480, to: exitAt, north: onVehicle)
        let on = stride(from: exitAt + 10, through: end, by: 10).map { s -> RideCheck.Fix in
            let p = beyond(s - exitAt)
            let lat = 48 + (onVehicle(exitAt) + p.north) / metresPerDegree
            let lon = 16 + p.east / (metresPerDegree * cos(lat * .pi / 180))
            return RideCheck.Fix(at: time(s), point: LatLon(lat: lat, lon: lon), accuracy: 20)
        }
        return up + on
    }

    func testRidingOnePastTheExitIsFound() {
        // On beyond S5, past S6 (1.1 km further) and on towards S7.
        let fixes = throughExit(until: 760) { (north: $0 * 9, east: 0) }
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(after: true), now: time(762)), .pastExit(stops: 1))
    }

    func testRidingPastTheExitWithoutTheRestOfTheTrip() {
        let fixes = throughExit(until: 700) { (north: $0 * 9, east: 0) }
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(), now: time(702)), .pastExit(stops: 0))
    }

    func testPastTheExitWithNoise() {
        var random = Noise(state: 3)
        let fixes = throughExit(until: 700) { s in (north: s * 9 + 80 * random.next(), east: 80 * random.next()) }
        XCTAssertEqual(RideCheck.verdict(fixes, ride: ride(after: true), now: time(702)), .pastExit(stops: 0))
    }

    func testWalkingOffAtTheExitIsNotPastIt() {
        let fixes = throughExit(until: 900) { (north: $0 * 1.4, east: 0) }
        XCTAssertNotEqual(RideCheck.verdict(fixes, ride: ride(after: true), now: time(902)), .pastExit(stops: 0))
        XCTAssertFalse(RideCheck.verdict(fixes, ride: ride(after: true), now: time(902)).isMismatch)
    }

    func testDrivenAwayRoundACornerIsNotPastTheStop() {
        // Picked up by car at the exit, off to the east: not the vehicle's way on.
        let fixes = throughExit(until: 700) { (north: 0, east: $0 * 10) }
        XCTAssertNil(RideCheck.pastExit(RideCheck.usable(fixes, now: time(702)), ride: ride(after: true)))
        XCTAssertNil(RideCheck.pastExit(RideCheck.usable(fixes, now: time(702)), ride: ride()))
    }

    func testBeforeTheExitIsNotPastIt() {
        let fixes = track(from: 300, to: 540, north: onVehicle)
        XCTAssertNil(RideCheck.pastExit(RideCheck.usable(fixes, now: time(545)), ride: ride(after: true)))
    }

    // MARK: Holding, texts

    func testAMismatchMustHoldBeforeItIsTold() {
        var held = RideCheck.hold(nil, .offRoute, now: time(0))
        XCTAssertFalse(held.settled)
        held = RideCheck.hold(held.streak, .wrongDirection, now: time(10))
        XCTAssertFalse(held.settled, "still a mismatch, held 10 s")
        held = RideCheck.hold(held.streak, .wrongDirection, now: time(25))
        XCTAssertTrue(held.settled)
        XCTAssertEqual(held.streak.verdict, .wrongDirection)
        held = RideCheck.hold(held.streak, .onRide, now: time(30))
        XCTAssertFalse(held.settled, "back on the ride starts again")
        XCTAssertEqual(held.streak.since, time(30))
    }

    func testVerdictKinds() {
        XCTAssertTrue(RideCheck.Verdict.otherVehicle.isMismatch)
        XCTAssertFalse(RideCheck.Verdict.pastExit(stops: 1).isMismatch)
        XCTAssertFalse(RideCheck.Verdict.unsure.isMismatch)
        XCTAssertTrue(RideCheck.Verdict.pastExit(stops: 0).needsNotice)
        XCTAssertTrue(RideCheck.Verdict.wrongDirection.needsNotice)
        XCTAssertFalse(RideCheck.Verdict.onRide.needsNotice)
        XCTAssertEqual(RideCheck.Verdict.pastExit(stops: 2).kind, RideCheck.Verdict.pastExit(stops: 0).kind)
    }

    func testMessages() {
        XCTAssertEqual(RideCheck.message(.pastExit(stops: 1), lineName: "T1", exit: "S5", next: "S7"),
                       "You have passed S5. Next stop: S7.")
        XCTAssertEqual(RideCheck.message(.pastExit(stops: 0), lineName: "T1", exit: "S5", next: nil),
                       "You have passed S5, your stop.")
        XCTAssertTrue(RideCheck.message(.wrongDirection, lineName: "T1", exit: "S5", next: nil).contains("T1"))
        XCTAssertEqual(RideCheck.message(.onRide, lineName: "T1", exit: "S5", next: nil), "")
        XCTAssertEqual(RideCheck.title(.pastExit(stops: 0)), "Missed your stop?")
        XCTAssertEqual(RideCheck.title(.offRoute), "Wrong vehicle?")
    }

    // MARK: Which ride

    private func iso(_ minutes: Int) -> String { DateParsing.format(time(Double(minutes * 60))) }

    private func leg(_ mode: String, _ from: Int, _ to: Int, start: Int, end: Int, trip: String? = nil,
                     stops: [Int] = []) throws -> Leg {
        func stop(_ n: Int) -> String {
            "{\"name\":\"S\(n)\",\"stopId\":\"s\(n)\",\"lat\":\(48 + Double(n) * stopGap),\"lon\":16}"
        }
        let ride = mode == "WALK" ? "" : ",\"tripId\":\"\(trip ?? "\(mode)-\(from)")\""
        let middle = stops.isEmpty ? "" : ",\"intermediateStops\":[\(stops.map(stop).joined(separator: ","))]"
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data("""
        {"mode":"\(mode)","from":\(stop(from)),"to":\(stop(to)),"duration":\((end - start) * 60),
         "startTime":"\(iso(start))","endTime":"\(iso(end))","scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))",
         "realTime":false\(ride)\(middle),"legGeometry":{"points":"","precision":6,"length":0}}
        """.utf8))
    }

    func testActiveRideSwitchesWhenTheNextRideLeaves() throws {
        let legs = [try leg("WALK", 0, 1, start: 0, end: 5), try leg("TRAM", 1, 3, start: 5, end: 15),
                    try leg("WALK", 3, 3, start: 15, end: 18), try leg("BUS", 3, 6, start: 20, end: 35)]
        let it = Itinerary(id: "r", duration: 35 * 60, startTime: time(0), endTime: time(35 * 60), transfers: 1, legs: legs)
        XCTAssertNil(RideCheck.activeRide(it, at: time(0)), "walking to the first stop")
        XCTAssertEqual(RideCheck.activeRide(it, at: time(3 * 60)), 1, "three minutes before the tram")
        XCTAssertEqual(RideCheck.activeRide(it, at: time(17 * 60)), 1, "just after the tram arrived")
        XCTAssertEqual(RideCheck.activeRide(it, at: time(19 * 60 + 30)), 3, "the bus is about to leave")
        XCTAssertEqual(RideCheck.activeRide(it, at: time(44 * 60)), 3)
        XCTAssertNil(RideCheck.activeRide(it, at: time(50 * 60)), "trip over")
    }

    func testStopsAfterTheExitComeFromTheWholeTrip() throws {
        let ridden = try leg("TRAM", 1, 3, start: 5, end: 15, trip: "T", stops: [2])
        let whole = try leg("TRAM", 0, 6, start: 0, end: 30, trip: "T", stops: [1, 2, 3, 4, 5])
        XCTAssertEqual(RideCheck.stopsAfter(ridden, in: whole).map(\.name), ["S4", "S5", "S6"])
        XCTAssertNotEqual(RideCheck.key(ridden), RideCheck.key(whole))
        XCTAssertEqual(RideCheck.Ride(leg: ridden).stops.count, 3)
    }
}
