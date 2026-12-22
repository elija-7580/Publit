// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import CoreLocation
import XCTest

/// UI audit: walks through every main screen and takes a screenshot of each, for a look at the whole
/// app against docs/design/README.md without a device. Run by ui-audit.yml, once per configuration:
/// `AUDIT_LANG` en (en_US, 12-hour clock "12:59 PM") or de (de_AT, long German words),
/// `AUDIT_DARK` 0 or 1. Nothing here asserts: a screen that is not reached is just missing from the
/// shots, so one slow server answer never hides the other screens.
final class UIAuditTests: XCTestCase {
    private static let watchdogSeconds: TimeInterval = 280
    private var watchdog: DispatchWorkItem?

    private var lang: String { ProcessInfo.processInfo.environment["AUDIT_LANG"] ?? "en" }
    private var dark: Bool { ProcessInfo.processInfo.environment["AUDIT_DARK"] == "1" }
    private var prefix: String { "\(lang)-\(dark ? "dark" : "light")" }
    private var de: Bool { lang == "de" }

    override func setUpWithError() throws {
        // Only the UI audit workflow sets AUDIT_LANG: in the normal test runs these walks are skipped
        // (no asserts, minutes each, and the watchdog would stop the runner).
        guard ProcessInfo.processInfo.environment["AUDIT_LANG"] != nil else {
            throw XCTSkip("UI audit only (set AUDIT_LANG)")
        }
        continueAfterFailure = true
        let name = self.name
        let item = DispatchWorkItem {
            print("WATCHDOG: \(name) still running - stopping the runner")
            fflush(stdout)
            abort()
        }
        watchdog = item
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.watchdogSeconds, execute: item)
    }

    override func tearDown() { watchdog?.cancel() }

    private func launch(_ env: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-tourDone", "YES",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", de ? "de_AT" : "en_US"]
        var env = env
        env["PUBLIT_UI_DARK"] = dark ? "1" : "0"
        app.launchEnvironment = env
        app.launch()
        allowLocation()
        return app
    }

    private func allowLocation() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow While Using App", "Beim Verwenden der App erlauben"] {
            let allow = springboard.buttons[label]
            if allow.waitForExistence(timeout: 3) { allow.tap(); return }
        }
    }

    private func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] {
            let dir = URL(fileURLWithPath: home).appendingPathComponent("publit-shots")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: dir.appendingPathComponent("\(prefix)-\(name).png"))
        }
    }

    /// Scrolls the content up by about half a screen, starting below a map at the top.
    private func scroll(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)))
        sleep(1)
    }

    private func back(_ app: XCUIApplication) {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.exists, button.isHittable { button.tap(); sleep(1) }
    }

    private func tapIfThere(_ element: XCUIElement, wait: TimeInterval = 8) -> Bool {
        guard element.waitForExistence(timeout: wait) else { return false }
        if element.isHittable { element.tap() } else { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        return true
    }

    /// Nearby, a stop page, a ride from it, the station map.
    func testU1Nearby() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby"])
        sleep(10)
        snap("01-nearby")
        scroll(app)
        snap("01-nearby-2")
        scroll(app)
        snap("01-nearby-3")
        if tapIfThere(app.buttons["nearbyStation"].firstMatch) {
            sleep(7)
            snap("02-stop")
            scroll(app)
            snap("02-stop-2")
            if tapIfThere(app.descendants(matching: .any).matching(identifier: "departureRow").firstMatch) {
                sleep(6)
                snap("03-ride")
                scroll(app)
                snap("03-ride-2")
                back(app)
            }
            back(app)
        }
        app.terminate()
        let again = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby"])
        sleep(4)
        if tapIfThere(again.buttons[de ? "Haltestellenkarte" : "Station map"]) {
            sleep(8)
            snap("04-map")
            let field = again.searchFields.firstMatch
            if field.waitForExistence(timeout: 4) {
                field.tap()
                sleep(2)
                snap("04-map-search")
            }
        }
        again.terminate()
    }

    /// Plan with results, route options, a route.
    func testU2Plan() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        sleep(3)
        snap("05-plan-form")
        let row = app.descendants(matching: .any).matching(identifier: "routeRow").firstMatch
        if row.waitForExistence(timeout: 40) {
            sleep(3)
            snap("06-plan-results")
            scroll(app)
            snap("06-plan-results-2")
            scroll(app)
            snap("06-plan-results-3")
        }
        if tapIfThere(app.buttons["routeOptions"].firstMatch, wait: 3) || {
            app.swipeDown(); app.swipeDown(); sleep(1)
            return tapIfThere(app.buttons["routeOptions"].firstMatch, wait: 3)
        }() {
            sleep(2)
            snap("07-route-options")
            app.swipeUp()
            sleep(1)
            snap("07-route-options-2")
            _ = tapIfThere(app.buttons["routeOptionsDone"], wait: 2)
            sleep(1)
        }
        if row.exists {
            for _ in 0..<3 where !row.isHittable { scroll(app) }
            row.tap()
            sleep(5)
            snap("08-route")
            for i in 2...4 { scroll(app); snap("08-route-\(i)") }
        }
        app.terminate()
    }

    /// Settings: the start page and every category.
    func testU3Settings() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby"])
        sleep(3)
        guard tapIfThere(app.buttons[de ? "Einstellungen" : "Settings"]) else { return }
        sleep(2)
        snap("10-settings")
        scroll(app)
        snap("10-settings-2")
        let categories = ["general", "travel", "offline", "map", "stations", "search", "tickets", "notifications", "data", "diagnostics", "about"]
        for (i, c) in categories.enumerated() {
            let button = app.buttons["settings-\(c)"]
            guard button.waitForExistence(timeout: 3) else { continue }
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
            for _ in 0..<4 where !button.isHittable { app.swipeDown() }
            guard button.isHittable else { continue }
            button.tap()
            sleep(2)
            snap(String(format: "11-settings-%02d-\(c)", i))
            app.swipeUp()
            sleep(1)
            snap(String(format: "11-settings-%02d-\(c)-2", i))
            back(app)
        }
    }

    /// Tickets and Saved.
    func testU4TicketsSaved() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "tickets"])
        sleep(3)
        snap("12-tickets")
        scroll(app)
        snap("12-tickets-2")
        app.tab(3).tap()
        sleep(2)
        snap("13-saved")
        scroll(app)
        snap("13-saved-2")
        app.terminate()
        let passes = launch(["PUBLIT_UI_SAMPLE": "passes"])
        sleep(3)
        snap("14-passes")
        if tapIfThere(passes.buttons["passCard"].firstMatch, wait: 4) {
            sleep(2)
            snap("14-pass-detail")
        }
        passes.terminate()
    }

    /// The sample route and the live trip (panel down, overview, panel up).
    func testU5RouteAndLive() {
        var app = launch(["PUBLIT_UI_SAMPLE": "route"])
        sleep(6)
        snap("20-route")
        for i in 2...4 { scroll(app); snap("20-route-\(i)") }
        app.terminate()

        app = launch(["PUBLIT_UI_SAMPLE": "route-gap"])
        sleep(5)
        snap("21-route-gap")
        app.terminate()

        app = launch(["PUBLIT_UI_SAMPLE": "live"])
        sleep(9)
        snap("22-live")
        if tapIfThere(app.buttons["liveOverviewToggle"], wait: 4) {
            sleep(4)
            snap("22-live-overview")
            app.buttons["liveOverviewToggle"].tap()
            sleep(2)
        }
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
        sleep(2)
        snap("22-live-up")
        for i in 2...4 { app.swipeUp(); sleep(1); snap("22-live-up-\(i)") }
        app.terminate()
    }

    /// The smaller sample screens: departure board, alerts, fares, one leg, widgets.
    func testU6Samples() {
        for kind in ["board", "alerts", "fare", "leg", "widget"] {
            let app = launch(["PUBLIT_UI_SAMPLE": kind])
            sleep(3)
            snap("30-\(kind)")
            app.swipeUp()
            sleep(1)
            snap("30-\(kind)-2")
            app.terminate()
        }
    }
}
