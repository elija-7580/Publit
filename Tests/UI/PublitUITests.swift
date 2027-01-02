import CoreLocation
import XCTest

/// End-to-end flows against the live Transitous API. Each test saves a screenshot
/// (`$SIMULATOR_HOST_HOME/publit-shots/<name>.png` on CI) for the README and website.
final class PublitUITests: XCTestCase {
    private let timeout: TimeInterval = 45

    /// Started per test. CI has one 45-minute job for build and all UI tests; a single hanging
    /// test must not use it up, or no log at all is published. After this many seconds the runner
    /// stops, xcodebuild reports the test as crashed and continues with the next one.
    /// 150 s was too close: on a loaded runner the import and wide layout tests take 125 to 150 s
    /// without hanging, and the stopped runner counted as a failed run.
    private static let watchdogSeconds: TimeInterval = 240
    private var watchdog: DispatchWorkItem?
    private var startedAt = Date()

    override func setUp() {
        continueAfterFailure = false
        startedAt = Date()
        let name = self.name
        let item = DispatchWorkItem {
            print("WATCHDOG: \(name) still running after \(Int(Self.watchdogSeconds)) s - stopping the runner")
            fflush(stdout)
            abort()
        }
        watchdog = item
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.watchdogSeconds, execute: item)
        addUIInterruptionMonitor(withDescription: "Location") { alert in
            for label in ["Allow While Using App", "Allow Once", "Allow"] where alert.buttons[label].exists {
                alert.buttons[label].tap(); return true
            }
            return false
        }
    }

    /// Repeats each failure on its own line as a GitHub Actions annotation, so failing UI tests are
    /// visible on pull requests (which do not publish to the ci-results branch). xcodebuild prints
    /// the failure message as is, the runner's own stdout does not reach the job log.
    override func record(_ issue: XCTIssue) {
        var issue = issue
        let line = issue.sourceCodeContext.location?.lineNumber ?? 0
        let text = issue.compactDescription.replacingOccurrences(of: "\n", with: " ")
        issue.compactDescription = text + "\n::error file=Tests/UI/PublitUITests.swift,line=\(line)::\(name) \(text) (error: UI test)"
        super.record(issue)
    }

    override func tearDown() {
        watchdog?.cancel()
        // The screen at the moment of failure, published with the CI screenshots.
        if testRun?.hasSucceeded == false {
            let test = name.split(separator: " ").last.map { String($0.dropLast()) } ?? "test"
            snap("failed-\(test)")
        }
        print("TIMING: \(name) \(Int(Date().timeIntervalSince(startedAt))) s")
    }

    /// The offline card on Plan is closed for the countries the tests are in, as other tests expect the rows below it;
    /// `offlineCard` leaves it on (F54).
    private func launch(_ env: [String: String] = [:], defaults: [String: String] = [:], offlineCard: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = env
        let defaults = offlineCard ? defaults : defaults.merging(["offlineCardClosed": "at,de,it,sk"]) { own, _ in own }
        // Settings for this launch only (argument domain, not saved): "-key value".
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + defaults.sorted { $0.key < $1.key }.flatMap { ["-\($0.key)", $0.value] }
        app.launch()
        return app
    }

    /// Taps a search field and waits until it really has the keyboard before typing. On a busy
    /// runner the field can still be animating in; typing then fails with "Neither element nor any
    /// descendant has keyboard focus" (F03 on CI, November 2026).
    private func focus(_ field: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 {
            field.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 5),
               (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? true { return }
        }
        XCTFail("search field never got the keyboard")
    }

    /// Touch the top edge (no controls there) so a pending permission alert is handled,
    /// without tapping into the list like `app.tap()` (screen centre) does.
    private func nudge(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
    }

    /// Waits for an element in a lazy list, scrolling down when it is not there yet.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.waitForExistence(timeout: 4) {
                // Short drags: a full swipe can scroll a row past the top in one go.
                let window = app.windows.firstMatch
                for _ in 0..<10 where !element.isHittable {
                    let up = element.frame.minY > window.frame.midY
                    let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.7 : 0.35))
                    let to = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.45 : 0.6))
                    from.press(forDuration: 0.05, thenDragTo: to)
                }
                return element.isHittable
            }
            // Below the map at the top (a drag there moves the map) and above the live bar (a press opens the trip).
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        return element.exists
    }

    /// Scrolls until the element sits in the upper part of the list, clear of the tab bar and the
    /// live trip bar above it (a tap there would open the trip). Drags start high on the screen:
    /// maps sit lower in the list and would pan instead of scrolling it.
    private func bringUp(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let window = app.windows.firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        var drags = 0
        while Date() < deadline, drags < 16 {
            let height = window.frame.height
            var down = false
            if element.waitForExistence(timeout: 2) {
                let frame = element.frame
                if frame.minY > height * 0.12, frame.maxY < height * 0.7 { return element.isHittable }
                down = frame.maxY < height * 0.7
            }
            // Below the map at the top (a drag there moves the map, not the list).
            let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.5 : 0.68))
            let to = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.7 : 0.46))
            from.press(forDuration: 0.05, thenDragTo: to)
            drags += 1
        }
        return element.exists && element.isHittable
    }

    /// Taps the element's centre even when XCUITest reports a Menu in a list row as not hittable.
    private func tapCentre(_ element: XCUIElement) {
        if element.isHittable { element.tap() } else { element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
    }

    /// Taps a button that opens a sheet and waits for the sheet. A tap that lands while the list is
    /// still moving only stops the scrolling: on CI (2026-11-26, F13, twice at the same line) Plan
    /// was back at the top with "Route options" in plain view and no sheet. So the tap is repeated,
    /// but only while the button can still be hit (under an open sheet it cannot).
    private func openSheet(_ button: XCUIElement, sheet: XCUIElement) -> Bool {
        for _ in 0..<3 {
            guard button.waitForExistence(timeout: 5) else { return false }
            if button.isHittable { button.tap() }
            if sheet.waitForExistence(timeout: 5) { return true }
        }
        return false
    }

    /// Opens a route from the list in Plan and waits for its screen. Since build 111 the row
    /// "Earlier connections" sits above the routes, so on the CI iPhone the first route starts
    /// behind the tab bar. When it is not the recommended one, the pill "Recommended: …" floats
    /// there as well, and a tap on the row's centre lands on the pill or the tab bar: on CI
    /// (2026-11-27, F07, twice at the same line) Plan stayed at the top and no route opened. So
    /// the row is first brought up clear of the bars, and the tap is repeated while the list is
    /// still in front (routes added after the live times can move the row under the tap).
    private func openRoute(_ row: XCUIElement, in app: XCUIApplication) -> Bool {
        let route = app.navigationBars["Route"]
        for _ in 0..<3 where !route.exists {
            guard bringUp(row, in: app) else { continue }
            row.tap()
            if route.waitForExistence(timeout: 10) { return true }
        }
        return route.exists
    }

    /// Screenshot plus the element tree, for a test that is about to fail on CI.
    private func dump(_ app: XCUIApplication, _ name: String) {
        snap(name)
        if let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] {
            let url = URL(fileURLWithPath: home).appendingPathComponent("publit-shots/\(name).txt")
            try? app.debugDescription.write(to: url, atomically: true, encoding: .utf8)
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
            try? shot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }

    /// F08 German localization: navigation, route planning and long Settings footers.
    func testF08GermanLayout() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999", "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
        app.launchEnvironment = ["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Planen"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Von")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Nach")).firstMatch.exists)
        sleep(3)
        snap("de-plan")
        app.buttons["Einstellungen"].tap()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        snap("de-settings")
        // Settings in categories (layout A): the app's line is on the About page.
        let about = app.buttons["settings-about"]
        for _ in 0..<4 where !about.isHittable { app.swipeUp() }
        about.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Öffentlicher Verkehr ohne Ablenkung.")).firstMatch.waitForExistence(timeout: 5))
        snap("de-settings-about")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 5))
        app.buttons["Fertig"].tap()
        app.tab(0).tap()
        XCTAssertTrue(app.navigationBars["In der Nähe"].waitForExistence(timeout: 5))
        snap("de-nearby")
        app.tab(3).tap()
        XCTAssertTrue(app.navigationBars["Gespeichert"].waitForExistence(timeout: 5))
        snap("de-saved")
    }

    private func sample(_ kind: String, dark: Bool = false, large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999", "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
        app.launchEnvironment = ["PUBLIT_UI_SAMPLE": kind, "PUBLIT_UI_DARK": dark ? "1" : "0", "PUBLIT_UI_LARGE": large ? "1" : "0"]
        app.launch()
        return app
    }

    func testF09TransitPresentationLightDarkAndAccessibility() {
        for (name, dark, large) in [("board-light", false, false), ("board-dark", true, false), ("board-large", false, true)] {
            let app = sample("board", dark: dark, large: large)
            XCTAssertTrue(app.navigationBars["Abfahrten"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.otherElements["departureRow"].firstMatch.exists || app.cells.firstMatch.exists)
            snap(name)
            if !large { app.swipeUp(); snap(name + "-edge-cases") }
            app.terminate()
        }
        let app = sample("leg")
        XCTAssertTrue(app.staticTexts["Einsteigen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Aussteigen"].exists)
        XCTAssertTrue(app.staticTexts["Nordfriedhof"].exists)
        snap("direction-versus-alighting")
        app.terminate()
        let widgets = sample("widget")
        XCTAssertTrue(widgets.navigationBars["Fahrt"].waitForExistence(timeout: 5))
        snap("widget-small-medium")
        widgets.terminate()
    }

    /// F21 Design screenshots of the real trip screens on a longer sample trip, light and dark:
    /// the route preview, the live trip with the panel down and pulled up.
    func testF21DesignScreens() {
        for dark in [false, true] {
            let suffix = dark ? "-dark" : ""
            var app = sample("route", dark: dark)
            allowLocation()
            sleep(6) // map tiles
            snap("design-route\(suffix)")
            app.swipeUp()
            sleep(1)
            snap("design-route-steps\(suffix)")
            app.terminate()

            app = sample("live", dark: dark)
            allowLocation()
            sleep(10) // map tiles
            snap("design-live\(suffix)")
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
            sleep(2)
            snap("design-live-up\(suffix)")
            app.swipeUp()
            sleep(1)
            snap("design-live-up-more\(suffix)")
            app.terminate()
        }
    }

    /// Ink & Dot 2.0 (experiment, Settings → Travel preferences): the live trip in each phase, the standard
    /// design as "before" and the experiment as "after" (light and dark). Split in three tests so none runs
    /// into the test time limit (one test with all shots was stopped after ten launches, 20.12.2026).
    func testF52DesignInkDot2() {
        inkDotPhase("live-board", lat: 48.1645, lon: 11.5881)
        inkDotPhase("live", lat: 48.1500, lon: 11.5803)
    }

    /// Ink & Dot 2.0: the change at Marienplatz and the missed U6, with "See alternatives".
    func testF53DesignInkDot2Problems() {
        inkDotPhase("live-change", lat: 48.1371, lon: 11.5757)
        inkDotPhase("live-missed", lat: 48.1617, lon: 11.5866)
    }

    /// Ink & Dot 2.0: English long texts, a large text size, and the change card in the route.
    func testF54DesignInkDot2Texts() {
        for (kind, lat, lon, lang, large) in [("live-change", 48.1371, 11.5757, "en", false), ("live-missed", 48.1617, 11.5866, "en", false),
                                              ("live-change", 48.1371, 11.5757, "de", true)] {
            XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: lat, longitude: lon))
            let app = inkDotLaunch(kind, v2: true, lang: lang, large: large)
            snap("inkdot-\(kind)-after-\(lang)\(large ? "-large" : "")")
            app.terminate()
        }
        for v2 in [false, true] {
            let app = inkDotLaunch("route", v2: v2)
            for page in 1...2 {
                app.swipeUp()
                sleep(1)
                snap("inkdot-route-steps\(page)-\(v2 ? "after" : "before")")
            }
            app.terminate()
        }
    }

    private func inkDotLaunch(_ kind: String, v2: Bool, dark: Bool = false, lang: String = "de", large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-inkDot2", v2 ? "YES" : "NO",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "de" ? "de_AT" : "en_GB"]
        app.launchEnvironment = ["PUBLIT_UI_SAMPLE": kind, "PUBLIT_UI_DARK": dark ? "1" : "0", "PUBLIT_UI_LARGE": large ? "1" : "0"]
        app.launch()
        allowLocation()
        sleep(6) // map tiles
        return app
    }

    /// One phase: standard (before), experiment light and dark (after), standing where the phase happens.
    private func inkDotPhase(_ kind: String, lat: Double, lon: Double) {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: lat, longitude: lon))
        for (v2, dark) in [(false, false), (true, false), (true, true)] {
            let app = inkDotLaunch(kind, v2: v2, dark: dark)
            snap("inkdot-\(kind)-\(v2 ? "after" : "before")\(dark ? "-dark" : "")")
            if v2, !dark, kind == "live-missed" {
                var action = app.buttons["phaseWarningAction"].firstMatch
                if !action.waitForExistence(timeout: 3) { action = app.buttons["Alternativen ansehen"].firstMatch }
                XCTAssertTrue(action.waitForExistence(timeout: 5), "the missed U6 shows on the tile with its way out")
                if action.exists {
                    action.tap()
                    sleep(5) // the search for connections from here
                    snap("inkdot-live-missed-alternatives")
                }
            }
            app.terminate()
        }
    }

    /// The start screens (Nearby, Plan with results, Tickets, Saved), light and dark.
    func testF22StartScreens() {
        for dark in [false, true] {
            let suffix = dark ? "-dark" : ""
            let app = XCUIApplication()
            app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999", "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
            app.launchEnvironment = ["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": dark ? "1" : "0"]
            app.launch()
            allowLocation()
            sleep(10) // departures and map
            snap("start-nearby\(suffix)")
            app.swipeUp()
            sleep(2)
            snap("start-nearby-more\(suffix)")
            app.tab(1).tap()
            sleep(12) // routes
            snap("start-plan\(suffix)")
            app.swipeUp()
            sleep(2)
            snap("start-plan-more\(suffix)")
            app.tab(2).tap()
            sleep(2)
            snap("start-tickets\(suffix)")
            app.tab(3).tap()
            sleep(2)
            snap("start-saved\(suffix)")
            app.terminate()
        }
    }

    /// The wide layout (iPad, iPhone Duo unfolded): map with the panel, an opened route, both
    /// orientations. On iPhone it takes the same shots in the iPhone layout.
    func testF23WideLayout() { wideLayout(landscape: false) }

    /// A pass of its own: both orientations in one test took 120 s on a quiet runner and ran
    /// into the watchdog on a busy one.
    func testF23WideLayoutLandscape() { wideLayout(landscape: true) }

    private func wideLayout(landscape: Bool) {
        let o = landscape ? "-landscape" : ""
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999", "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
        app.launchEnvironment = ["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": "0"]
        app.launch()
        allowLocation()
        sleep(10) // departures, stations and vehicles on the map
        snap("wide-nearby\(o)")
        app.tab(1).tap()
        sleep(12) // routes on the map
        snap("wide-plan\(o)")
        let row = app.descendants(matching: .any).matching(identifier: "routeRow").firstMatch
        if row.waitForExistence(timeout: 5) {
            row.tap()
            sleep(4)
            snap("wide-route\(o)")
        }
        app.tab(3).tap()
        sleep(2)
        snap("wide-saved\(o)")
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: Website screenshots (English by default; WEB_SHOT_LANG=de for the German pages of the site)

    /// Language of the website shots (TEST_RUNNER_WEB_SHOT_LANG in design.yml, input "lang").
    private var webLang: String { ProcessInfo.processInfo.environment["WEB_SHOT_LANG"] ?? "en" }

    private func website(_ env: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(\(webLang))", "-AppleLocale", webLang == "de" ? "de_AT" : "en_GB"]
        app.launchEnvironment = env
        app.launch()
        return app
    }

    /// Route preview, live trip (panel down, up) and the live trip overview map.
    private func websiteTripShots(dark: Bool) {
        let suffix = dark ? "-dark" : ""
        var app = website(["PUBLIT_UI_SAMPLE": "route", "PUBLIT_UI_DARK": dark ? "1" : "0"])
        allowLocation()
        sleep(6)
        snap("web-route\(suffix)")
        app.swipeUp()
        sleep(1)
        snap("web-route-steps\(suffix)")
        app.terminate()

        app = website(["PUBLIT_UI_SAMPLE": "live", "PUBLIT_UI_DARK": dark ? "1" : "0"])
        allowLocation()
        sleep(8)
        snap("web-live\(suffix)")
        let toggle = app.buttons["liveOverviewToggle"]
        if toggle.waitForExistence(timeout: 5) {
            toggle.tap()
            sleep(4)
            snap("web-live-overview\(suffix)")
            toggle.tap()
            sleep(2)
        }
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
        sleep(2)
        snap("web-live-up\(suffix)")
        app.terminate()
    }

    /// Nearby, Plan, Tickets, Saved and the map with a category search.
    private func websiteStartShots(dark: Bool) {
        let suffix = dark ? "-dark" : ""
        let app = website(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": dark ? "1" : "0"])
        allowLocation()
        sleep(8)
        snap("web-nearby\(suffix)")
        app.tab(1).tap()
        sleep(10)
        snap("web-plan\(suffix)")
        app.tab(2).tap()
        sleep(2)
        snap("web-tickets\(suffix)")
        app.tab(3).tap()
        sleep(2)
        snap("web-saved\(suffix)")
        app.tab(0).tap()
        sleep(1)
        let map = app.buttons[webLang == "de" ? "Haltestellenkarte" : "Station map"]
        if map.waitForExistence(timeout: 5) {
            map.tap()
            sleep(6)
            snap("web-map\(suffix)")
            let field = app.searchFields.firstMatch
            if field.waitForExistence(timeout: 5) {
                field.tap()
                sleep(1)
                snap("web-map-find\(suffix)")
                let cafe = app.buttons["category-cafe"]
                if cafe.waitForExistence(timeout: 5) {
                    cafe.tap()
                    sleep(6)
                    snap("web-map-cafes\(suffix)")
                }
            }
        }
        app.terminate()
    }

    /// App Store screenshot 2 (Plan with results) in German and English for docs/appstore/raw/iphone.
    /// Only runs from the "App Store plan screenshot" workflow on an iPhone Pro Max simulator.
    /// Waits for real route rows and starts again after a pause when the server refuses
    /// (HTTP 429), so an error message never ends up in the App Store.
    func testF40AppStorePlanShots() {
        for lang in shotLangs {
            var done = false
            for attempt in 0..<4 where !done {
                if attempt > 0 { sleep(30) }
                let app = XCUIApplication()
                app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                                       "-AppleLanguages", "(\(lang))", "-AppleLocale", Self.shotLocales[lang] ?? "en_GB"]
                app.launchEnvironment = ["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan", "PUBLIT_UI_DARK": "0"]
                app.launch()
                allowLocation()
                let row = app.descendants(matching: .any).matching(identifier: "routeRow").firstMatch
                if row.waitForExistence(timeout: 30) {
                    sleep(3) // live times and line badges
                    snap("as-02-plan-\(lang)")
                    done = true
                }
                app.terminate()
            }
            XCTAssertTrue(done, "no routes for the \(lang) plan screenshot")
        }
    }

    /// All raw App Store screenshots (docs/appstore/raw/iphone/<lang>/as-*.png) from the current app,
    /// German and English. Only runs from the "App Store screenshots" workflow on an iPhone Pro Max.
    // App Store screenshots, one test per group so that one stuck screen (the map keeps animating)
    // does not cost the others. Run by appstore-shots.yml with a time allowance per test.
    private func appStoreApp(_ lang: String, _ env: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", Self.shotLocales[lang] ?? "en_GB"]
        app.launchEnvironment = env
        app.launch()
        allowLocation()
        return app
    }

    /// Region per screenshot language (Latin digits in Arabic) and the label of the map button.
    private static let shotLocales = ["de": "de_AT", "en": "en_GB", "zh-Hant": "zh_TW", "zh-Hans": "zh_CN", "ja": "ja_JP", "ko": "ko_KR",
                                      "ar": "ar_AE@numbers=latn", "th": "th_TH"]
    private static let shotMapButton = ["de": "Haltestellenkarte", "zh-Hant": "車站地圖", "zh-Hans": "车站地图", "ja": "駅マップ", "ko": "역 지도",
                                        "ar": "خريطة المحطات", "th": "แผนที่สถานี"]

    /// Languages for the App Store shots (TEST_RUNNER_SHOT_LANGS in the workflow), default German and English.
    private var shotLangs: [String] {
        (ProcessInfo.processInfo.environment["SHOT_LANGS"] ?? "de,en").split(separator: ",").map { String($0) }
    }

    private func appStoreSamples(_ list: [(String, String, Bool, UInt32)]) {
        for lang in shotLangs {
            for (kind, name, dark, wait) in list {
                let app = appStoreApp(lang, ["PUBLIT_UI_SAMPLE": kind, "PUBLIT_UI_DARK": dark ? "1" : "0", "PUBLIT_UI_LARGE": "0"])
                sleep(wait)
                snap("\(name)-\(lang)")
                if kind == "live" {
                    // The new trip overview map: the whole trip at a glance.
                    let toggle = app.buttons["liveOverviewToggle"]
                    if toggle.waitForExistence(timeout: 5) { toggle.tap(); sleep(5); snap("as-10-overview-\(lang)") }
                }
                app.terminate()
            }
        }
    }

    func testF41AppStoreShots() {
        for lang in shotLangs {
            let app = appStoreApp(lang, ["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": "0"])
            sleep(10) // live departures
            snap("as-01-nearby-\(lang)")
            app.terminate()
        }
    }

    func testF42AppStoreRouteShots() {
        appStoreSamples([("route", "as-03-route", false, 6), ("live", "as-04-live", false, 10)])
    }

    func testF43AppStoreMoreShots() {
        appStoreSamples([("route", "as-06-dark", true, 6), ("passes", "as-08-passes", false, 3), ("widget", "as-09-widgets", false, 3)])
    }

    func testF44AppStoreMapShots() {
        for lang in shotLangs {
            let app = appStoreApp(lang, ["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": "0"])
            sleep(6)
            let map = app.buttons[Self.shotMapButton[lang] ?? "Station map"]
            if map.waitForExistence(timeout: 5) {
                map.tap()
                sleep(6)
                snap("as-05-map-\(lang)")   // the new map, even if the café filter below gets stuck
                let field = app.searchFields.firstMatch
                // The café filter can hang until the test is cut off: only German and English wait for it.
                if ["de", "en"].contains(lang), field.waitForExistence(timeout: 5) {
                    field.tap()
                    let cafe = app.buttons["category-cafe"]
                    if cafe.waitForExistence(timeout: 5) { cafe.tap(); sleep(8); snap("as-05-map-\(lang)") }
                }
            }
            app.terminate()
        }
    }

    /// F45 Release check: the zoomed-out station map over Vienna (city, outskirts, region; light and dark)
    /// and Plan with two stops on the way, for a look at a release candidate without a device.
    func testF45ReleaseCheckMapLight() { releaseCheckMap(dark: false) }
    func testF46ReleaseCheckMapDark() { releaseCheckMap(dark: true) }

    private func releaseCheckMap(dark: Bool) {
        do {
            for meters in [12000, 25000, 60000] {
                let app = XCUIApplication()
                app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                                       "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
                app.launchEnvironment = ["PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": dark ? "1" : "0",
                                         "PUBLIT_MAP_CENTER": "48.2050,16.3700", "PUBLIT_MAP_METERS": "\(meters)"]
                app.launch()
                allowLocation()
                let map = app.buttons["Haltestellenkarte"]
                if map.waitForExistence(timeout: 10) {
                    map.tap()
                    sleep(14) // lines, stations and vehicles of the zoomed-out map
                    snap("rc-map-\(meters / 1000)km-\(dark ? "dark" : "light")")
                }
                app.terminate()
            }
        }
    }

    /// "Your statistics" with a sample year, light and dark.
    func testF48DesignStats() {
        for dark in [false, true] {
            let suffix = dark ? "-dark" : ""
            let app = sample("stats", dark: dark)
            sleep(3)
            snap("design-stats\(suffix)")
            app.swipeUp()
            sleep(1)
            snap("design-stats-2\(suffix)")
            app.swipeUp()
            sleep(1)
            snap("design-stats-3\(suffix)")
            app.terminate()
        }
    }

    /// F50 Marketing shots (English): Vienna → Bratislava door to door and the Vienna station map,
    /// for social posts that must show the current app. Run by design.yml.
    func testF50MarketingVienna() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launchEnvironment = ["PUBLIT_DEMO": "vienna-bratislava", "PUBLIT_TAB": "plan", "PUBLIT_UI_DARK": "0"]
        app.launch()
        allowLocation()
        let row = app.descendants(matching: .any).matching(identifier: "routeRow").firstMatch
        if row.waitForExistence(timeout: 40) {
            sleep(3)
            snap("mk-plan-vie-bts")
            app.swipeUp()
            sleep(1)
            snap("mk-plan-vie-bts-more")
            app.swipeDown()
            sleep(1)
            if openRoute(row, in: app) {
                sleep(5)
                snap("mk-route-vie-bts")
                app.swipeUp()
                sleep(1)
                snap("mk-route-vie-bts-2")
                app.swipeUp()
                sleep(1)
                snap("mk-route-vie-bts-3")
            }
        } else {
            snap("mk-plan-vie-bts-noroutes")
        }
        app.terminate()
        for dark in [false, true] {
            let map = XCUIApplication()
            map.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                                   "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
            map.launchEnvironment = ["PUBLIT_TAB": "nearby", "PUBLIT_UI_DARK": dark ? "1" : "0",
                                     "PUBLIT_MAP_CENTER": "48.2050,16.3700", "PUBLIT_MAP_METERS": "3500"]
            map.launch()
            allowLocation()
            let button = map.buttons["Station map"]
            if button.waitForExistence(timeout: 10) {
                button.tap()
                sleep(14)
                snap("mk-map-vienna\(dark ? "-dark" : "")")
            }
            map.terminate()
        }
        // "Your statistics" with the sample year, in English.
        let stats = XCUIApplication()
        stats.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                                 "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        stats.launchEnvironment = ["PUBLIT_UI_SAMPLE": "stats", "PUBLIT_UI_DARK": "0", "PUBLIT_UI_LARGE": "0"]
        stats.launch()
        sleep(3)
        snap("mk-stats")
        stats.swipeUp()
        sleep(1)
        snap("mk-stats-2")
        stats.swipeUp()
        sleep(1)
        snap("mk-stats-3")
        stats.terminate()
    }

    /// Marketing: "Your year in review" with the sample year, in English, every page (light).
    func testF51MarketingYearReview() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launchEnvironment = ["PUBLIT_UI_SAMPLE": "review", "PUBLIT_UI_DARK": "0", "PUBLIT_UI_LARGE": "0"]
        app.launch()
        XCTAssertTrue(app.buttons["storyNext"].waitForExistence(timeout: 20))
        sleep(2)
        snap("mk-review-00")
        for i in 1...11 {
            let next = app.buttons["storyNext"]
            guard next.waitForExistence(timeout: 3) else { break }
            next.tap()
            sleep(2)
            snap(String(format: "mk-review-%02d", i))
        }
        app.terminate()
    }

    /// "Your year in review": every page of the story, light and dark.
    func testF49DesignYearReview() {
        for dark in [false, true] {
            let suffix = dark ? "-dark" : ""
            let app = sample("review", dark: dark)
            XCTAssertTrue(app.buttons["storyNext"].waitForExistence(timeout: 15))
            sleep(2)
            snap("design-review-00\(suffix)")
            for i in 1...11 {
                let next = app.buttons["storyNext"]
                guard next.waitForExistence(timeout: 3) else { break }
                next.tap()
                sleep(2)
                snap(String(format: "design-review-%02d", i) + suffix)
            }
            app.terminate()
        }
    }

    func testF47ReleaseCheckPlanVia() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
        app.launchEnvironment = ["PUBLIT_DEMO": "vienna-via", "PUBLIT_TAB": "plan", "PUBLIT_UI_DARK": "0"]
        app.launch()
        allowLocation()
        sleep(4)
        snap("rc-plan-form")
        let row = app.descendants(matching: .any).matching(identifier: "routeRow").firstMatch
        if row.waitForExistence(timeout: 40) {
            sleep(3)
            snap("rc-plan-results-top")
            app.swipeUp()
            sleep(1)
            snap("rc-plan-results")
            if openRoute(row, in: app) {
                sleep(4)
                snap("rc-plan-route")
                app.swipeUp()
                sleep(1)
                snap("rc-plan-route-2")
                app.swipeUp()
                sleep(1)
                snap("rc-plan-route-3")
            }
        } else {
            snap("rc-plan-noroutes")
        }
    }

    func testF24WebsiteTripLight() { websiteTripShots(dark: false) }
    func testF25WebsiteTripDark() { websiteTripShots(dark: true) }
    func testF26WebsiteStartLight() { websiteStartShots(dark: false) }
    func testF27WebsiteStartDark() { websiteStartShots(dark: true) }

    /// First start: the onboarding offers the guided tour; it walks through Nearby, the map, Plan,
    /// the live trip, Tickets and Saved with a card per step, and ends on "Start exploring".
    func testF32GuidedTour() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 48.1372, longitude: 11.5755))
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "NO", "-tourDone", "NO", "-wishesHintShown", "YES", "-publitNoticesOff", "YES",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertTrue(app.buttons["onboardingNext"].waitForExistence(timeout: 20), "onboarding on the first start")
        snap("tour-0-welcome")
        app.buttons["onboardingNext"].tap()
        XCTAssertTrue(app.buttons["onboardingTour"].waitForExistence(timeout: 5))
        snap("tour-1-offer")
        app.buttons["onboardingTour"].tap()
        // The location step: the permission is asked here, with the reason.
        XCTAssertTrue(app.otherElements["tourCard-location"].waitForExistence(timeout: 10)
                      || app.buttons["tourAllowLocation"].waitForExistence(timeout: 5)
                      || app.buttons["tourNext"].waitForExistence(timeout: 5), "tour starts on Nearby")
        snap("tour-2-location")
        if app.buttons["tourAllowLocation"].exists {
            app.buttons["tourAllowLocation"].tap()
            allowLocation()
        } else if app.buttons["tourNext"].exists {
            app.buttons["tourNext"].tap()
        }
        var shot = 3
        while app.buttons["tourNext"].waitForExistence(timeout: 8), shot < 14 {
            sleep(2)
            snap("tour-\(shot)")
            // What a step points at is in view, clear of the tab bar (feedback on build 162: the nearest
            // station lay under the tab bar, Plan was scrolled away from From and To).
            let floor = app.windows.firstMatch.frame.maxY - 80
            if app.otherElements["tourCard-departures"].exists {
                let station = app.buttons["nearbyStation"].firstMatch
                if station.exists {
                    XCTAssertGreaterThan(station.frame.minY, 0, "the nearest station is on screen")
                    XCTAssertLessThanOrEqual(station.frame.maxY, floor, "the nearest station is above the tab bar")
                }
            }
            if app.otherElements["tourCard-plan"].exists {
                let to = app.descendants(matching: .any)["endpoint-to"].firstMatch
                XCTAssertTrue(to.exists, "Plan shows From and To during its step")
                if to.exists {
                    XCTAssertGreaterThan(to.frame.minY, 0, "To is on screen")
                    XCTAssertLessThanOrEqual(to.frame.maxY, floor, "To is above the tab bar")
                }
            }
            app.buttons["tourNext"].tap()
            shot += 1
        }
        XCTAssertGreaterThanOrEqual(shot, 9, "whereTo, departures, map, plan, live, tickets, saved")
        XCTAssertTrue(app.buttons["tourDone"].waitForExistence(timeout: 5), "the last card")
        snap("tour-\(shot)-done")
        app.buttons["tourDone"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["tourNext"].exists, "the tour is over")
    }

    /// The interactive "What's new" after updating from the App Store version (build 65): every
    /// page once, then "Continue" closes it and it does not come back on the next start.
    func testF30WhatsNewStory() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 48.1372, longitude: 11.5755))
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES", "-whatsNewBuild", "65",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        allowLocation()
        XCTAssertTrue(app.otherElements["releaseStory"].waitForExistence(timeout: 20)
                      || app.buttons["storyNext"].waitForExistence(timeout: 5), "story after the update")
        sleep(1)
        snap("story-0-intro")
        var page = 1
        while app.buttons["storyNext"].exists, page < 12 {
            app.buttons["storyNext"].tap()
            sleep(3) // let the demo play (typing, the moving bus)
            snap("story-\(page)")
            page += 1
        }
        // From build 65 the newest story is shown: 1.3 with four cards (only what is new since 1.2).
        XCTAssertGreaterThanOrEqual(page, 7, "intro, four cards, fixes and community")
        XCTAssertTrue(app.buttons["storyDone"].waitForExistence(timeout: 5))
        app.buttons["storyDone"].tap()
        sleep(2)
        XCTAssertFalse(app.buttons["storyDone"].exists, "Continue closes the story")
        app.terminate()
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-publitNoticesOff", "YES",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        sleep(4)
        XCTAssertFalse(app.buttons["storyNext"].exists, "shown once only")
    }

    /// Ticket passes and the widgets, light.
    /// "New route from here" for publit.eu: the live trip four minutes on, standing at the stop the
    /// U6 has already left (`live-missed`), panel up so the missed-connection card shows.
    func testF29WebsiteMissed() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 48.1617, longitude: 11.5866))
        for dark in [false, true] {
            let app = website(["PUBLIT_UI_SAMPLE": "live-missed", "PUBLIT_UI_DARK": dark ? "1" : "0", "PUBLIT_UI_LARGE": "0"])
            allowLocation()
            sleep(6)
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
            // The card searches Transitous for the next connection from here.
            _ = app.buttons["guideSwitchConnection"].waitForExistence(timeout: 25)
            sleep(2)
            snap(dark ? "web-live-missed-dark" : "web-live-missed")
            app.terminate()
        }
    }

    func testF28WebsiteExtras() {
        var app = website(["PUBLIT_UI_SAMPLE": "passes", "PUBLIT_UI_DARK": "0", "PUBLIT_UI_LARGE": "0"])
        sleep(4)
        snap("web-passes")
        let card = app.buttons["passCard"].firstMatch
        if card.waitForExistence(timeout: 5) {
            card.tap()
            sleep(2)
            snap("web-pass-detail")
        }
        app.terminate()
        app = website(["PUBLIT_UI_SAMPLE": "widget", "PUBLIT_UI_DARK": "0", "PUBLIT_UI_LARGE": "0"])
        sleep(4)
        snap("web-widgets")
        app.terminate()
        app = website(["PUBLIT_UI_SAMPLE": "widget", "PUBLIT_UI_DARK": "1", "PUBLIT_UI_LARGE": "0"])
        sleep(4)
        snap("web-widgets-dark")
        app.terminate()
    }

    /// Answers the location prompt, which would cover the screenshot.
    private func allowLocation() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow While Using App", "Beim Verwenden der App erlauben"] {
            let allow = springboard.buttons[label]
            if allow.waitForExistence(timeout: 3) { allow.tap(); return }
        }
    }

    func testF10StartEndTripAndEmbeddedTicket() {
        let app = sample("workflow")
        let start = app.buttons["startTrip"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        snap("workflow-start")
        start.tap()
        XCTAssertTrue(app.navigationBars["Aktive Fahrt"].waitForExistence(timeout: 10))
        snap("workflow-live-open")
        let activeList = app.collectionViews["activeTripList"]
        let end = activeList.buttons["endTrip"]
        for _ in 0..<6 where !end.isHittable {
            if activeList.exists { activeList.swipeUp() } else { app.swipeUp() }
        }
        snap("workflow-live")
        if !end.isHittable { print("ACTIVE TRIP HIERARCHY: \(app.debugDescription)") }
        XCTAssertTrue(end.isHittable)
        end.tap()
        XCTAssertTrue(app.buttons["startTrip"].waitForExistence(timeout: 5))
        // The ticket part of this flow returns with Features.tickets.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Ticket-Beispiel")).firstMatch.exists)
    }

    func testF11DisruptionDetailsAndConditionalFareEstimate() {
        var app = sample("alerts")
        let alert = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Demo: U3")).firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Testmeldung")).firstMatch.waitForExistence(timeout: 5))
        snap("disruption-details")
        app.terminate()
        app = sample("fare")
        XCTAssertTrue(app.staticTexts["Preisschätzung"].waitForExistence(timeout: 5))
        snap("fare-conditional-demo")
        app.terminate()
    }

    func testHiddenTicketPromptsKeepTheLivePassReachable() {
        let app = launch(["PUBLIT_UI_SAMPLE": "live-undated-ticket"],
                         defaults: ["tabBarTickets": "NO", "showTicketPrompts": "NO"])
        let ticket = app.buttons["quickTicket"]
        XCTAssertTrue(ticket.waitForExistence(timeout: 15))
        ticket.tap()
        XCTAssertTrue(app.navigationBars["DEMO KlimaTicket — no dates"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["importFile"].exists)
        app.terminate()
    }

    /// Live-trip ticket access must not treat an undated saved pass as an empty wallet.
    func testLiveTripOpensSavedUndatedTicketInsteadOfImport() {
        let app = sample("live-undated-ticket")
        let ticket = app.buttons["quickTicket"]
        XCTAssertTrue(ticket.waitForExistence(timeout: 15))
        ticket.tap()
        XCTAssertTrue(app.navigationBars["DEMO KlimaTicket — no dates"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["importFile"].exists, "must open the saved ticket, not Add ticket")
        XCTAssertTrue(app.buttons["passMenu"].exists)
        snap("live-undated-ticket")
        app.terminate()
    }

    /// F12 Ticket passes (built, not in the app yet): list, pass with code, full-screen code,
    /// check screen after recognition, import sources, dark mode and large type.
    func testF12TicketPassScreens() {
        var app = sample("passes")
        let card = app.buttons["passCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        snap("pass-wallet")
        card.tap()
        XCTAssertTrue(app.buttons["passCode"].waitForExistence(timeout: 5))
        app.terminate()

        app = sample("pass")
        let code = app.buttons["passCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 10))
        snap("pass-detail")
        code.tap()
        XCTAssertTrue(app.buttons["closeCode"].waitForExistence(timeout: 5))
        snap("pass-code")
        app.buttons["closeCode"].tap()
        app.terminate()

        app = sample("pass-editor")
        XCTAssertTrue(app.buttons["savePass"].waitForExistence(timeout: 10))
        snap("pass-editor")
        app.swipeUp()
        snap("pass-editor-look")
        app.terminate()

        app = sample("pass-import")
        XCTAssertTrue(app.buttons["importFile"].waitForExistence(timeout: 10))
        snap("pass-import")
        app.terminate()

        app = sample("pass-import", dark: true)
        XCTAssertTrue(app.buttons["importFile"].waitForExistence(timeout: 10))
        snap("pass-import-dark")
        app.terminate()

        app = sample("passes", dark: true)
        XCTAssertTrue(app.buttons["passCard"].firstMatch.waitForExistence(timeout: 10))
        snap("pass-wallet-dark")
        app.terminate()

        app = sample("pass", large: true)
        XCTAssertTrue(app.buttons["passCode"].waitForExistence(timeout: 10))
        snap("pass-detail-large")
        app.terminate()
    }

    /// F01 Nearby: live departures around the (simulated) location.
    func testF01NearbyShowsDepartures() {
        let app = launch()
        nudge(app) // lets the interruption monitor handle a permission alert
        XCTAssertTrue(app.navigationBars["Nearby"].waitForExistence(timeout: 10))
        // The board shows first (the link under it sits below the fold since the mode chips came).
        XCTAssertTrue(app.buttons["modeChip-all"].waitForExistence(timeout: timeout), "no departure board loaded")
        sleep(1)
        snap("nearby")

        let all = app.buttons["All departures"].firstMatch
        XCTAssertTrue(bringUp(all, in: app), "no link to all departures")   // clear of the live trip bar, see F13
        all.tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 10), "stop screen did not open")
        snap("stop")
        app.buttons["Save"].tap()
        app.tab(3).tap()
        let saved = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Marienplatz'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "saved stop not listed")
    }

    /// F02 Plan and compare: routes on one timeline, map overlay, route detail.
    func testF02PlanCompareAndDetail() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        nudge(app)   // the location prompt can cover the routes
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout: 10))
        let routes = app.buttons.matching(identifier: "routeRow")
        XCTAssertTrue(routes.firstMatch.waitForExistence(timeout: timeout), "no routes found")
        sleep(1)
        snap("plan")
        // "Now" beside the long English date and time: one line, not "N / o / w" (build 66).
        let now = app.buttons["planTimeNow"]
        if now.waitForExistence(timeout: 5) {
            XCTAssertLessThan(now.frame.height, 60, "Now button wraps: \(now.frame)")
            XCTAssertGreaterThan(now.frame.width, now.frame.height * 0.8, "Now button squeezed: \(now.frame)")
        }
        // VoiceOver names the three time keys by what they do, not all "When" (tap test 11 Dec 2026).
        for key in ["Depart", "Arrive", "Last"] {
            XCTAssertTrue(app.buttons[key].exists, "the time key \(key) keeps its own name")
        }
        XCTAssertFalse(app.buttons["When"].exists, "a time key is called When")

        // The routes list has no map toggle any more: open the first route directly.
        XCTAssertTrue(openRoute(routes.firstMatch, in: app), "the first route did not open")
        sleep(3)
        snap("detail")
        // In the steps: the reminder sits in the unfolded ride, like its stops.
        let leg = app.buttons["transitLeg"].firstMatch
        XCTAssertTrue(bringUp(leg, in: app), "no ride in the steps")
        leg.tap()
        let remind = app.buttons["Remind me to get off"].firstMatch
        XCTAssertTrue(bringUp(remind, in: app), "no get-off reminder in the unfolded ride")
    }

    /// F03 Search and Home: find a stop, set it as Home, plan there with one tap.
    func testF03SetHomeAndPlan() {
        let app = launch(["PUBLIT_TAB": "saved"])
        XCTAssertTrue(app.buttons["Set Home"].waitForExistence(timeout: 10))
        app.buttons["Set Home"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        focus(field, in: app)
        field.typeText("Sendlinger Tor")
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sendlinger Tor'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: timeout), "no geocoding result")
        snap("search")
        hit.tap()
        XCTAssertTrue(app.staticTexts["Home"].waitForExistence(timeout: 5))
        snap("saved")

        // Plan has no quick destinations since build 14: Home comes first when picking a place.
        app.tab(1).tap()
        let to = app.buttons["endpoint-to"]
        XCTAssertTrue(to.waitForExistence(timeout: 10), "no To field in Plan")
        to.tap()
        let home = app.buttons["pick-home"]
        XCTAssertTrue(home.waitForExistence(timeout: 5), "Home missing when picking a destination")
        home.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "value == 'Sendlinger Tor'")).firstMatch.waitForExistence(timeout: 5),
                      "Home not taken as the destination")
    }

    /// F04 Edge: empty and nonsense search input must not crash and must say so.
    func testF04SearchEdgeCases() {
        let app = launch(["PUBLIT_TAB": "saved"])
        app.navigationBars["Saved"].buttons["Add"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        focus(field, in: app)
        field.typeText("x")
        XCTAssertFalse(app.staticTexts["No matches."].waitForExistence(timeout: 2), "searched with 1 character")
        field.typeText("qzqzqzqzqzqz😀ä")
        XCTAssertTrue(app.staticTexts["No matches."].waitForExistence(timeout: timeout))
        // iOS 26 and later show a close (x) button instead of "Cancel" next to the search field.
        let close = app.buttons["Close"].exists ? app.buttons["Close"] : app.buttons["Cancel"]
        close.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Saved"].waitForExistence(timeout: 5))
    }

    /// F31 The map at the top goes up with the list: after scrolling, the expand key (on the map) has
    /// moved up by as much as "Where to now?" (the first card), so the cards never slide under the map.
    func testF31HeroMapScrollsWithList() {
        let app = launch()
        let whereTo = app.buttons["whereToNow"]
        let expand = app.buttons["mapHeroExpand"]
        XCTAssertTrue(whereTo.waitForExistence(timeout: 15))
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        sleep(2)
        let cardBefore = whereTo.frame.minY, mapBefore = expand.frame.minY
        // Drag on the list below the map, slowly, and hold so it does not fling.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
        snap("hero-scrolled")
        let cardMoved = whereTo.frame.minY - cardBefore, mapMoved = expand.frame.minY - mapBefore
        print("HEROPROBE card \(cardBefore)->\(whereTo.frame.minY) map \(mapBefore)->\(expand.frame.minY)")
        XCTAssertLessThan(cardMoved, -40, "the list did not scroll")
        XCTAssertEqual(mapMoved, cardMoved, accuracy: 12, "the map did not go up with the list (map \(mapMoved), card \(cardMoved))")
    }

    /// F41 The station map opens from the map at the top: its expand key, and again after the list
    /// was scrolled up (feedback 2026-11-30: "the map does not open" in build 122). Scrolled up,
    /// "Where to now?" under the map must still take its tap.
    func testF41HeroMapOpensStationMap() {
        let app = launch()
        let expand = app.buttons["mapHeroExpand"]
        XCTAssertTrue(expand.waitForExistence(timeout: 15), "no map at the top of Nearby")
        sleep(2)
        expand.tap()
        XCTAssertTrue(app.navigationBars["Stations"].waitForExistence(timeout: 10), "the expand key did not open the station map")
        snap("hero-expanded")
        app.navigationBars["Stations"].buttons["Done"].tap()
        let whereTo = app.buttons["whereToNow"]
        XCTAssertTrue(whereTo.waitForExistence(timeout: 10), "the station map did not close")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
        XCTAssertTrue(expand.isHittable, "the expand key is covered after scrolling")
        expand.tap()
        XCTAssertTrue(app.navigationBars["Stations"].waitForExistence(timeout: 10), "scrolled up, the expand key did not open the station map")
    }

    /// F57 The map at the top can be hidden and brought back (#510): the list gets its room, the choice is
    /// remembered, and the full station map still opens.
    func testF57HideAndShowMapAtTop() {
        // The choice is saved for real: leave the map on for the tests after this one, also after a failure.
        addTeardownBlock { @MainActor in
            let left = XCUIApplication().buttons["mapHeroShow"]
            if left.exists { left.tap() }
        }
        var app = launch()
        let whereTo = app.buttons["whereToNow"]
        let hide = app.buttons["mapHeroHide"]
        XCTAssertTrue(whereTo.waitForExistence(timeout: 15))
        XCTAssertTrue(hide.waitForExistence(timeout: 10), "no key to hide the map")
        XCTAssertEqual(hide.label, "Hide map")
        sleep(2)
        let withMap = whereTo.frame.minY
        hide.tap()
        let show = app.buttons["mapHeroShow"]
        XCTAssertTrue(show.waitForExistence(timeout: 5), "no key to bring the map back")
        XCTAssertEqual(show.label, "Show map")
        XCTAssertTrue(app.buttons["mapHeroExpand"].waitForNonExistence(timeout: 5), "the map is still there")
        sleep(1)
        snap("map-hidden")
        XCTAssertLessThan(whereTo.frame.minY, withMap - 150, "the list did not get the room of the map")
        XCTAssertGreaterThanOrEqual(show.frame.minY, app.navigationBars["Nearby"].frame.maxY - 1, "the key lies under the bar")
        // The full station map does not depend on it.
        app.buttons["stationMapKey"].tap()
        XCTAssertTrue(app.navigationBars["Stations"].waitForExistence(timeout: 10), "the station map did not open")
        app.navigationBars["Stations"].buttons["Done"].tap()
        // Remembered after a restart.
        app.terminate()
        app = launch()
        XCTAssertTrue(app.buttons["mapHeroShow"].waitForExistence(timeout: 15), "the choice was forgotten")
        XCTAssertFalse(app.buttons["mapHeroExpand"].exists, "the map came back by itself")
        app.buttons["mapHeroShow"].tap()
        XCTAssertTrue(app.buttons["mapHeroExpand"].waitForExistence(timeout: 10), "the map did not come back")
        XCTAssertTrue(app.buttons["mapHeroShow"].waitForNonExistence(timeout: 5))
        snap("map-shown-again")
    }

    /// F05 Nearby "Where to now?": routes from the current location, leaving now.
    func testF05GoNowFromNearby() {
        let app = launch()
        nudge(app)
        let whereTo = app.buttons["whereToNow"]
        XCTAssertTrue(whereTo.waitForExistence(timeout: 10))
        whereTo.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        focus(field, in: app)
        field.typeText("Sendlinger Tor")
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sendlinger Tor'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: timeout))
        hit.tap()
        // Any route counts. The line above the times is no proof of a loaded list: it reads
        // "Departs in 1 min" or "Board here" when the route starts with the ride at this stop, and
        // a route more than an hour ahead has none (build 119). On CI at 01:36 in Munich the list
        // held one route, "Departs in 1 min", and this test failed twice looking for "Leave…"
        // (main, run 591, 2026-11-30). Every card has its line chips (`RouteStrip`).
        let route = app.descendants(matching: .any).matching(identifier: "routeStrip").firstMatch
        XCTAssertTrue(route.waitForExistence(timeout: timeout), "no routes from here")
        sleep(2)
        snap("gonow")
    }

    /// F06 Station map opens and shows stations around the location.
    func testF06StationMap() {
        let app = launch()
        nudge(app)
        let mapButton = app.buttons["Station map"]
        XCTAssertTrue(mapButton.waitForExistence(timeout: 10))
        mapButton.tap()
        XCTAssertTrue(app.navigationBars["Stations"].waitForExistence(timeout: 10))
        sleep(6) // tiles and stops
        snap("stationmap")
    }

    /// F07 Save a planned route: it appears under Upcoming trips in Saved, with ticket links in the details.
    func testF07SaveTripAndTickets() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        let routes = app.buttons.matching(identifier: "routeRow")
        XCTAssertTrue(routes.firstMatch.waitForExistence(timeout: timeout), "no routes found")
        XCTAssertTrue(openRoute(routes.firstMatch, in: app), "the first route did not open")
        let save = app.buttons["Save trip"]
        for _ in 0..<6 where !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.exists, "Save trip missing")
        save.tap()
        let saved = app.buttons.matching(NSPredicate(format: "identifier == 'saveTrip' AND label == 'Saved'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        snap("tripactions")
        // #471: with the live bar showing, the route's action bar (Start, Save, Calendar …) stays above it.
        let liveBar = app.descendants(matching: .any)["liveTripBar"].firstMatch
        XCTAssertTrue(liveBar.waitForExistence(timeout: 5), "no live bar after saving")
        sleep(1)
        if saved.frame.maxY > liveBar.frame.minY + 1 { dump(app, "tripactions-under-live-bar") }
        XCTAssertLessThanOrEqual(saved.frame.maxY, liveBar.frame.minY + 1,
                                 "the live bar covers the action bar (save \(saved.frame), live bar \(liveBar.frame))")
        XCTAssertTrue(saved.isHittable, "Save is not tappable while the live bar shows")
        // Tickets for the trip: the add flow opens with the trip attached.
        // Saving shows the live trip bar over the lower screen: bring the row above it.
        let addTicket = app.buttons["addTripTicket"]
        XCTAssertTrue(bringUp(addTicket, in: app), "no ticket section on the route")
        addTicket.tap()
        XCTAssertTrue(app.buttons["importFile"].waitForExistence(timeout: 5), "add ticket did not open")
        snap("trip-add-ticket")
        app.buttons["Cancel"].firstMatch.tap()
        sleep(1)
        app.navigationBars["Route"].buttons.firstMatch.tap()
        // Saved trips are listed in the Saved tab (Plan is for planning only).
        app.tab(3).tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Flughafen München'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "saved trip not under Upcoming in Saved")
        snap("trips")
    }

    /// #471 (fefrei, 18.12.2026): with a trip already showing in the live bar, a route opened afterwards in Plan
    /// had its action bar (Save, Calendar, Start …) under the live bar. F07 checks the bar on the screen where the
    /// trip was saved; this opens a second route while the live bar is already there.
    func testF52ActionBarAboveLiveBarOnALaterRoute() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        let routes = app.buttons.matching(identifier: "routeRow")
        XCTAssertTrue(routes.firstMatch.waitForExistence(timeout: timeout), "no routes found")
        XCTAssertTrue(openRoute(routes.firstMatch, in: app), "the first route did not open")
        let save = app.buttons["saveTrip"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "Save missing")
        save.tap()
        let liveBar = app.descendants(matching: .any)["liveTripBar"].firstMatch
        XCTAssertTrue(liveBar.waitForExistence(timeout: 10), "no live bar after saving")
        app.navigationBars["Route"].buttons.firstMatch.tap()
        XCTAssertTrue(routes.element(boundBy: 0).waitForExistence(timeout: 10))
        let other = routes.count > 1 ? routes.element(boundBy: 1) : routes.element(boundBy: 0)
        XCTAssertTrue(openRoute(other, in: app), "the second route did not open")
        let start = app.buttons["startTrip"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10), "Start missing on the second route")
        sleep(2)
        snap("route-under-live-bar")
        if start.frame.maxY > liveBar.frame.minY + 1 { dump(app, "route-under-live-bar-tree") }
        XCTAssertLessThanOrEqual(start.frame.maxY, liveBar.frame.minY + 1,
                                 "the live bar covers the action bar (start \(start.frame), live bar \(liveBar.frame))")
        XCTAssertTrue(start.isHittable, "Start is not tappable while the live bar shows")
    }

    /// F53 Offline timetables: from the first page of Settings to a country on the phone. Loads the smallest published
    /// file (Iceland, 0.1 MB) from GitHub, so it also fails when the published list cannot be read by the app.
    func testF53OfflineTimetableDownload() {
        let app = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        app.buttons["Settings"].firstMatch.tap()
        let row = app.buttons["settings-offline"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no offline timetables on the first page of Settings")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        snap("settings-offline-row")
        row.tap()
        XCTAssertTrue(app.navigationBars["Offline timetables"].waitForExistence(timeout: 5))
        // Any country first (the list has loaded), then down to Iceland.
        let any = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "offlineDownload-")).firstMatch
        if !any.waitForExistence(timeout: timeout) { snap("offline-list-fail"); XCTFail("no countries to download"); return }
        snap("offline-countries")
        let download = app.buttons["offlineDownload-is"]
        for _ in 0..<12 where !(download.exists && download.isHittable) { app.swipeUp() }
        XCTAssertTrue(download.exists, "Iceland is not in the list")
        download.tap()
        // Downloaded countries are at the top; no swipe after they show, it would close the sheet.
        let valid = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Valid until")).firstMatch
        for _ in 0..<12 where !valid.waitForExistence(timeout: 3) { app.swipeDown(velocity: .slow) }
        if !valid.exists { snap("offline-download-fail"); XCTFail("Iceland was not downloaded"); return }
        snap("offline-downloaded")
    }

    /// F54 The card on Plan: it offers the country you are in (Cyprus, 0.5 MB, which no other test downloads), loads it
    /// with one tap and says that it is there. "All countries" opens the list.
    func testF54OfflineCard() throws {
        guard #available(iOS 16.4, *) else { throw XCTSkip("needs a simulated location") }
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 35.1700, longitude: 33.3600))
        defer { XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 48.13715, longitude: 11.57540)) }
        let app = launch(["PUBLIT_TAB": "plan"], offlineCard: true)
        nudge(app)
        let offer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Download Cyprus once")).firstMatch
        if !offer.waitForExistence(timeout: timeout) { snap("offline-card-fail"); XCTFail("the card does not offer Cyprus"); return }
        // Below the search form: with a live trip of an earlier test its bar covers the button, which still counts as
        // hittable there, and the tap opened the trip.
        let download = app.buttons["offlineCardDownload"].firstMatch
        if !bringUp(download, in: app) { snap("offline-card-fail"); XCTFail("no Download on the card"); return }
        snap("offline-card")
        download.tap()
        let done = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Cyprus is downloaded")).firstMatch
        if !done.waitForExistence(timeout: timeout) { snap("offline-card-download-fail"); XCTFail("Cyprus was not downloaded"); return }
        snap("offline-card-done")
        let all = app.buttons["offlineCardAll"].firstMatch
        XCTAssertTrue(bringUp(all, in: app), "no All countries on the card")
        all.tap()
        XCTAssertTrue(app.navigationBars["Offline timetables"].waitForExistence(timeout: 5), "All countries does not open the list")
    }

    /// F13 Filters, first half: mode chips on Nearby and the lines at a station. The route options
    /// and the comparison are a test of their own (below): together they were two app launches and
    /// many waits on the live API in one test; apart, each half stays well below the 150 s watchdog (#136).
    func testF13ModeFiltersAndLines() {
        let app = launch()
        nudge(app)
        // Earlier tests pin places and save a trip, so the first board can sit below the fold;
        // the chips at the top appear as soon as a board with several modes has loaded.
        if !app.buttons["modeChip-all"].waitForExistence(timeout: timeout) { snap("nearby-filter-fail") }
        XCTAssertTrue(app.buttons["modeChip-all"].exists, "no mode chips on Nearby")
        let chips = ["modeChip-subway", "modeChip-suburban", "modeChip-tram", "modeChip-bus"].map { app.buttons[$0] }.filter(\.exists)
        XCTAssertFalse(chips.isEmpty, "no mode chips on Nearby")
        // Try each mode until one has a board: at night a mode can have no departures at all, which
        // is the timetable, not a bug (#136: "filtered board empty" when no line of that kind runs).
        var filtered = false
        for chip in chips where !filtered {
            chip.tap()
            filtered = app.buttons["All departures"].firstMatch.waitForExistence(timeout: 15)
                && reveal(app.buttons["All departures"].firstMatch, in: app)
        }
        if filtered {
            for _ in 0..<2 { app.swipeDown() } // back to the top for the screenshot
            sleep(2)
            snap("nearby-filter")
        } else {
            snap("nearby-filter-nothing-runs")
        }
        app.buttons["modeChip-all"].tap()

        let all = app.buttons["All departures"].firstMatch
        // Into the clear first: with a trip in the live bar, the link can sit under the bar, and the
        // tap opens that trip's route instead of the stop (CI, 2026-11-23, twice at this line).
        XCTAssertTrue(bringUp(all, in: app), "no departure board loaded")
        all.tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 10), "stop screen did not open")
        // The stop has the same map at the top as Nearby, with the key to the full map.
        XCTAssertTrue(app.buttons["mapHeroExpand"].waitForExistence(timeout: 10), "no map at the top of the stop")
        app.buttons["Lines"].firstMatch.tap()
        // Lazy list: the rows exist only once scrolled near (the board starts with actions and filters).
        XCTAssertTrue(reveal(app.descendants(matching: .any)["lineAtStop"].firstMatch, in: app), "no lines at the station")
        sleep(1)
        snap("stop-lines")
    }

    /// F13 Filters, second half: the walk/bike/car comparison and the route options in Plan.
    func testF13RouteOptionsAndComparison() {
        let plan = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        nudge(plan)   // the location prompt can cover the routes
        let routes = plan.buttons.matching(identifier: "routeRow")
        XCTAssertTrue(routes.firstMatch.waitForExistence(timeout: timeout), "no routes found")
        // Driving comes a little after the routes (its own, slower request).
        let car = plan.buttons["compare-CAR"]
        let until = Date().addingTimeInterval(timeout)
        while Date() < until, !(car.waitForExistence(timeout: 2) && car.isHittable) { plan.swipeUp() }
        XCTAssertTrue(car.exists, "no driving comparison")
        sleep(1)
        snap("plan-compare")
        for _ in 0..<6 where !plan.buttons["routeOptions"].isHittable { plan.swipeDown() }
        sleep(1)   // let the list come to rest: a tap on a moving list is swallowed
        XCTAssertTrue(openSheet(plan.buttons["routeOptions"], sheet: plan.navigationBars["Route options"]), "route options did not open")
        // Dec 2026: the modes are tiles (buttons), no longer switches.
        let bus = plan.buttons["routeMode-bus"]
        XCTAssertTrue(bus.waitForExistence(timeout: 5))
        bus.tap()
        sleep(1)
        snap("route-options")
        plan.buttons["routeOptionsDone"].tap()
        XCTAssertTrue(routes.firstMatch.waitForExistence(timeout: timeout), "no routes without buses")
        XCTAssertTrue(plan.buttons["routeOptions"].label.contains("Without Bus"), "filter summary missing")
        // Leave the defaults for the next run.
        XCTAssertTrue(openSheet(plan.buttons["routeOptions"], sheet: plan.navigationBars["Route options"]), "route options did not open again")
        plan.buttons["Reset"].tap()
        plan.buttons["routeOptionsDone"].tap()
    }

    func testF55BikeAndRideWithBikeOnBoard() {
        let app = launch(["PUBLIT_TAB": "plan"])
        nudge(app)
        let options = app.buttons["routeOptions"]
        let sheet = app.navigationBars["Route options"]
        XCTAssertTrue(openSheet(options, sheet: sheet))
        let reset = app.buttons["Reset"]
        if reset.isEnabled { reset.tap() }
        let bike = app.buttons["firstMile-bike"]
        XCTAssertTrue(reveal(bike, in: app))
        bike.tap()
        let carriage = app.buttons["routeBikeAlong"]
        XCTAssertTrue(reveal(carriage, in: app))
        carriage.tap()
        app.buttons["routeOptionsDone"].tap()
        let both = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Bike & Ride", "Bike on board")
        let updated = XCTNSPredicateExpectation(predicate: both, object: options)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 10), .completed)
        snap("plan-bike-on-board")
        XCTAssertTrue(openSheet(options, sheet: sheet))
        reset.tap()
        app.buttons["routeOptionsDone"].tap()
    }

    func testF56ThirdStopOpensSectionsAndAllowsCancellation() {
        let app = launch(["PUBLIT_DEMO": "via-handoff", "PUBLIT_TAB": "plan"])
        nudge(app)
        let handoff = app.buttons["planInSections"]
        XCTAssertTrue(reveal(handoff, in: app))
        XCTAssertTrue(handoff.label.contains("Add stop"))
        snap("plan-two-stops")
        handoff.tap()
        let add = app.buttons["addSectionStop"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        snap("plan-third-stop")
        add.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        // As in F04, the active search can own the close control outside the navigation bar.
        let close = app.buttons["Close"].firstMatch
        let cancel = app.buttons["Cancel"].firstMatch
        if close.exists && close.isHittable { close.tap() } else { cancel.tap() }
        // The section planner behind the sheet can already be in the accessibility tree.
        // Closing the active search may first reveal the picker's own toolbar.
        let returned = NSPredicate { _, _ in !field.exists && add.exists && add.isHittable }
        func backInPlanner(_ seconds: TimeInterval) -> Bool {
            let wait = XCTNSPredicateExpectation(predicate: returned, object: nil)
            return XCTWaiter.wait(for: [wait], timeout: seconds) == .completed
        }
        if !backInPlanner(4) && field.exists {
            if cancel.exists && cancel.isHittable {
                cancel.tap()
            } else if close.exists && close.isHittable {
                close.tap()
            } else {
                // A sheet can also be dismissed by dragging its top edge down.
                let bar = app.navigationBars.firstMatch
                bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
                    .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)))
            }
        }
        XCTAssertTrue(backInPlanner(10), "Picker still open or section planner inaccessible")
        XCTAssertFalse(app.buttons.matching(identifier: "sectionStop")
            .matching(NSPredicate(format: "label CONTAINS %@", "Where do you stop?")).firstMatch.exists)
        snap("plan-third-stop-cancelled")
    }

    /// F14 Lines tab: lines around you, a line's route with vehicles and a stop timetable;
    /// the station map with line shapes and live vehicles; sorting routes.
    func disabled_testF14LinesTabAndLiveMap() {
        // Demo location so Lines has nearby data even when the simulator GPS is cold.
        let app = launch(["PUBLIT_DEMO": "munich"])
        nudge(app)
        app.tab(3).tap()
        XCTAssertTrue(app.buttons["findLine"].waitForExistence(timeout: 10))
        app.buttons["findLine"].tap()
        XCTAssertTrue(app.navigationBars["Lines"].waitForExistence(timeout: 10))
        let row = app.buttons["lineRow"].firstMatch
        if !row.waitForExistence(timeout: timeout) { snap("lines-fail") }
        XCTAssertTrue(row.exists, "no lines nearby")
        sleep(1)
        snap("lines")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["lineDirection"].firstMatch.waitForExistence(timeout: timeout)
                      || app.descendants(matching: .any)["lineStop"].firstMatch.waitForExistence(timeout: 5), "line detail empty")
        sleep(5) // route shape and vehicles
        snap("line-detail")
        let stop = app.buttons["lineStop"].firstMatch
        if reveal(stop, in: app) {
            stop.tap()
            XCTAssertTrue(app.descendants(matching: .any)["lineTimetable"].firstMatch.waitForExistence(timeout: timeout), "no timetable")
            sleep(1)
            snap("line-timetable")
        }
        app.terminate()

        let map = launch()
        nudge(map)
        let mapButton = map.buttons["Station map"]
        XCTAssertTrue(mapButton.waitForExistence(timeout: 10))
        mapButton.tap()
        XCTAssertTrue(map.navigationBars["Stations"].waitForExistence(timeout: 10))
        sleep(12) // tiles, line shapes and the first vehicle positions
        snap("map-lines")
        map.terminate()

        let plan = launch(["PUBLIT_DEMO": "munich", "PUBLIT_TAB": "plan"])
        let routes = plan.buttons.matching(identifier: "routeRow")
        XCTAssertTrue(routes.firstMatch.waitForExistence(timeout: timeout), "no routes found")
        // Always in time order now; what fits best is marked instead.
        sleep(1)
        snap("plan-sorted")
    }

    /// F15 Tickets tab: empty state, the add sheet and the way back; the stop screen's labelled actions.
    func testF15TicketsTabAndStopActions() {
        let app = launch(["PUBLIT_TAB": "tickets"])
        nudge(app)
        XCTAssertTrue(app.navigationBars["Tickets"].waitForExistence(timeout: 10), "no Tickets tab")
        let add = app.buttons["addPass"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        snap("tickets-tab")
        // An empty page keeps clear of the live trip bar (#134): with a trip in the bar (an earlier
        // test saves one) and no tickets, the whole empty state stays above it.
        let bar = app.descendants(matching: .any)["liveTripBar"].firstMatch
        let emptyText = app.staticTexts.matching(NSPredicate(format: "label == %@", "PDF, image or Wallet pass")).firstMatch
        if bar.exists, emptyText.exists {
            let top = bar.frame.minY
            XCTAssertLessThanOrEqual(emptyText.frame.maxY, top, "the live trip bar covers the empty page's text")
            for button in app.buttons.matching(NSPredicate(format: "label == %@", "Add ticket")).allElementsBoundByIndex {
                XCTAssertLessThanOrEqual(button.frame.maxY, top, "the live trip bar covers the empty page's button")
            }
            // The place held for buying tickets sits under the empty state, also clear of the bar.
            let soon = app.descendants(matching: .any)["soonBanner"].firstMatch
            if soon.exists {
                XCTAssertLessThanOrEqual(soon.frame.maxY, top + 1, "the live trip bar covers the coming-soon banner")
            }
        }
        add.tap()
        XCTAssertTrue(app.buttons["importFile"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["importPhoto"].exists)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))

        app.tab(0).tap()
        let all = app.buttons["All departures"].firstMatch
        XCTAssertTrue(bringUp(all, in: app), "no link to all departures")   // clear of the live trip bar, see F13
        all.tap()
        XCTAssertTrue(app.buttons["routeHere"].waitForExistence(timeout: 10), "no labelled Route here action")
        XCTAssertTrue(app.buttons["routeFromHere"].exists, "no labelled Route from here action")
        sleep(2) // walking time
        snap("stop-actions")
    }
    /// F16 Real file handoff always requires explicit review before the source is stored.
    func testF16SharedTicketImport() {
        for kind in ["pdf", "image", "unique"] {
            let app = launch(["PUBLIT_IMPORT_SAMPLE": kind])
            let save = app.buttons["savePass"]
            let review = save.waitForExistence(timeout: 30)
            if kind == "image", !review {
                // Some simulator hosts cannot create a Vision inference context.
                let failed = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Try another")).firstMatch
                XCTAssertTrue(failed.waitForExistence(timeout: 3), "image OCR must fail gracefully")
                snap("shared-ticket-image-fallback")
                app.terminate()
                continue
            }
            XCTAssertTrue(review, "shared file must be reviewed: \(kind)")
            XCTAssertFalse(app.staticTexts["sharedTicketAdded"].exists, "must not auto-save")
            XCTAssertTrue(bringUp(app.buttons["mapTicketFields"], in: app), "document field mapping missing")
            snap("shared-ticket-review-\(kind)")
            save.tap()
            let card = app.buttons["passCard"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 10), "reviewed ticket not saved")
            card.tap()
            XCTAssertTrue(app.buttons["showOriginal"].waitForExistence(timeout: 10), "original missing")
            snap("shared-ticket-detail-\(kind)")
            app.terminate()
        }
        let ambiguous = launch(["PUBLIT_IMPORT_SAMPLE": "ambiguous"])
        XCTAssertTrue(ambiguous.buttons["ticketPage-0"].waitForExistence(timeout: 30), "multiple tickets need a page choice")
        snap("shared-ticket-pages")
        ambiguous.buttons["ticketPage-0"].tap()
        XCTAssertTrue(ambiguous.buttons["savePass"].waitForExistence(timeout: 30), "chosen page must be reviewed")
        ambiguous.terminate()
        let unknown = launch(["PUBLIT_IMPORT_SAMPLE": "unknown"])
        XCTAssertTrue(unknown.buttons["savePass"].waitForExistence(timeout: 30), "unknown file must go to review")
        XCTAssertFalse(unknown.staticTexts["sharedTicketAdded"].exists)
        snap("shared-ticket-review")
        unknown.buttons["Cancel"].firstMatch.tap()
    }

    /// F17 The field mapper is reachable from review and returns without persisting a draft.
    func testF17TicketFieldReview() {
        let app = launch(["PUBLIT_IMPORT_SAMPLE": "pdf"])
        XCTAssertTrue(app.buttons["savePass"].waitForExistence(timeout: 30))
        let mapping = app.buttons["mapTicketFields"]
        XCTAssertTrue(bringUp(mapping, in: app))
        mapping.tap()
        let text = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "ticketText-")).firstMatch
        if text.waitForExistence(timeout: 20) {
            XCTAssertTrue(reveal(text, in: app))
            text.tap()
            XCTAssertTrue(app.textFields["ticketMappingText"].exists || app.textViews["ticketMappingText"].exists)
            app.buttons["ticketField-title"].tap()
        } else {
            // PDF text import still works when the simulator's Vision engine is unavailable.
            XCTAssertTrue(app.buttons["Done"].exists)
        }
        snap("ticket-field-mapper")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["savePass"].exists)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertFalse(app.buttons["savePass"].exists)
    }

    /// F18 Far from any stop (Cavallino-Treporti, 3 km from the Punta Sabbioni ferry; nothing within 1.5 km):
    /// the board lists the ferries with distance and walking time and says they are far, instead of an empty board.
    func testF18FarStopIsShownWithWalk() throws {
        guard #available(iOS 16.4, *) else { throw XCTSkip("needs a simulated location") }
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 45.4560, longitude: 12.4600))
        defer { XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 48.13715, longitude: 11.57540)) }
        let app = launch()
        nudge(app)
        XCTAssertTrue(app.navigationBars["Nearby"].waitForExistence(timeout: 10))
        let note = app.descendants(matching: .any)["nearbyFarNote"]
        XCTAssertTrue(note.waitForExistence(timeout: timeout), "far stops not pointed out")
        XCTAssertTrue(note.label.contains("km"), note.label)
        XCTAssertTrue(app.descendants(matching: .any)["departureRow"].firstMatch.waitForExistence(timeout: 10),
                      "far departures not listed")
        XCTAssertFalse(app.staticTexts["No departures nearby"].exists)
        snap("nearby-far")
    }

    /// F19 Long press on the station map drops a pin with "Route here" and "Route from here", like Apple Maps.
    func testF19DropPinOnMap() {
        // Empty map under the finger: no station, vehicle or point-of-interest pins in central Munich
        // (CI's simulator location), which would open their own sheet instead of a dropped pin.
        let app = launch(defaults: ["mapStations": "NO", "mapVehicles": "NO", "mapPOI": "NO", "mapSharing": "NO"])
        nudge(app)
        let mapButton = app.buttons["Station map"]
        XCTAssertTrue(mapButton.waitForExistence(timeout: 10))
        mapButton.tap()
        XCTAssertTrue(app.navigationBars["Stations"].waitForExistence(timeout: 10))
        sleep(3) // tiles
        // In the upper half: the place sheet opens at half height while the finger is still down.
        // Pressed lower (0.6), the lift landed on the sheet's "Route here" and planned a route at once,
        // so the sheet was gone before the test looked for it (F19 failed in most runs until build 66).
        // A few empty spots: one can sit on a map label or catch the map still settling.
        var opened = false
        for spot in [CGVector(dx: 0.3, dy: 0.36), CGVector(dx: 0.72, dy: 0.32), CGVector(dx: 0.5, dy: 0.42)] where !opened {
            app.windows.firstMatch.coordinate(withNormalizedOffset: spot).press(forDuration: 0.8)
            opened = app.buttons["mapPlaceRoute"].waitForExistence(timeout: 6)
            if !opened, app.buttons["closeMapSelection"].exists { app.buttons["closeMapSelection"].tap(); sleep(1) }
        }
        if !opened { dump(app, "map-dropped-pin-fail") }
        XCTAssertTrue(opened, "no place sheet after long press")
        XCTAssertTrue(app.buttons["mapPlaceRouteFrom"].exists)
        snap("map-dropped-pin")
        app.buttons["mapPlaceRoute"].tap()
        XCTAssertTrue(app.navigationBars.element.waitForExistence(timeout: 10))
    }

    /// F20 A pasted Google Maps link in the destination search is the place it points to.
    func testF20PastedMapLinkIsAPlace() {
        let app = launch(["PUBLIT_TAB": "plan"])
        let to = app.buttons["endpoint-to"]
        XCTAssertTrue(to.waitForExistence(timeout: 10), "no To field in Plan")
        to.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        focus(field, in: app)
        // In pieces: one long typeText on a busy runner can drop or reorder keys.
        for part in ["https://", "www.google.com", "/maps/search/", "48.1351,+11.5820"] {
            field.typeText(part)
        }
        let hit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Place from the link'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 15),
                      "pasted map link not recognised; field: \(field.value as? String ?? "?")")
        snap("search-map-link")
    }
}

extension XCUIApplication {
    /// The tab at `index` (Nearby, Plan, Tickets, Saved). iPhone has a classic tab bar; iPad and the
    /// inner display of iPhone Duo show the floating tab bar at the top, whose items are not inside a
    /// `TabBar` element, so they are found by their title instead.
    func tab(_ index: Int) -> XCUIElement {
        if tabBars.firstMatch.exists { return tabBars.buttons.element(boundBy: index) }
        let titles = [["Nearby", "In der Nähe"], ["Plan", "Planen"], ["Tickets"], ["Saved", "Gespeichert"]][index]
        let match = NSPredicate(format: "label IN %@", titles)
        let button = buttons.matching(match).firstMatch
        return button.exists ? button : cells.matching(match).firstMatch
    }
}
