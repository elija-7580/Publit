// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// #308: a stretch by bike or by car said "Walk to …" under its bicycle or car symbol, in the steps of
/// the live trip, in the spoken cue and in the Live Activity. The sentence now follows the mode.
final class StreetMoveTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna
    private let tz = "Europe/Vienna"

    private func time(_ minutes: Int) -> Date { Date(timeIntervalSince1970: t0 + Double(minutes) * 60) }

    private func leg(_ mode: String, _ from: String, _ to: String, start: Int, end: Int, formFactor: String? = nil) throws -> Leg {
        func iso(_ m: Int) -> String { DateParsing.format(time(m)) }
        func place(_ name: String) -> String {
            "{\"name\":\"\(name)\",\"stopId\":\"\(name)\",\"lat\":48.1,\"lon\":11.5,\"tz\":\"\(tz)\"}"
        }
        let rental = formFactor.map { ",\"rental\":{\"formFactor\":\"\($0)\"}" } ?? ""
        let json = """
        {"mode":"\(mode)","from":\(place(from)),"to":\(place(to)),
         "duration":\((end - start) * 60),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":false,
         "tripId":"\(mode)-\(from)-\(start)","legGeometry":{"points":"","precision":6,"length":0}\(rental)}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func route(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: "r", duration: Int(legs[legs.count - 1].endTime.timeIntervalSince(legs[0].startTime)),
                  startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                  transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
    }

    func testTheSentenceFollowsTheMode() {
        XCTAssertEqual(ModeStyle.goTo("Akkrum", mode: "WALK"), L10n.f("Walk to %@", "Akkrum"))
        XCTAssertEqual(ModeStyle.goTo("Akkrum", mode: "BIKE"), L10n.f("Cycle to %@", "Akkrum"))
        XCTAssertEqual(ModeStyle.goTo("Akkrum", mode: "CAR"), L10n.f("Drive to %@", "Akkrum"))
        XCTAssertEqual(ModeStyle.goTo("Akkrum", mode: "CAR_PARKING"), L10n.f("Drive to %@", "Akkrum"))
        for mode in ["BIKE", "CAR", "CAR_PARKING", "RENTAL"] {
            XCTAssertFalse(ModeStyle.goTo("Akkrum", mode: mode).contains("Walk"), mode)
        }
    }

    func testAHiredVehicleCountsAsWhatItIs() {
        XCTAssertEqual(ModeStyle.streetMove("RENTAL", rental: .bicycle), .cycle)
        XCTAssertEqual(ModeStyle.streetMove("RENTAL", rental: .cargoBicycle), .cycle)
        XCTAssertEqual(ModeStyle.streetMove("RENTAL", rental: .car), .drive)
        XCTAssertEqual(ModeStyle.streetMove("RENTAL", rental: .scooterStanding), .ride)
        XCTAssertEqual(ModeStyle.streetMove("RENTAL", rental: .moped), .ride)
        XCTAssertEqual(ModeStyle.streetMove("RENTAL"), .ride)
        XCTAssertEqual(ModeStyle.goTo("Dock", mode: "RENTAL", rental: .scooterStanding), L10n.f("Ride to %@", "Dock"))
        XCTAssertEqual(ModeStyle.streetSymbol("RENTAL", rental: .scooterStanding), "scooter")
        XCTAssertEqual(ModeStyle.streetSymbol("BIKE"), "bicycle")
        XCTAssertEqual(ModeStyle.streetSymbol("WALK"), "figure.walk")
    }

    func testAStretchWithItsDuration() {
        XCTAssertEqual(ModeStyle.streetText("WALK", duration: "5 min"), L10n.f("Walk %@", "5 min"))
        XCTAssertEqual(ModeStyle.streetText("BIKE", duration: "12 min"), "\(L10n.t("Bike")) 12 min")
        XCTAssertEqual(ModeStyle.streetText("CAR", duration: "4 min"), "\(L10n.t("Car")) 4 min")
        XCTAssertEqual(ModeStyle.streetText("RENTAL", rental: .scooterSeated, duration: "6 min"), "\(L10n.t("E-scooter")) 6 min")
    }

    /// The headline of the Live Activity and of the notifications while cycling to the station.
    func testTheTripStatusNamesTheBikeAndTheCar() throws {
        let bike = route([try leg("BIKE", "Home", "Akkrum", start: 0, end: 12),
                          try leg("REGIONAL_RAIL", "Akkrum", "Leeuwarden", start: 14, end: 34)])
        XCTAssertEqual(TripStatus.at(time(3), bike).headline, L10n.f("Cycle to %@", "Akkrum"))

        // Park & Ride: the drive, then the steps to the platform.
        let car = route([try leg("CAR", "Home", "P+R", start: 0, end: 10),
                         try leg("WALK", "P+R", "Akkrum", start: 10, end: 13),
                         try leg("REGIONAL_RAIL", "Akkrum", "Leeuwarden", start: 15, end: 35)])
        XCTAssertEqual(TripStatus.at(time(3), car).headline, L10n.f("Drive to %@", "Akkrum"))
        XCTAssertEqual(TripStatus.at(time(11), car).headline, L10n.f("Walk to %@", "Akkrum"))

        // The last stretch by car, after the train.
        let home = route([try leg("REGIONAL_RAIL", "Leeuwarden", "Akkrum", start: 0, end: 20),
                          try leg("CAR", "Akkrum", "Home", start: 22, end: 30)])
        XCTAssertEqual(TripStatus.at(time(25), home).headline, L10n.f("Drive to %@", "Home"))

        // A walk still says so.
        let walk = route([try leg("WALK", "Home", "Akkrum", start: 0, end: 6),
                          try leg("REGIONAL_RAIL", "Akkrum", "Leeuwarden", start: 8, end: 28)])
        XCTAssertEqual(TripStatus.at(time(3), walk).headline, L10n.f("Walk to %@", "Akkrum"))
    }

    /// A route without a ride, before leaving: the vehicle and the time, not "Walk 40 min" for a bike ride.
    func testARouteWithoutARideNamesItsVehicle() throws {
        let bike = route([try leg("BIKE", "Home", "Office", start: 10, end: 50)])
        XCTAssertEqual(TripStatus.at(time(0), bike).detail, "\(L10n.t("Bike")) \(Fmt.duration(seconds: 40 * 60))")
        let walk = route([try leg("WALK", "Home", "Office", start: 10, end: 30)])
        XCTAssertEqual(TripStatus.at(time(0), walk).detail, L10n.f("Walk %@", Fmt.duration(seconds: 20 * 60)))
    }

    /// The cue that the live trip shows and reads out for the stage.
    func testTheCueOfTheStageNamesTheBike() throws {
        let it = route([try leg("BIKE", "Home", "Akkrum", start: 0, end: 12),
                        try leg("REGIONAL_RAIL", "Akkrum", "Leeuwarden", start: 14, end: 34)])
        let step = try XCTUnwrap(TripGuide.steps(it).first)
        XCTAssertEqual(step.kind, .walk)
        let cue = try XCTUnwrap(GuideCues.current(step, it, at: time(3), walk: nil, position: nil, progress: nil))
        XCTAssertEqual(cue.text, L10n.f("Cycle to %@", "Akkrum"))
    }

    /// The boarding fact read out in the route list.
    func testTheWayToTheFirstRideIsTheLongestStretch() throws {
        let car = route([try leg("CAR", "Home", "P+R", start: 0, end: 10),
                         try leg("WALK", "P+R", "Akkrum", start: 10, end: 13),
                         try leg("REGIONAL_RAIL", "Akkrum", "Leeuwarden", start: 15, end: 35)])
        XCTAssertEqual(RideDeparture.accessLeg(before: car)?.mode, "CAR")
        let spoken = try XCTUnwrap(RideDeparture.boardingSpoken(car))
        XCTAssertTrue(spoken.hasPrefix(L10n.f("Drive to %@", "Akkrum")), spoken)
        XCTAssertNil(RideDeparture.accessLeg(before: route([try leg("BUS", "A", "B", start: 0, end: 10)])))
    }

    /// All three new sentences are in the catalog (every language is checked by LocalizationTests).
    func testTheSentencesAreInTheCatalog() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Sources/Shared/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        for key in ["Cycle to %@", "Drive to %@", "Ride to %@"] { XCTAssertNotNil(strings[key], key) }
    }
}
