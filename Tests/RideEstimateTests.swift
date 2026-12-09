// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Position underground without GPS (#237): stops counted with stop-and-go motion, kept to the timetable.
final class RideEstimateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// A metro line: stop k arrives at k*120 s, stands 30 s, departs at k*120+30 s.
    private func stops(_ n: Int = 6) -> [Place] {
        (0..<n).map { k in
            let arr = t0.addingTimeInterval(Double(k * 120)), dep = arr.addingTimeInterval(30)
            return Place(name: "S\(k)", stopId: "s\(k)", parentId: nil, lat: 48.1 + Double(k) * 0.005, lon: 11.5,
                         tz: nil, arrival: arr, departure: dep, scheduledArrival: arr, scheduledDeparture: dep,
                         scheduledTrack: nil)
        }
    }

    /// Samples every 5 s, following a list of (state, seconds) phases from `start`.
    private func samples(from start: Date, _ phases: [(MotionState, Int)]) -> [MotionSample] {
        var out: [MotionSample] = []
        var t = start
        for (state, seconds) in phases {
            for _ in 0..<(seconds / 5) {
                out.append(MotionSample(time: t, state: state))
                t = t.addingTimeInterval(5)
            }
        }
        return out
    }

    // MARK: Classifier

    func testClassifierUsesVibrationAndActivity() {
        XCTAssertEqual(MotionClassifier.state(automotive: nil, stationary: nil, vibration: 0.06), .moving)
        XCTAssertEqual(MotionClassifier.state(automotive: nil, stationary: nil, vibration: 0.005), .stationary)
        XCTAssertEqual(MotionClassifier.state(automotive: nil, stationary: nil, vibration: 0.018), .unknown)
        XCTAssertEqual(MotionClassifier.state(automotive: true, stationary: false, vibration: 0.018), .moving)
        XCTAssertEqual(MotionClassifier.state(automotive: false, stationary: true, vibration: 0.018), .stationary)
        // A shaking phone is not "stationary" even when the coprocessor still says so.
        XCTAssertEqual(MotionClassifier.state(automotive: false, stationary: true, vibration: 0.08), .moving)
        XCTAssertEqual(MotionClassifier.state(automotive: nil, stationary: nil, vibration: nil), .unknown)
    }

    func testVibrationIsRootMeanSquare() throws {
        XCTAssertNil(MotionClassifier.vibration([]))
        XCTAssertEqual(try XCTUnwrap(MotionClassifier.vibration([0.03, -0.04])), (0.0025 / 2).squareRoot(), accuracy: 1e-9)
    }

    // MARK: Stop-and-go

    func testDwellsNeedARunBeforeAndAStandLongEnough() {
        let s = samples(from: t0, [(.stationary, 30), (.moving, 90), (.stationary, 30), (.moving, 90), (.stationary, 5), (.moving, 60), (.stationary, 20)])
        let dwells = StopAndGo.dwells(s)
        // The first stand has no run before it; the 5 s one is too short; two stops remain.
        XCTAssertEqual(dwells.count, 2)
        XCTAssertNotNil(dwells[0].end)
        XCTAssertNil(dwells[1].end, "Still standing at the last one")
    }

    func testShortJoltIsNoRun() {
        let s = samples(from: t0, [(.stationary, 30), (.moving, 10), (.stationary, 30)])
        XCTAssertTrue(StopAndGo.dwells(s).isEmpty)
    }

    func testUnknownSamplesAreIgnoredAndOrderDoesNotMatter() {
        var s = samples(from: t0, [(.moving, 60), (.unknown, 20), (.moving, 20), (.stationary, 20)])
        s.reverse()
        XCTAssertEqual(StopAndGo.dwells(s).count, 1)
    }

    // MARK: Estimate

    func testGPSWinsAndIsConfirmed() {
        let r = RideEstimate.estimate(stops: stops(), now: t0.addingTimeInterval(200), realTime: true,
                                      gps: .atStop(index: 2), anchor: nil, samples: [])
        XCTAssertEqual(r, RideEstimate.Result(progress: .atStop(index: 2), basis: .gps))
        XCTAssertTrue(r.isConfirmed)
    }

    func testWithoutMotionFallsBackToTheTimetable() {
        let now = t0.addingTimeInterval(130)
        let live = RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: nil, samples: [])
        XCTAssertEqual(live.basis, .liveTimes)
        XCTAssertFalse(live.isConfirmed)
        let plan = RideEstimate.estimate(stops: stops(), now: now, realTime: false, gps: nil, anchor: nil, samples: [])
        XCTAssertEqual(plan.basis, .timetable)
        XCTAssertEqual(plan.progress, TripProgress.at(now, stops: stops()))
    }

    // MARK: Ahead of the times (an earlier U-Bahn, 02.12.2026)

    func testLeadAtAStopReachedEarly() {
        // At stop 3 (due at 360 s) at 200 s: 160 s ahead.
        XCTAssertEqual(RideEstimate.lead(.atStop(index: 3), at: t0.addingTimeInterval(200), stops: stops()), 160)
        // Half way from stop 1 (dep 150) to stop 2 (arr 240), due at 195 s, seen at 300 s: 105 s behind.
        XCTAssertEqual(RideEstimate.lead(.between(index: 1, fraction: 0.5), at: t0.addingTimeInterval(300), stops: stops()), -105)
        // Waiting at the first stop before the departure is not being ahead.
        XCTAssertEqual(RideEstimate.lead(.atStop(index: 0), at: t0.addingTimeInterval(-200), stops: stops()), 0)
    }

    func testWithoutGPSTheTimesGoOnFromTheLastFix() {
        // Last fix at stop 2 at 60 s (due at 240 s): the vehicle runs 180 s ahead.
        let anchor = RideEstimate.Anchor.from(.atStop(index: 2), at: t0.addingTimeInterval(60), stops: stops())
        XCTAssertEqual(anchor?.lead, 180)
        let now = t0.addingTimeInterval(130)
        let r = RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: anchor, samples: [])
        XCTAssertEqual(r.basis, .lastFix)
        XCTAssertEqual(r.progress, TripProgress.at(now.addingTimeInterval(180), stops: stops()))
        XCTAssertGreaterThan(r.progress.stopValue(count: 6), TripProgress.at(now, stops: stops()).stopValue(count: 6))
    }

    func testSmallOrOldOrHugeLeadsAreLeftOut() {
        let now = t0.addingTimeInterval(130)
        var a = RideEstimate.Anchor(stopIndex: 1, time: t0, atStop: true)
        a.lead = 20
        XCTAssertEqual(RideEstimate.usableLead(a, now: now), 0)
        a.lead = 600
        XCTAssertEqual(RideEstimate.usableLead(a, now: now), 0)
        a.lead = 120
        XCTAssertEqual(RideEstimate.usableLead(a, now: now), 120)
        XCTAssertEqual(RideEstimate.usableLead(a, now: t0.addingTimeInterval(RideEstimate.leadFor + 1)), 0)
    }

    func testRidingPutsTheVehicleOnYou() {
        let st = stops(), now = t0.addingTimeInterval(130), here = st[2].coordinate
        let p = VehiclePositionSource.riding(here, speed: 12, stops: st, path: [], at: now)
        XCTAssertEqual(p, .atStop(index: 2))
        XCTAssertEqual(VehiclePositionSource.estimate(riding: p, anchor: nil, stops: st, realTime: false, at: now).source, .yourLocation)
        // Standing on the platform is no ride: the times decide.
        XCTAssertNil(VehiclePositionSource.riding(here, speed: 0, stops: st, path: [], at: now))
        XCTAssertNil(VehiclePositionSource.riding(here, speed: nil, stops: st, path: [], at: now))
    }

    func testWithoutAFixTheVehicleGoesOnFromTheLastOne() {
        let st = stops(), now = t0.addingTimeInterval(200)
        let anchor = RideEstimate.Anchor.from(.atStop(index: 2), at: t0.addingTimeInterval(60), stops: st)
        let e = VehiclePositionSource.estimate(riding: nil, anchor: anchor, stops: st, realTime: false, at: now)
        XCTAssertEqual(e.source, .lastFix)
        XCTAssertEqual(e.progress, TripProgress.at(now.addingTimeInterval(180), stops: st))
        XCTAssertEqual(VehiclePositionSource.estimate(riding: nil, anchor: nil, stops: st, realTime: false, at: now).source, .timetable)
    }

    func testCountsStopsUndergroundFromTheLastFix() {
        // Last fix at stop 1 (t = 120 s). Then: stand, run, stop 2, run, stop 3 and standing there now.
        let anchor = RideEstimate.Anchor(stopIndex: 1, time: t0.addingTimeInterval(120), atStop: true)
        let s = samples(from: anchor.time, [(.stationary, 30), (.moving, 90), (.stationary, 30), (.moving, 90), (.stationary, 15)])
        let now = anchor.time.addingTimeInterval(255)
        let r = RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: anchor, samples: s)
        XCTAssertEqual(r.progress, .atStop(index: 3))
        XCTAssertEqual(r.basis, .motion)
        XCTAssertFalse(r.isConfirmed)
    }

    func testRunningBetweenStopsGivesAFractionByRunTime() {
        let anchor = RideEstimate.Anchor(stopIndex: 1, time: t0.addingTimeInterval(120), atStop: true)
        let s = samples(from: anchor.time, [(.stationary, 30), (.moving, 45)])
        let now = anchor.time.addingTimeInterval(75)
        let r = RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: anchor, samples: s)
        guard case .between(let i, let f) = r.progress else { return XCTFail("\(r.progress)") }
        XCTAssertEqual(i, 1)
        XCTAssertGreaterThan(f, 0.5)
        XCTAssertLessThanOrEqual(f, 0.95)
        XCTAssertEqual(r.basis, .motion)
    }

    func testLateTrainIsCountedNotTimed() {
        // The train is one stop behind the timetable (held at stop 1): the count says stop 2, the clock stop 3.
        let anchor = RideEstimate.Anchor(stopIndex: 1, time: t0.addingTimeInterval(120), atStop: true)
        let s = samples(from: anchor.time, [(.stationary, 150), (.moving, 90), (.stationary, 20)])
        let now = anchor.time.addingTimeInterval(260)
        let r = RideEstimate.estimate(stops: stops(), now: now, realTime: false, gps: nil, anchor: anchor, samples: s)
        XCTAssertEqual(r.progress, .atStop(index: 2))
        XCTAssertEqual(r.basis, .motion)
    }

    func testTooFarFromTheTimetableTrustsTheTimetable() {
        // Many extra stands at signals: five "stops" counted within two scheduled ones.
        let anchor = RideEstimate.Anchor(stopIndex: 0, time: t0, atStop: true)
        let phases: [(MotionState, Int)] = Array(repeating: [(MotionState.moving, 30), (MotionState.stationary, 10)], count: 5).flatMap { $0 }
        let s = samples(from: t0, phases)
        let now = t0.addingTimeInterval(200)
        let r = RideEstimate.estimate(stops: stops(10), now: now, realTime: true, gps: nil, anchor: anchor, samples: s)
        XCTAssertEqual(r.basis, .liveTimes)
    }

    func testStaleMotionFallsBackToTheTimetable() {
        let anchor = RideEstimate.Anchor(stopIndex: 1, time: t0.addingTimeInterval(120), atStop: true)
        let s = samples(from: anchor.time, [(.moving, 60)])
        let now = anchor.time.addingTimeInterval(60 + RideEstimate.staleMotion + 10)
        XCTAssertEqual(RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: anchor, samples: s).basis, .liveTimes)
    }

    func testCountNeverGoesPastTheLastStop() {
        let anchor = RideEstimate.Anchor(stopIndex: 4, time: t0.addingTimeInterval(480), atStop: true)
        let s = samples(from: anchor.time, [(.moving, 60), (.stationary, 20), (.moving, 60), (.stationary, 20)])
        let now = anchor.time.addingTimeInterval(160)
        let r = RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: anchor, samples: s)
        XCTAssertEqual(r.progress, .atStop(index: 5))
    }

    func testAnchorFromGPSProgress() {
        XCTAssertEqual(RideEstimate.Anchor.from(.between(index: 2, fraction: 0.4), at: t0, count: 6),
                       RideEstimate.Anchor(stopIndex: 2, time: t0, atStop: false))
        XCTAssertEqual(RideEstimate.Anchor.from(.atStop(index: 3), at: t0, count: 6)?.atStop, true)
        XCTAssertEqual(RideEstimate.Anchor.from(.finished, at: t0, count: 6)?.stopIndex, 5)
    }

    func testAnchorBetweenStopsCountsTheNextStand() {
        // Fix lost between stop 2 and 3 while moving: the next stand is stop 3.
        let anchor = RideEstimate.Anchor(stopIndex: 2, time: t0.addingTimeInterval(280), atStop: false)
        let s = samples(from: anchor.time, [(.moving, 30), (.stationary, 15)])
        let now = anchor.time.addingTimeInterval(45)
        XCTAssertEqual(RideEstimate.estimate(stops: stops(), now: now, realTime: true, gps: nil, anchor: anchor, samples: s).progress,
                       .atStop(index: 3))
    }

    func testGPSFreshness() {
        XCTAssertFalse(RideEstimate.gpsIsFresh(lastFix: nil, now: t0))
        XCTAssertTrue(RideEstimate.gpsIsFresh(lastFix: t0.addingTimeInterval(-30), now: t0))
        XCTAssertFalse(RideEstimate.gpsIsFresh(lastFix: t0.addingTimeInterval(-60), now: t0))
    }

    func testBasisLabelsSayEstimatedOrConfirmed() {
        XCTAssertEqual(RideEstimate.Basis.gps.mark, "Confirmed")
        for b in [RideEstimate.Basis.motion, .liveTimes, .timetable] { XCTAssertEqual(b.mark, "Estimated") }
        XCTAssertNotEqual(RideEstimate.Basis.motion.label, RideEstimate.Basis.liveTimes.label)
    }

    // MARK: Get-off alert from an estimate

    func testGetOffAlertFromEstimate() {
        XCTAssertTrue(GetOffWatch.isDueEstimated(.oneStopBefore, progress: .atStop(index: 4), stopCount: 6))
        XCTAssertFalse(GetOffWatch.isDueEstimated(.oneStopBefore, progress: .atStop(index: 3), stopCount: 6))
        XCTAssertTrue(GetOffWatch.isDueEstimated(.twoStopsBefore, progress: .between(index: 3, fraction: 0.1), stopCount: 6))
        XCTAssertFalse(GetOffWatch.isDueEstimated(.approaching, progress: .between(index: 4, fraction: 0.3), stopCount: 6))
        XCTAssertTrue(GetOffWatch.isDueEstimated(.approaching, progress: .between(index: 4, fraction: 0.6), stopCount: 6))
        XCTAssertTrue(GetOffWatch.isDueEstimated(.approaching, progress: .atStop(index: 5), stopCount: 6))
        XCTAssertFalse(GetOffWatch.isDueEstimated(.timeOnly, progress: .atStop(index: 5), stopCount: 6))
    }
}
