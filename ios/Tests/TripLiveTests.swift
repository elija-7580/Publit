// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Wish #58: live times and platforms of the departure board in the trip view and on the map.
final class TripLiveTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // 2026-10-07 08:00 UTC

    private func date(_ m: Double) -> Date { Date(timeIntervalSince1970: t0 + m * 60) }
    private func iso(_ m: Double) -> String { DateParsing.format(date(m)) }

    /// A stop: scheduled minute, live minute (nil = same), reason, platforms.
    private func stop(_ name: String, _ id: String, at m: Double, live: Double? = nil, reason: String = "NO_RT_DATA",
                      track: String? = nil, scheduledTrack: String? = nil) -> String {
        let t = live ?? m
        let tracks = (track.map { ",\"track\":\"\($0)\"" } ?? "") + (scheduledTrack.map { ",\"scheduledTrack\":\"\($0)\"" } ?? "")
        return """
        {"name":"\(name)","stopId":"\(id)","lat":51.45,"lon":7.01,"tz":"Europe/Berlin",
         "arrival":"\(iso(t))","scheduledArrival":"\(iso(m))","departure":"\(iso(t))","scheduledDeparture":"\(iso(m))",
         "arrivalTimestampReason":"\(reason)","departureTimestampReason":"\(reason)"\(tracks)}
        """
    }

    private func leg(_ stops: [String], realTime: Bool = false, start: Double = 0, end: Double = 30) throws -> Leg {
        let json = """
        {"mode":"SUBURBAN","from":\(stops.first!),"to":\(stops.last!),
         "intermediateStops":[\(stops.dropFirst().dropLast().joined(separator: ","))],
         "duration":\(Int((end - start) * 60)),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":\(realTime),
         "routeShortName":"S1","tripId":"trip-1","legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func departure(_ name: String, _ id: String, at m: Double, live: Double?, track: String? = nil,
                           scheduledTrack: String? = nil, source: String? = nil) throws -> StopTime {
        let json = """
        {"place":\(stop(name, id, at: m, live: live, reason: live == nil ? "NO_RT_DATA" : "PREDICTED", track: track, scheduledTrack: scheduledTrack)),
         "mode":"SUBURBAN","realTime":\(live != nil),"headsign":"Dortmund Hbf","tripId":"trip-1","routeShortName":"S1"}
        """
        var st = try TransitousClient.makeDecoder().decode(StopTime.self, from: Data(json.utf8))
        st.liveSource = source
        return st
    }

    /// The S1 Düsseldorf → Dortmund as Transitous sent it on 6 Dec 2026: no live data at the first
    /// stop, so MOTIS says `realTime: false` for the whole trip, though later stops are live.
    func testTripIsLiveWhenAnyStopIs() throws {
        let l = try leg([stop("Düsseldorf Hbf", "d", at: 0),
                         stop("Duisburg Hbf", "du", at: 10, live: 5, reason: "PREDICTED"),
                         stop("Essen Hbf", "e", at: 20, live: 12, reason: "PROPAGATED", track: "4", scheduledTrack: "11"),
                         stop("Dortmund Hbf", "do", at: 30, live: 21, reason: "INCONSISTENT_RT")])
        XCTAssertFalse(l.realTime)
        XCTAssertTrue(TripLive.hasLive(l))
        let out = TripLive.merge(l, known: [])
        XCTAssertTrue(out.realTime)
        // The live platform stays (not the timetable's).
        XCTAssertEqual(out.allStops[2].track, "4")
        XCTAssertFalse(TripLive.isLive(out.allStops[3]))
    }

    func testTimetableOnlyTripStaysScheduled() throws {
        let l = try leg([stop("A", "a", at: 0), stop("B", "b", at: 10), stop("C", "c", at: 20)])
        XCTAssertFalse(TripLive.merge(l, known: []).realTime)
    }

    /// The board found a delay (extra source such as VRR's): the trip's stops from there on move,
    /// the platform with them; stops before it keep their times.
    func testKnownDepartureMovesTheRestOfTheTrip() throws {
        let l = try leg([stop("A", "a", at: 0), stop("Essen Hbf", "e", at: 10, track: "11", scheduledTrack: "11"),
                         stop("C", "c", at: 20), stop("D", "d", at: 30)])
        let st = try departure("Essen Hbf", "e", at: 10, live: 14, track: "4", scheduledTrack: "11", source: "VRR")
        let out = TripLive.merge(l, opened: st, memory: LiveTripMemory())
        XCTAssertTrue(out.realTime)
        XCTAssertEqual(out.liveSource, "VRR")
        XCTAssertEqual(out.allStops[0].departure, date(0))
        XCTAssertEqual(out.allStops[1].departure, date(14))
        XCTAssertEqual(out.allStops[1].track, "4")
        XCTAssertEqual(out.allStops[2].arrival, date(24))
        XCTAssertEqual(out.to.arrival, date(34))
        XCTAssertEqual(out.endTime, date(34))
        XCTAssertEqual(out.startTime, date(0))
    }

    /// Live times Transitous already has win; a stop with its own live time is not moved.
    func testOwnLiveTimesWin() throws {
        let l = try leg([stop("A", "a", at: 0), stop("B", "b", at: 10),
                         stop("C", "c", at: 20, live: 21, reason: "PREDICTED"), stop("D", "d", at: 30)])
        let st = try departure("B", "b", at: 10, live: 15, source: "VRR")
        let out = TripLive.merge(l, opened: st, memory: LiveTripMemory())
        XCTAssertEqual(out.allStops[1].departure, date(15))
        XCTAssertEqual(out.allStops[2].arrival, date(21))
        XCTAssertEqual(out.allStops[3].arrival, date(35))
    }

    /// An early departure moves only that stop; later ones are never made earlier.
    func testEarlyDepartureDoesNotPullLaterStopsForward() throws {
        let l = try leg([stop("A", "a", at: 0), stop("B", "b", at: 10), stop("C", "c", at: 20)])
        let out = TripLive.merge(l, opened: try departure("B", "b", at: 10, live: 9), memory: LiveTripMemory())
        XCTAssertEqual(out.allStops[1].departure, date(9))
        XCTAssertEqual(out.allStops[1].arrival, date(10))
        XCTAssertEqual(out.to.arrival, date(20))
    }

    /// A loop line passes the same stop twice: the timetable time picks the right one.
    func testLoopStopMatchedByTime() throws {
        let stops = [stop("Ring", "r", at: 0), stop("B", "b", at: 10), stop("Ring", "r", at: 20)]
        let k = TripLive.Known(stopId: "r", stopName: "Ring", scheduled: date(20), expected: date(23))
        let places = try leg(stops).allStops
        XCTAssertEqual(TripLive.index(of: k, in: places), 2)
        XCTAssertNil(TripLive.index(of: TripLive.Known(stopId: "r", stopName: "Ring", scheduled: date(45)), in: places))
    }

    /// A platform change alone (no live time) shows in the trip too.
    func testPlatformOnlyFromBoard() throws {
        let l = try leg([stop("A", "a", at: 0, track: "1", scheduledTrack: "1"), stop("B", "b", at: 10)])
        let st = try departure("A", "a", at: 0, live: nil, track: "2", scheduledTrack: "1")
        let out = TripLive.merge(l, opened: st, memory: LiveTripMemory())
        XCTAssertEqual(out.from.track, "2")
        XCTAssertEqual(out.from.departure, date(0))
        XCTAssertFalse(out.realTime)
    }

    /// The board's corrections are remembered by trip and reach a trip opened later (map vehicle).
    func testMemoryCarriesBoardFixToTrip() throws {
        let memory = LiveTripMemory()
        let st = try departure("B", "b", at: 10, live: 13, source: "VRR")
        let plain = try departure("B", "b", at: 10, live: nil)
        memory.note([st, plain], now: date(5))
        XCTAssertEqual(memory.known(for: "trip-1", now: date(6)).count, 1)
        XCTAssertEqual(memory.delays(now: date(6))["trip-1"]?.delay, 180)
        // Old fixes are forgotten.
        XCTAssertTrue(memory.known(for: "trip-1", now: date(60)).isEmpty)
        let l = try leg([stop("A", "a", at: 0), stop("B", "b", at: 10), stop("C", "c", at: 20)])
        let out = TripLive.merge(l, opened: nil, memory: memory)
        // `known(for:)` uses the real clock: nothing is that recent, so nothing moves.
        XCTAssertEqual(out.to.arrival, date(20))
        memory.note(TripLive.known(st)!, tripId: "trip-1")
        XCTAssertEqual(TripLive.merge(l, opened: nil, memory: memory).to.arrival, date(23))
    }

    /// The map moves a vehicle without live data from Transitous by the board's delay, from that stop on.
    func testMapShiftFromKnownDelay() throws {
        let k = TripLive.Known(stopId: "b", stopName: "B", scheduled: date(10), expected: date(14))
        func segment(_ dep: Double) throws -> TripSegment {
            let json = """
            {"trips":[{"tripId":"trip-1","displayName":"S1"}],"mode":"SUBURBAN","distance":1000,
             "from":{"name":"X","lat":51.45,"lon":7.01},"to":{"name":"Y","lat":51.46,"lon":7.02},
             "departure":"\(iso(dep))","arrival":"\(iso(dep + 2))","scheduledDeparture":"\(iso(dep))",
             "scheduledArrival":"\(iso(dep + 2))","realTime":false,"polyline":""}
            """
            return try TransitousClient.makeDecoder().decode(TripSegment.self, from: Data(json.utf8))
        }
        XCTAssertEqual(LiveMap.knownShift(try segment(10), k), 240)
        XCTAssertEqual(LiveMap.knownShift(try segment(20), k), 240)
        XCTAssertEqual(LiveMap.knownShift(try segment(5), k), 0)
        XCTAssertEqual(LiveMap.knownShift(try segment(20), nil), 0)
        XCTAssertEqual(LiveMap.knownShift(try segment(20), TripLive.Known(stopName: "B", scheduled: date(10), expected: date(8))), 0)
    }
}
