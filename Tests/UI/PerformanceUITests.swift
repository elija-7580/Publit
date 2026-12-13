// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest

/// Performance measurements for the main flows: cold launch, first departures, scrolling Nearby,
/// switching tabs, planning and opening a route, the station map and an open live trip.
/// Only runs when `PUBLIT_PERF` is set (on the command line: `TEST_RUNNER_PUBLIT_PERF=1
/// xcodebuild test -only-testing:PublitUITests/PerformanceUITests …`), so the normal CI run stays
/// as long as it is. Every result is also printed as one `PERF name value unit` line, which
/// `tools/perf/summary.sh` collects into a table. Uses the live API like the other UI tests, so
/// times that include a request vary with the network; compare medians of several runs.
final class PerformanceUITests: XCTestCase {
    private let timeout: TimeInterval = 45

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PUBLIT_PERF"] != nil, "performance run only (PUBLIT_PERF)")
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Location") { alert in
            for label in ["Allow While Using App", "Allow Once", "Allow"] where alert.buttons[label].exists {
                alert.buttons[label].tap(); return true
            }
            return false
        }
    }

    private func app(_ env: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = env
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        return app
    }

    private func report(_ name: String, _ value: Double, _ unit: String = "ms") {
        print(String(format: "PERF %@ %.0f %@", name, value, unit))
    }

    private func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        return s.isEmpty ? 0 : s[s.count / 2]
    }

    /// P01 Cold launch until the first frame (XCTest's own launch metric, 5 runs).
    func testP01ColdLaunch() {
        let app = app()
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
            app.terminate()
        }
    }

    /// P02 Launch until the Nearby departure board is on screen (launch + location + first request).
    func testP02LaunchToDepartures() {
        var times: [Double] = []
        for _ in 0..<5 {
            let app = app()
            let start = Date()
            app.launch()
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
            guard app.buttons["modeChip-all"].waitForExistence(timeout: timeout) else { XCTFail("no departures"); return }
            times.append(Date().timeIntervalSince(start) * 1000)
            app.terminate()
        }
        report("launch_to_departures_median", median(times))
        report("launch_to_departures_max", times.max() ?? 0)
    }

    /// P03 Scrolling the Nearby list: hitches, memory and CPU while flinging up and down.
    func testP03NearbyScroll() {
        let app = app()
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        XCTAssertTrue(app.buttons["modeChip-all"].waitForExistence(timeout: timeout))
        sleep(2)
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        options.invocationOptions = [.manuallyStop]
        let window = app.windows.firstMatch
        measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric, XCTMemoryMetric(application: app),
                          XCTCPUMetric(application: app)], options: options) {
            for _ in 0..<2 {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.01, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)),
                           withVelocity: .fast, thenHoldForDuration: 0)
            }
            for _ in 0..<2 {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                    .press(forDuration: 0.01, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)),
                           withVelocity: .fast, thenHoldForDuration: 0)
            }
            stopMeasuring()
        }
    }

    /// P04 Switching between all tabs: time until each tab's title is there, five rounds.
    func testP04TabSwitching() {
        let app = app()
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        XCTAssertTrue(app.navigationBars["Nearby"].waitForExistence(timeout: 10))
        let titles = ["Nearby", "Plan", "Tickets", "Saved"]
        var times: [Double] = []
        for _ in 0..<5 {
            for index in [1, 2, 3, 0] {
                let start = Date()
                app.tab(index).tap()
                guard app.navigationBars[titles[index]].waitForExistence(timeout: 10) else { continue }
                times.append(Date().timeIntervalSince(start) * 1000)
            }
        }
        report("tab_switch_median", median(times))
        report("tab_switch_max", times.max() ?? 0)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app)], options: options) {
            for index in [1, 2, 3, 0] { app.tab(index).tap(); _ = app.navigationBars[titles[index]].waitForExistence(timeout: 10) }
        }
    }

    /// P05 Plan: time until routes are listed, then until the route detail is open.
    func testP05PlanAndDetail() {
        var plan: [Double] = []
        var detail: [Double] = []
        for _ in 0..<3 {
            let app = app(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
            let start = Date()
            app.launch()
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
            let row = app.buttons.matching(identifier: "routeRow").firstMatch
            guard row.waitForExistence(timeout: timeout) else { XCTFail("no routes"); return }
            plan.append(Date().timeIntervalSince(start) * 1000)
            sleep(1)
            if row.isHittable {
                let open = Date()
                row.tap()
                if app.navigationBars["Route"].waitForExistence(timeout: 10) {
                    detail.append(Date().timeIntervalSince(open) * 1000)
                }
            }
            app.terminate()
        }
        report("launch_to_routes_median", median(plan))
        report("open_route_detail_median", median(detail))
    }

    /// P06 Station map: memory and CPU while it is on screen for 20 s (moving vehicles, your location).
    /// No gestures: XCTest waits for the map's endless animations to settle after each one (60 s each).
    func testP06StationMap() {
        let app = app()
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        let button = app.buttons["Station map"]
        XCTAssertTrue(button.waitForExistence(timeout: timeout))
        button.tap()
        XCTAssertTrue(app.navigationBars["Stations"].waitForExistence(timeout: 10))
        sleep(6)   // tiles, stops and the first vehicles
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTMemoryMetric(application: app), XCTCPUMetric(application: app)], options: options) {
            sleep(20)
        }
    }

    /// P07 A started trip on screen (demo route in Munich, first route, "Start trip"): CPU and memory while it
    /// sits there for 20 s, which is what the battery feels during a ride with the app open.
    func testP07LiveTripIdle() {
        let app = app(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
        let row = app.buttons.matching(identifier: "routeRow").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: timeout), "no routes")
        sleep(1)
        row.tap()
        let start = app.buttons["startTrip"]
        XCTAssertTrue(start.waitForExistence(timeout: 10), "no Start trip in the route")
        start.tap()
        sleep(5)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTCPUMetric(application: app), XCTMemoryMetric(application: app)], options: options) {
            sleep(20)
        }
    }
}
