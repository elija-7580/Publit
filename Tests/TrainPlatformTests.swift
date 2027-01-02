// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Platforms and platform changes of trains in all of Germany (wish #436).
final class TrainPlatformTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_880_400)

    private func ride(_ stop: String, mode: String = "REGIONAL_RAIL", live: Bool = false, track: String? = nil) -> LiveRide {
        LiveRide(point: LatLon(lat: 50, lon: 9), stopId: stop, stopName: "", lines: ["RE10"], headsign: nil,
                 scheduled: t0.addingTimeInterval(600), mode: mode, tz: "Europe/Berlin", live: live,
                 noTrack: LiveRide.needsTrack(mode: mode, track: track))
    }

    private func place(track: String? = nil, planned: String? = nil) throws -> Place {
        var p = try JSONDecoder().decode(Place.self, from: Data(#"{"name":"A","lat":50,"lon":9}"#.utf8))
        p.track = track
        p.scheduledTrack = planned
        return p
    }

    private struct Fake: LiveSource {
        let name: String
        var fillsTracks = true
        let answer: LiveFix?
        let horizon: TimeInterval = 7200
        func covers(_ ride: LiveRide) -> Bool { true }
        func fix(for ride: LiveRide, now: Date) async throws -> LiveFix? { answer }
    }

    private actor Log {
        var fixes: [LiveFix] = []
        func add(_ f: LiveFix) { fixes.append(f) }
    }

    // MARK: Coverage

    func testTrainsInAllGermanyHaveASource() {
        func names(_ r: LiveRide) -> [String] { LiveOverlay.sources.filter { $0.asks(r, now: t0) }.map(\.name) }
        XCTAssertEqual(names(ride("de-DELFI_de:05315:11201", live: true)), ["VRR", "NVBW"])              // Köln
        XCTAssertEqual(names(ride("de-DELFI_de:09162:100", live: true)), ["Bahnland Bayern", "NVBW"])   // München
        XCTAssertEqual(names(ride("de-DELFI_de:08111:6115", live: true)), ["NVBW"])                     // Stuttgart
        XCTAssertEqual(names(ride("de-DELFI_de:14612:28", live: true)), ["VRR", "NVBW"])                // Dresden
        XCTAssertEqual(names(ride("de-DELFI_de:14612:28", live: true, track: "3")), [], "nothing to add")
    }

    func testServersOutsideTheirAreaAreAskedForTrainsOnly() {
        for mode in ["BUS", "TRAM", "SUBWAY", "FERRY"] {
            let r = ride("de-DELFI_de:14612:28", mode: mode)
            for source in [EFASource.bayern, .vrrTrains, .bw] { XCTAssertFalse(source.covers(r), "\(source.name) \(mode)") }
        }
        XCTAssertTrue(EFASource.bw.covers(ride("de-DELFI_de:14612:28", mode: "SUBURBAN")))
        XCTAssertFalse(EFASource.bw.covers(ride("at-Railway_at:42:3654")))
    }

    func testEachSourceIsCreditedOnce() {
        XCTAssertEqual(LiveOverlay.sourceNames.count, Set(LiveOverlay.sourceNames).count)
        XCTAssertTrue(LiveOverlay.sourceNames.contains("NVBW") && LiveOverlay.sourceNames.contains("Bahnland Bayern"))
    }

    // MARK: Same platform, two spellings

    func testSectionsAreNotAnotherPlatform() {
        XCTAssertTrue(TransitLabels.samePlatform("9", "9 D-G"))
        XCTAssertTrue(TransitLabels.samePlatform("9 D-G", "9 d-g"))
        XCTAssertFalse(TransitLabels.samePlatform("9 A-C", "9 D-G"))
        XCTAssertFalse(TransitLabels.samePlatform("9", "7 D-G"))
        XCTAssertFalse(TransitLabels.samePlatform("1", "1a"))
        XCTAssertFalse(TransitLabels.samePlatform("1", "1 Süd"))
    }

    func testFillingAPlatformShowsOnlyRealChanges() throws {
        var p = try place(planned: "9")
        LiveMerge.applyPlatform("9 D-G", planned: "9 D-G", to: &p, replacing: false)
        XCTAssertEqual(p.track, "9 D-G")
        XCTAssertNil(p.platformChange)

        p = try place(planned: "9")
        LiveMerge.applyPlatform("7", planned: "9 D-G", to: &p, replacing: false)
        XCTAssertEqual(p.platformChange, PlatformChange(scheduled: "9", now: "7"))

        p = try place(track: "9", planned: "9")
        LiveMerge.applyPlatform("9 D-G", planned: nil, to: &p, replacing: true)
        XCTAssertEqual(p.track, "9")
        XCTAssertNil(p.platformChange)
    }

    func testMovedPlatformCountsWithoutALiveTime() {
        XCTAssertTrue(LiveFix(track: "7", plannedTrack: "9", source: "x").trackMoved)
        XCTAssertFalse(LiveFix(track: "9", plannedTrack: "9 D-G", source: "x").trackMoved)
        XCTAssertFalse(LiveFix(track: "9", source: "x").trackMoved)
    }

    // MARK: Asking several sources

    func testPlatformComesFromALaterSource() async {
        let time = LiveFix(departure: t0.addingTimeInterval(660), source: "first")
        let log = Log()
        let sources: [any LiveSource] = [Fake(name: "first", answer: time), Fake(name: "none", answer: nil),
                                         Fake(name: "unasked", fillsTracks: false, answer: LiveFix(track: "1", source: "unasked")),
                                         Fake(name: "second", answer: LiveFix(departure: t0, track: "7", plannedTrack: "9", source: "second"))]
        let found = await LiveOverlay.fix(for: ride("de:14612:28"), now: t0, sources: sources) { await log.add($0) }
        XCTAssertEqual(found?.departure, time.departure, "the first source's time stays")
        XCTAssertEqual(found?.source, "first")
        XCTAssertEqual(found?.track, "7")
        XCTAssertEqual(found?.plannedTrack, "9")
        let early = await log.fixes
        XCTAssertEqual(early, [time], "the time does not wait for the platform")
    }

    func testCancelledTrainAndKnownPlatformNeedNoSecondSource() async {
        let second = Fake(name: "second", answer: LiveFix(track: "7", source: "second"))
        let cancelled = await LiveOverlay.fix(for: ride("de:14612:28"), now: t0,
                                              sources: [Fake(name: "first", answer: LiveFix(cancelled: true, source: "first")), second])
        XCTAssertNil(cancelled?.track)
        let known = await LiveOverlay.fix(for: ride("de:14612:28", track: "3"), now: t0,
                                          sources: [Fake(name: "first", answer: LiveFix(departure: t0, source: "first")), second])
        XCTAssertNil(known?.track)
    }

    @MainActor
    func testBoardAsksAgainForAMissingPlatform() async throws {
        let now = Date()
        let iso = DateParsing.format(now.addingTimeInterval(600))
        let json = """
        {"stopTimes":[{"place":{"name":"A","stopId":"de-DELFI_de:14612:28","lat":51.04,"lon":13.73,"tz":"Europe/Berlin",
          "departure":"\(iso)","scheduledDeparture":"\(iso)"},
          "mode":"REGIONAL_RAIL","realTime":false,"headsign":"B","tripId":"t","routeShortName":"RE10"}],"nextPageCursor":""}
        """
        let res = try TransitousClient().decoder.decode(StopTimesResponse.self, from: Data(json.utf8))
        let late = now.addingTimeInterval(720)
        var calls = 0
        var shown: [StopTimesResponse] = []
        await LiveOverlay.applyInStages(res, now: now, lookup: { rides, _, _ in
            calls += 1
            let fix = calls == 1 ? LiveFix(departure: late, source: "x") : LiveFix(departure: late, track: "7", source: "x")
            return (Dictionary(uniqueKeysWithValues: rides.map { ($0, fix) }), calls > 1)
        }, show: { shown.append($0) })
        XCTAssertEqual(calls, 2)
        XCTAssertNil(shown.first?.stopTimes.first?.place.track)
        XCTAssertEqual(shown.last?.stopTimes.first?.place.track, "7")
        XCTAssertEqual(shown.last?.stopTimes.first?.realTime, true)
    }

    // MARK: Train numbers

    func testTrainNumberFindsTheTrain() throws {
        XCTAssertEqual(LiveRide.lines(["RE", nil, ""], tripShortName: "RE 038524", mode: "REGIONAL_RAIL"), ["RE", "38524"])
        XCTAssertEqual(LiveRide.lines(["S1"], tripShortName: "101", mode: "SUBURBAN"), ["S1"], "could be a line")
        XCTAssertEqual(LiveRide.lines(["U1"], tripShortName: "12345", mode: "SUBWAY"), ["U1"])

        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data("""
        {"stopEvents":[{"departureTimePlanned":"2026-10-19T20:16:00Z",
          "location":{"properties":{"platformName":"7","plannedPlatformName":"9"}},
          "transportation":{"number":"R-Bahn RE10","properties":{"trainNumber":"38524"}}}]}
        """.utf8)) as? [String: Any])
        let d = try XCTUnwrap(EFASource.parseStopEvents(root).first)
        XCTAssertTrue(LiveMatch.sameLine(["RE", "38524"], d.lines))
        XCTAssertEqual(d.plannedTrack, "9")
    }
}
