// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import UIKit
import XCTest

/// #471. F07 and F52 save a trip. Starting it from Nearby additionally changes
/// the selected tab, presents a full-screen cover and makes the live bar taller.
final class LiveBarLayoutTests: XCTestCase {
    private let app = XCUIApplication()
    private let device = ProcessInfo.processInfo.environment["LAYOUT_CASE"] ?? "device"
    private var live: XCUIElement { app.descendants(matching: .any)["liveTripBar"].firstMatch }
    private var window: XCUIElement { app.windows.firstMatch }

    override func setUpWithError() throws {
        try XCTSkipIf(device == "device", "Run the iPhone 15 Pro / iPad layout audit")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        addUIInterruptionMonitor(withDescription: "Location or notifications") { alert in
            for label in ["Allow While Using App", "Allow Once", "Allow", "Don’t Allow", "Don't Allow"] {
                if alert.buttons[label].exists { alert.buttons[label].tap(); return true }
            }
            return false
        }
    }

    override func tearDown() {
        guard device != "device" else { return }
        if testRun?.hasSucceeded == false, app.state == .runningForeground { capture("failed-\(name)") }
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(tab: String, size: UIContentSizeCategory) {
        app.launchEnvironment = ["PUBLIT_LAYOUT_471": "1", "PUBLIT_TAB": tab]
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-tourDone", "YES",
                               "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-offlineCardClosed", "at,de,it,sk", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-UIPreferredContentSizeCategoryName", size.rawValue]
        app.launch()
        XCTAssertTrue(window.waitForExistence(timeout: 20))
        // Let the interruption monitor answer the first location prompt before opening the picker.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
    }

    func testNearbyWorkThenPlan() {
        launch(tab: "nearby", size: .medium)
        XCTAssertTrue(app.navigationBars["Nearby"].waitForExistence(timeout: 10))
        XCTAssertFalse(live.exists)
        tap("whereToNow")
        tap("pick-work")
        let from = app.buttons["goNowFrom"].firstMatch
        XCTAssertTrue(from.waitForExistence(timeout: 10))
        openFirst("routeStrip", column: from.frame.midX)
        tap("startTrip")
        tap("minimizeTrip")
        // No tab tap here. The switch to Plan is part of the bug report.
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["liveTripBarEnd"].waitForExistence(timeout: 10))
        planToWork()
        checkActions("started", started: true)
        rotateAndResume("started", started: true)
    }

    func testLateLiveBarAX5() {
        launch(tab: "plan", size: .accessibilityExtraExtraExtraLarge)
        planToWork()
        XCTAssertFalse(live.exists)
        let start = app.buttons["startTrip"].firstMatch
        XCTAssertTrue(start.isHittable)
        let before = start.frame.maxY
        capture("ax5-no-bar")
        // Introduce the bar only after the destination has laid out, without
        // pushing a fresh screen or relying on a delay relative to app launch.
        tap("saveTrip")
        checkActions("ax5-late", started: false)
        XCTAssertLessThan(start.frame.maxY, before, "Start never moved when the bar arrived")
        XCTAssertGreaterThan(live.frame.height, 60, "Expected AX5 text, got \(live.frame)")
        rotateAndResume("ax5-late", started: false)
    }

