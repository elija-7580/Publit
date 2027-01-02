// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "Your train is N min late" (#509): when to tell, when to stay quiet, when to take it back.
/// The same cases as Android `DelayWatchTest`.
final class DelayWatchTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_900_000)
    private func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }

    private func ride(_ line: String = "U3", trip: String = "t1", from: String = "a", to: String = "b", dep: Double = 30, arr: Double = 50,
                      late: Double = 0, lateArr: Double? = nil, live: Bool = true, cancelled: Bool = false,
                      track: String? = nil, headsign: String = "Barmbek") throws -> Leg {
        func iso(_ m: Double) -> String { DateParsing.format(at(m)) }
        let platform = track.map { ",\"track\":\"\($0)\"" } ?? ""
        let json = """
        {"mode":"SUBWAY","from":{"name":"\(from)","stopId":"\(from)","lat":53.5,"lon":10.0\(platform)},
         "to":{"name":"\(to)","stopId":"\(to)","lat":53.6,"lon":10.1},"duration":\(Int((arr - dep) * 60)),
         "startTime":"\(iso(dep + late))","endTime":"\(iso(arr + (lateArr ?? late)))",
         "scheduledStartTime":"\(iso(dep))","scheduledEndTime":"\(iso(arr))","realTime":\(live),"routeShortName":"\(line)",
         "headsign":"\(headsign)","tripId":"\(trip)","cancelled":\(cancelled),"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func trip(_ legs: Leg...) -> Itinerary {
        Itinerary(id: "it", duration: 0, startTime: legs.first!.startTime, endTime: legs.last!.endTime, transfers: legs.count - 1, legs: legs)
    }

    private func decide(_ it: Itinerary, id: String = "x", threshold: Int = 5, memory: DelayWatch.Memory = [:],
                        taken: Set<Int> = [], throughRuns: Set<Int> = [], now: Double = 0) -> DelayWatch.Outcome {
        DelayWatch.decide(tripId: id, itinerary: it, threshold: threshold, memory: memory, taken: taken, throughRuns: throughRuns, now: at(now))
    }

    private func alerts(_ o: DelayWatch.Outcome) -> [Int] {
        o.actions.compactMap { if case .alert(_, let n) = $0 { return n.minutes } else { return nil } }
    }
    private func updates(_ o: DelayWatch.Outcome) -> [Int] {
        o.actions.compactMap { if case .update(_, let n) = $0 { return n.minutes } else { return nil } }
    }
    private func removals(_ o: DelayWatch.Outcome) -> [String] {
        o.actions.compactMap { if case .remove(let key) = $0 { return key } else { return nil } }
    }

    func testTellsFromTheThresholdOn() throws {
        XCTAssertEqual(alerts(decide(trip(try ride(late: 4)))), [])
        XCTAssertEqual(alerts(decide(trip(try ride(late: 5)))), [5])
        XCTAssertEqual(alerts(decide(trip(try ride(late: 5)), threshold: 10)), [])
    }

    func testTellsAgainOnlyWhenTheDelayGrowsByTheThreshold() throws {
        let first = decide(trip(try ride(late: 6)))
        XCTAssertEqual(alerts(first), [6])
        let same = decide(trip(try ride(late: 6)), memory: first.memory)
        XCTAssertTrue(same.actions.isEmpty)
        let bit = decide(trip(try ride(late: 10)), memory: same.memory)
        XCTAssertEqual(alerts(bit), [])
        XCTAssertEqual(updates(bit), [10], "the shown text follows without a sound")
        XCTAssertEqual(alerts(decide(trip(try ride(late: 11)), memory: bit.memory)), [11])
    }

    func testShrinkingDelayUpdatesThenRemoves() throws {
        let first = decide(trip(try ride(late: 10)))
        let less = decide(trip(try ride(late: 3)), memory: first.memory)
        XCTAssertEqual(alerts(less), [])
        XCTAssertEqual(updates(less), [3])
        let onTime = decide(trip(try ride(late: 0)), memory: less.memory)
        XCTAssertEqual(removals(onTime).count, 1)
        XCTAssertTrue(decide(trip(try ride(late: 0)), memory: onTime.memory).actions.isEmpty, "removed once")
        XCTAssertEqual(alerts(decide(trip(try ride(late: 7)), memory: onTime.memory)), [7], "late again is news again")
    }

    func testFlickeringAroundTheThresholdStaysQuiet() throws {
        let first = decide(trip(try ride(late: 5)))
        let four = decide(trip(try ride(late: 4)), memory: first.memory)
        XCTAssertEqual(alerts(decide(trip(try ride(late: 5)), memory: four.memory)), [])
    }

    func testCancelledRideIsNotLate() throws {
        XCTAssertTrue(decide(trip(try ride(late: 8, cancelled: true))).actions.isEmpty)
        let told = decide(trip(try ride(late: 8)))
        let gone = decide(trip(try ride(late: 8, cancelled: true)), memory: told.memory)
        XCTAssertEqual(removals(gone).count, 1)
        XCTAssertEqual(alerts(gone), [])
    }

    func testTimetableOnlyIsNeverTold() throws {
        XCTAssertTrue(decide(trip(try ride(late: 8, live: false))).actions.isEmpty)
        let told = decide(trip(try ride(late: 8)))
        let lost = decide(trip(try ride(live: false)), memory: told.memory)
        XCTAssertEqual(removals(lost).count, 1, "no live times any more: nothing to claim")
        XCTAssertEqual(alerts(decide(trip(try ride(late: 8)), memory: lost.memory)), [], "live times back: no second message")
    }

    func testBoardedRideTellsItsArrivalNotItsDeparture() throws {
        let caughtUp = trip(try ride(late: 8, lateArr: 1))
        XCTAssertTrue(decide(caughtUp, now: 40).actions.isEmpty)
        let riding = decide(trip(try ride(late: 0, lateArr: 7)), now: 40)
        XCTAssertEqual(alerts(riding), [7])
        guard case .alert(_, let n) = riding.actions.first else { return XCTFail("no alert") }
        XCTAssertEqual(n.kind, .arrival)
    }

    func testDepartureMessageBecomesTheArrivalOnBoardWithoutASecondSound() throws {
        let told = decide(trip(try ride(late: 6)))
        let riding = decide(trip(try ride(late: 6)), memory: told.memory, now: 40)
        XCTAssertEqual(alerts(riding), [])
        XCTAssertEqual(updates(riding), [6])
        XCTAssertEqual(alerts(decide(trip(try ride(late: 6, lateArr: 11)), memory: riding.memory, now: 40)), [11])
    }

    func testRideThatIsOverIsTakenBack() throws {
        let told = decide(trip(try ride(late: 6), try ride("S1", trip: "t2", from: "b", to: "c", dep: 70, arr: 90)))
        let after = decide(trip(try ride(late: 6), try ride("S1", trip: "t2", from: "b", to: "c", dep: 70, arr: 90)), memory: told.memory, now: 60)
        XCTAssertEqual(removals(after).count, 1)
        XCTAssertEqual(alerts(after), [])
    }

    func testEachRideHasItsOwnMessage() throws {
        let both = trip(try ride(late: 6), try ride("S1", trip: "t2", from: "b", to: "c", dep: 70, arr: 90, late: 9))
        XCTAssertEqual(alerts(decide(both)), [6, 9])
    }

    func testStayingSeatedIsNoSecondDeparture() throws {
        let through = trip(try ride(late: 6), try ride("U3", trip: "t2", from: "b", to: "c", dep: 50, arr: 70, late: 6))
        XCTAssertEqual(alerts(decide(through, throughRuns: [1])), [6])
        XCTAssertEqual(alerts(decide(trip(try ride(late: 0, lateArr: 6), try ride("U3", trip: "t2", from: "b", to: "c", dep: 50, arr: 70)),
                                     throughRuns: [1], now: 40)), [], "the arrival where nobody gets off")
    }

    func testTwoTripsAreKeptApart() throws {
        let it = trip(try ride(late: 6))
        let a = decide(it, id: "a")
        let b = decide(it, id: "b", memory: a.memory)
        XCTAssertEqual(alerts(b), [6])
        XCTAssertTrue(decide(it, id: "a", memory: b.memory).actions.isEmpty)
        let gone = DelayWatch.forget(except: ["b"], memory: b.memory)
        XCTAssertEqual(removals(gone).count, 1)
        XCTAssertEqual(DelayWatch.tripId(ofKey: removals(gone)[0]), "a")
        XCTAssertTrue(decide(it, id: "b", memory: gone.memory).actions.isEmpty)
    }

    func testOffIsSilentAndClearsWhatIsShown() throws {
        XCTAssertTrue(decide(trip(try ride(late: 30)), threshold: 0).actions.isEmpty)
        let told = decide(trip(try ride(late: 6)))
        XCTAssertEqual(removals(decide(trip(try ride(late: 6)), threshold: 0, memory: told.memory)).count, 1)
    }

    func testAnotherConnectionTakesTheOldMessageBack() throws {
        let told = decide(trip(try ride(late: 6)))
        let other = decide(trip(try ride("S1", trip: "t9", from: "q", to: "r", dep: 40, arr: 60)), memory: told.memory)
        XCTAssertEqual(removals(other).count, 1)
    }

    func testMoreImportantMessageReplacesIt() throws {
        let told = decide(trip(try ride(late: 6)))
        let taken = decide(trip(try ride(late: 7)), memory: told.memory, taken: [0])
        XCTAssertEqual(removals(taken).count, 1)
        XCTAssertEqual(alerts(taken), [])
        XCTAssertEqual(alerts(decide(trip(try ride(late: 8)), memory: taken.memory)), [], "already told by the other one")
        XCTAssertEqual(alerts(decide(trip(try ride(late: 12)), memory: taken.memory)), [12])
        XCTAssertEqual(alerts(decide(trip(try ride(late: 8)), taken: [0])), [])
    }

    func testChangeWarningRerouteAndCommuteTakeTheirRides() throws {
        let feeder = try ride(late: 12), next = try ride("S1", trip: "t2", from: "b", to: "c", dep: 55, arr: 75)
        let it = trip(feeder, next)
        let change = SmartRouting.Change(stopName: "b", incoming: feeder, outgoing: next, outgoingIndex: 1, walkSeconds: 60, spareMinutes: -8, chance: 0.1)
        func taken(_ changes: [SmartRouting.Change] = [], alerts: Bool = false, offer: Reroute.Reason? = nil, commutes: [CommuteSnapshot] = [],
                   now: Double = 0) -> Set<Int> {
            DelayWatch.taken(it, changes: changes, changeAlerts: alerts, offer: offer, commutes: commutes, now: at(now))
        }
        XCTAssertEqual(taken([change], alerts: true), [0, 1])
        XCTAssertEqual(taken([change]), [], "change alerts off")
        XCTAssertEqual(taken([change], offer: .atRisk(stop: "b")), [0, 1])
        XCTAssertEqual(taken([change], offer: .atRisk(stop: "elsewhere")), [])
        XCTAssertEqual(taken(offer: .late(minutes: 12)), [0, 1])
        var commute = try XCTUnwrap(CommuteWatch.snapshot(it, target: at(80)))
        XCTAssertEqual(taken(commutes: [commute]), [], "nothing told yet")
        commute.toldDelay = 12
        XCTAssertEqual(taken(commutes: [commute]), [0])
        XCTAssertEqual(taken(commutes: [commute], now: 45), [], "on board the commute has nothing more to say")
    }

    func testWhichTripsAreWatchedAndWhenToLookNext() {
        func window(_ start: Double, _ end: Double, ended: Bool = false) -> DelayWatch.Window {
            DelayWatch.Window(id: "\(start)", start: at(start), end: at(end), endedByHand: ended)
        }
        XCTAssertFalse(window(61, 90).isDue(at(0)))
        XCTAssertTrue(window(60, 90).isDue(at(0)))
        XCTAssertTrue(window(-10, 20).isDue(at(0)))
        XCTAssertFalse(window(-10, 20, ended: true).isDue(at(0)), "ended by hand on the way")
        XCTAssertTrue(window(10, 20, ended: true).isDue(at(0)), "ended before it began: still a saved trip")
        XCTAssertFalse(window(-30, 0).isDue(at(0)))
        XCTAssertNil(DelayWatch.nextCheck([window(-30, -1)], last: nil, now: at(0)))
        XCTAssertEqual(DelayWatch.nextCheck([window(200, 230), window(90, 120)], last: nil, now: at(0)), at(30))
        XCTAssertEqual(DelayWatch.nextCheck([window(30, 60)], last: at(-5), now: at(0)), at(10), "every 15 minutes")
        XCTAssertEqual(DelayWatch.nextCheck([window(30, 60)], last: nil, now: at(0)), at(0))
        XCTAssertEqual(DelayWatch.due([window(50, 60), window(40, 60), window(30, 60), window(20, 60)], now: at(0)).map(\.id), ["20.0", "30.0", "40.0"])
    }

    func testTexts() throws {
        let leg = try ride(late: 6, track: "2")
        let out = decide(trip(leg))
        guard case .alert(_, let n) = out.actions.first else { return XCTFail("no alert") }
        XCTAssertEqual(DelayWatch.title(n, leg: leg), L10n.f("%@ is %lld min late", L10n.f("%@ to %@", "U3", "Barmbek"), 6))
        let body = DelayWatch.body(n, leg: leg)
        XCTAssertTrue(body.contains(Fmt.time(leg.startTime, tz: nil)) && body.contains(Fmt.time(leg.scheduledStartTime, tz: nil)) && body.contains("2"), body)
    }

    func testChoicesAndDefault() {
        XCTAssertEqual(DelayWatch.choices, [0, 3, 5, 10, 15])
        XCTAssertEqual(DelayWatch.threshold(stored: nil), 5)
        XCTAssertEqual(DelayWatch.threshold(stored: 0), 0)
        XCTAssertEqual(DelayWatch.threshold(stored: 7), 5, "a value that is no choice")
    }
}