    private func planToWork() {
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout: 10))
        let x = app.navigationBars["Plan"].frame.midX
        tap("endpoint-to")
        tap("pick-work")
        revealAndTap("searchRoutes", column: x)
        openFirst("routeRow", column: x)
    }

    private func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 12), "Missing \(id)")
        button.tap()
    }

    private func openFirst(_ id: String, column: CGFloat) {
        revealAndTap(id, column: column)
        XCTAssertTrue(app.buttons["startTrip"].firstMatch.waitForExistence(timeout: 12),
                      "The first \(id) did not open a new route")
    }

    /// The first row can be partly behind the floating bars. Tap its visible
    /// part, scroll inside the panel (not the iPad map) when necessary.
    private func revealAndTap(_ id: String, column: CGFloat) {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        let frame = window.frame
        let bottom = live.exists ? live.frame.minY - 24 : frame.maxY - 100
        let top = frame.minY + 120
        for attempt in 0..<8 {
            var down = false
            if element.waitForExistence(timeout: attempt == 0 ? 8 : 1), !element.frame.isEmpty {
                down = element.frame.midY < top
                let visible = element.frame.intersection(CGRect(x: frame.minX, y: top, width: frame.width, height: bottom - top))
                if visible.height >= 20 {
                    XCTAssertTrue(element.isEnabled, "\(id) disabled")
                    origin.withOffset(CGVector(dx: visible.midX - frame.minX, dy: visible.midY - frame.minY)).tap()
                    return
                }
            }
            let x = column - frame.minX
            origin.withOffset(CGVector(dx: x, dy: (bottom - frame.minY) * (down ? 0.45 : 0.88)))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: (bottom - frame.minY) * (down ? 0.82 : 0.51))))
        }
        XCTFail("Could not reach \(id)")
    }

    private func rotateAndResume(_ name: String, started: Bool) {
        let portrait = window.frame
        XCTAssertGreaterThan(portrait.height, portrait.width)
        XCUIDevice.shared.orientation = .landscapeLeft
        // The shipping iPhone app only supports portrait. On iPad we require a
        // real window resize, not just an orientation change on the device.
        if UIDevice.current.userInterfaceIdiom == .pad {
            let landscape = NSPredicate { _, _ in self.window.frame.width > self.window.frame.height }
            let changed = XCTNSPredicateExpectation(predicate: landscape, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed, "iPad did not rotate")
        }
        checkActions(name + "-rotate", started: started)
        XCUIDevice.shared.orientation = .portrait
        let restored = NSPredicate { _, _ in abs(self.window.frame.width - portrait.width) <= 1 }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: nil)], timeout: 10), .completed)
        XCUIDevice.shared.press(.home)
        let background = NSPredicate { _, _ in
            self.app.state == .runningBackground || self.app.state == .runningBackgroundSuspended
        }
        let hidden = XCTNSPredicateExpectation(predicate: background, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 10), .completed, "Did not enter background")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertEqual(window.frame.width, portrait.width, accuracy: 1)
        checkActions(name + "-resume", started: started)
    }

    private func checkActions(_ name: String, started: Bool) {
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        let accessory = app.buttons[started ? "liveTripBarEnd" : "liveTripBarStart"].firstMatch
        XCTAssertTrue(accessory.waitForExistence(timeout: 10))
        // liveTripBar identifies the inner button. Include the taller sibling
        // and the surface's vertical padding (LiveTripBar.bar).
        let surface = live.frame.union(accessory.frame).insetBy(dx: -12, dy: started ? -10 : -8)
        let tabs = app.tabBars.firstMatch
        let tab = tabs.exists ? tabs.frame : app.tab(1).frame
        let bounds = window.frame
        var report = "window=\(bounds) live=\(surface) tabs=\(tab)\n"
        let ids = ["saveTrip", "addToCalendar", "shareArrival", "leaveReminder", "startTrip"]
        let controls = ids.map { id -> (String, CGRect, Bool) in
            let key = app.buttons[id].firstMatch
            XCTAssertTrue(key.exists, "Missing \(id) on \(name)")
            let rect = key.frame
            let hit = key.isHittable
            report += "\(id)=\(rect) clearance=\(surface.minY - rect.maxY) hittable=\(hit)\n"
            return (id, rect, hit)
        }
        capture(name, report)
        XCTAssertFalse(surface.isEmpty)
        XCTAssertFalse(tab.isEmpty)
        XCTAssertFalse(surface.intersects(tab), "Live bar under tabs, \(report)")
        XCTAssertTrue(live.isHittable, "Live bar unreachable, \(report)")
        for (id, rect, hit) in controls {
            XCTAssertFalse(rect.isEmpty, "\(id) empty, \(report)")
            XCTAssertTrue(bounds.contains(rect), "\(id) clipped, \(report)")
            XCTAssertLessThanOrEqual(rect.maxY, surface.minY + 1, "\(id) under live bar, \(report)")
            XCTAssertFalse(rect.intersects(tab), "\(id) under tabs, \(report)")
            XCTAssertTrue(hit, "\(id) unreachable, \(report)")
        }
    }

    private func capture(_ state: String, _ metrics: String = "") {
        let filename = "\(device)-471-\(state)"
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = filename
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return }
        let dir = URL(fileURLWithPath: home).appendingPathComponent("publit-shots")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try shot.pngRepresentation.write(to: dir.appendingPathComponent(filename + ".png"))
            try (metrics.isEmpty ? app.debugDescription : metrics)
                .write(to: dir.appendingPathComponent(filename + ".txt"), atomically: true, encoding: .utf8)
        } catch { XCTFail("Cannot write \(filename): \(error)") }
    }
}
