// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import UIKit
import XCTest

/// Native windows, real tab hierarchy. In particular do not launch PresentationSampleView
/// for the detail test: that would remove the live-bar host and the tab safe area.
final class LayoutMatrixTests: XCTestCase {
    private let app = XCUIApplication()
    private let device = ProcessInfo.processInfo.environment["LAYOUT_CASE"] ?? ""
    private struct Report: Decodable {
        let window: [CGFloat]
        let frames: [String: [CGFloat]]
        let gaps: [[CGFloat]]
        let rtl, ax5: Bool
        let textCount: Int
        let wraps: [[Int]]
        func frame(_ key: String) -> CGRect? {
            guard let f = frames[key], f.count == 4 else { return nil }
            return CGRect(x: f[0], y: f[1], width: f[2], height: f[3])
        }
    }

    override func setUpWithError() throws {
        try XCTSkipIf(device.isEmpty, "Run from UI audit with LAYOUT_CASE")
        continueAfterFailure = true
    }

    func testMainScreens() throws {
        executionTimeAllowance = 2400
        let tablet = device == "ipad"
        let windows = tablet ? ["ipad-portrait", "ipad-landscape", "ipad-split"] : [device]
        defer { if tablet { XCUIDevice.shared.orientation = .portrait } }
        for kind in windows {
            if tablet { XCUIDevice.shared.orientation = kind == "ipad-portrait" ? .portrait : .landscapeLeft }
            // Complementary pairs per size, all four language/size combinations at
            // the two critical wide sizes. Each factor occurs at each size.
            var profiles = [(false, false, false), (true, true, true)]
            if ["duo-landscape", "ipad-portrait"].contains(kind) {
                profiles = [(false, false, false), (true, true, false), (false, true, true), (true, false, true)]
            } else if ["large", "duo-portrait", "ipad-landscape"].contains(kind) {
                profiles = [(true, false, true), (false, true, false)]
            }
            for (index, profile) in profiles.enumerated() {
                let (arabic, ax5, active) = profile
                var screens = ["plan", "nearby", "tickets", "saved", "route", "settings"]
                // Plan and route on every iPad profile. Alternate the remaining screens
                // across complementary profiles at each size, including split width.
                if tablet {
                    screens = ["plan", "route"]
                    if index == 0 { screens += ["nearby", "settings"] }
                    if index == 1 { screens += ["tickets", "saved"] }
                }
                if active { screens.append("live") }
                for screen in screens {
                    let language = arabic ? "ar" : "de"
                    let name = "\(kind)-\(language)-\(ax5 ? "ax5" : "default")-\(active ? "on" : "off")-\(screen)"
                    XCTContext.runActivity(named: name) { _ in
                        do { try measure(kind, screen, language, ax5, active, name) }
                        catch { XCTFail("\(name): \(error)") }
                    }
                }
            }
        }
    }

    private func measure(_ kind: String, _ screen: String, _ lang: String, _ ax: Bool,
                         _ active: Bool, _ name: String) throws {
        let size: UIContentSizeCategory = ax ? .accessibilityExtraExtraExtraLarge : .large
        app.launchArguments = ["-onboardingDone", "YES", "-wishesHintShown", "YES", "-tourDone", "YES",
                               "-publitNoticesOff", "YES", "-whatsNewBuild", "999999",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "de" ? "de_AT" : "ar_SA",
                               "-UIPreferredContentSizeCategoryName", size.rawValue]
        app.launchEnvironment = ["PUBLIT_LAYOUT": "1", "PUBLIT_LAYOUT_SCREEN": screen, "PUBLIT_LAYOUT_ID": name,
                                 "PUBLIT_LAYOUT_LIVE": active ? "1" : "0", "PUBLIT_UI_DARK": "1",
                                 "PUBLIT_LAYOUT_SPLIT": kind == "ipad-split" ? "1" : "0",
                                 "PUBLIT_TAB": ["nearby", "tickets", "saved"].contains(screen) ? screen : "plan"]
        app.launch()
        defer { app.terminate() }
        let ready = app.descendants(matching: .any)["layout.ready"].firstMatch
        guard ready.waitForExistence(timeout: 20) else {
            save(name)
            XCTFail("No hierarchy reading for \(name)")
            return
        }
        let reading = ready.label
        save(name, report: reading)
        let r = try JSONDecoder().decode(Report.self, from: Data(reading.utf8))
        XCTAssertEqual(r.rtl, lang == "ar", name)
        XCTAssertEqual(r.ax5, ax, name)
        XCTAssertGreaterThan(r.textCount, 0, "No rendered text sampled on \(name)")
        XCTAssertTrue(r.wraps.isEmpty, "Short consecutive lines on \(name): \(r.wraps)")
        let w = r.window[0], h = r.window[1]
        if kind.contains("landscape") || kind == "ipad-split" { XCTAssertGreaterThan(w, h, name) }
        if kind.contains("portrait") { XCTAssertLessThan(w, h, name) }
        if kind == "duo-closed" { XCTAssertLessThan(w, 500, name) }
        if kind.hasPrefix("duo-"), kind != "duo-closed" { XCTAssertGreaterThan(min(w, h), 600, name) }
        let root = try XCTUnwrap(r.frame("root") ?? (screen == "live" ? CGRect(x: 0, y: 0, width: w, height: h) : nil), name)
        if kind == "ipad-split", screen != "live" { XCTAssertEqual(root.width, 507, accuracy: 1) }
        let wide = ["duo-landscape", "ipad-portrait", "ipad-landscape"].contains(kind) || (kind == "ipad-split" && screen == "live")
        let mapTab = ["plan", "nearby", "route"].contains(screen)
        if mapTab { XCTAssertEqual(r.frame("panel") != nil, wide, name) }
        let box: CGRect
        if screen == "settings" {
            box = try XCTUnwrap(r.frame("settings"), name)
        } else if screen == "live" {
            XCTAssertEqual(r.frame("guide") != nil, wide, name)
            box = r.frame("guide") ?? root
        } else if wide {
            box = try XCTUnwrap(r.frame(mapTab ? "panel" : "column"), name)
            XCTAssertGreaterThanOrEqual(box.width, mapTab ? 340 : 300, name)
        } else {
            box = root
        }
        if mapTab || screen == "saved" || screen == "settings" {
            XCTAssertFalse(r.gaps.isEmpty, "No visible list cells on \(name)")
            for gap in r.gaps {
                // Both sides independently. A centered but narrow column would also fail.
                XCTAssertLessThanOrEqual(max(abs(gap[0]), abs(gap[1])), 32, name)
                // On the outer Duo display UIKit places the card flush with
                // the physical status strip, leaving only the opposite system gutter.
                if kind == "duo-closed" {
                    XCTAssertGreaterThanOrEqual(min(gap[0], gap[1]), -1, name)
                    XCTAssertLessThanOrEqual(abs(gap[0] - gap[1]), 21, name)
                } else {
                    XCTAssertEqual(gap[0], gap[1], accuracy: 4, name)
                }
            }
        }
        func fills(_ frame: CGRect, _ inset: CGFloat) {
            XCTAssertEqual(frame.midX, box.midX, accuracy: kind == "duo-closed" && inset > 0 ? 11 : 3, name)
            XCTAssertGreaterThanOrEqual(frame.width, box.width - 2 * inset, name)
            XCTAssertLessThanOrEqual(frame.width, box.width + 1, name)
        }
        if screen == "plan" { fills(try XCTUnwrap(r.frame("journey"), name), 44) }
        if screen == "live", wide { fills(try XCTUnwrap(r.frame("stages"), name), 16) }
        if screen == "route" { fills(try XCTUnwrap(r.frame("actions"), name), 1) }
        if screen == "tickets", !ax {
            let banner = app.descendants(matching: .any)["soonBanner"].firstMatch
            XCTAssertTrue(banner.exists, name)
            if banner.exists { fills(banner.frame, 32) }
        }
        let snapshot = try app.snapshot()
        var buttons = [XCUIElementSnapshot]()
        var tabs = [CGRect]()
        var cells = [XCUIElementSnapshot]()
        func visit(_ node: XCUIElementSnapshot) {
            if node.elementType == .tabBar, !node.frame.isEmpty { tabs.append(node.frame) }
            if node.elementType == .button { buttons.append(node) }
            if node.elementType == .cell { cells.append(node) }
            node.children.forEach(visit)
        }
        visit(snapshot)
        // The floating iPad tab strip has individual buttons, no AXTabBar.
        if tabs.isEmpty {
            let names = ["In der Nähe", "Planen", "Tickets", "Gespeichert", "القريب", "التخطيط", "التذاكر", "المحفوظة"]
            tabs = (buttons + cells).filter { names.contains($0.label) && !$0.frame.isEmpty }.map(\.frame)
        }
        let modal = screen == "settings" || screen == "live"
        let bar = modal ? nil : r.frame("live")
        if !modal {
            XCTAssertFalse(tabs.isEmpty, "Missing tab strip \(name)")
            XCTAssertEqual(bar != nil, active, name)
            if let bar { for tab in tabs { XCTAssertFalse(tab.intersects(bar), name) } }
        }
        let pinned = ["saveTrip", "addToCalendar", "startTrip", "shareArrival", "leaveReminder",
                      "endTrip", "jumpToRecommended", "addFirstTicket", "minimizeTrip"]
        if screen == "route" {
            for id in pinned.prefix(5) {
                XCTAssertTrue(buttons.contains { $0.identifier == id }, "Missing \(id) on \(name)")
            }
        }
        if screen == "tickets" { XCTAssertTrue(buttons.contains { $0.identifier == "addFirstTicket" }, name) }
        if screen == "plan" { XCTAssertTrue(buttons.contains { $0.identifier == "endpoint-to" }, name) }
        if screen == "nearby" { XCTAssertTrue(buttons.contains { $0.identifier == "whereToNow" }, name) }
        if screen == "live" { XCTAssertTrue(buttons.contains { $0.identifier == "minimizeTrip" }, name) }
        // Scrollable rows can pass behind the pinned surfaces.
        let actions = modal ? nil : r.frame("actions")
        if let actions, !modal, screen == "route" || screen == "tickets" {
            let visible = actions.insetBy(dx: 0.5, dy: 0.5)
            if let bar { XCTAssertFalse(visible.intersects(bar), "Pinned area intersects the live bar on \(name)") }
            for tab in tabs { XCTAssertFalse(visible.intersects(tab), "Pinned area intersects tabs on \(name)") }
        }
        for key in buttons {
            let f = key.frame
            guard pinned.contains(key.identifier) else { continue }
            let reason = "\(name) \(key.identifier) \(f)"
            XCTAssertFalse(f.isEmpty, reason)
            XCTAssertTrue(CGRect(x: 0, y: 0, width: w, height: h).insetBy(dx: -1, dy: -1).contains(f), reason)
            if let bar { XCTAssertFalse(bar.intersects(f.insetBy(dx: 0, dy: 0.5)), reason) }
            if !modal { for tab in tabs { XCTAssertFalse(tab.intersects(f), reason) } }
            if screen == "route" || key.identifier == "addFirstTicket" {
                XCTAssertTrue(box.insetBy(dx: -1, dy: -1).contains(f), reason)
            }
        }
        if kind == "ipad-portrait", screen == "route", active, ax {
            rotateWithLiveBar(name)
        }
    }

    /// The iPhone 15 Pro replays the taps, but its window stays portrait. On iPad
    /// rotate the already pushed detail while both bars are visible. Read new
    /// screen coordinates after each transition, not the initial JSON sample.
    private func rotateWithLiveBar(_ name: String) {
        checkTargets(name + "-initial")
        for orientation: UIDeviceOrientation in [.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            let changed = NSPredicate { _, _ in
                let frame = self.app.windows.firstMatch.frame
                return orientation == .portrait ? frame.height > frame.width : frame.width > frame.height
            }
            let wait = XCTNSPredicateExpectation(predicate: changed, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 15), .completed, name)
            let phase = name + (orientation == .portrait ? "-restored" : "-rotated")
            checkTargets(phase)
            save(phase)
        }
    }

    private func checkTargets(_ phase: String) {
        let window = app.windows.firstMatch.frame
        let live = app.descendants(matching: .any)["liveTripBar"].firstMatch
        let end = app.buttons["liveTripBarEnd"].firstMatch
        guard live.waitForExistence(timeout: 10), end.exists else { return XCTFail(phase) }
        let bar = live.frame.union(end.frame)
        let top = bar.minY - 10
        let snapshot = try? app.snapshot()
        for id in ["saveTrip", "addToCalendar", "startTrip", "shareArrival", "leaveReminder"] {
            let key = app.buttons[id].firstMatch
            guard key.exists else { XCTFail("\(phase) missing \(id)"); continue }
            let frame = key.frame
            let hit = key.isHittable
            let info = "\(phase) \(id) \(frame) enabled=\(key.isEnabled) hittable=\(hit) window=\(window) bar=\(bar)"
            print("LAYOUT \(info)")
            if !hit {
                var covering = [String]()
                func trace(_ node: XCUIElementSnapshot) {
                    if node.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) {
                        covering.append("\(node.elementType.rawValue)-\(node.identifier.prefix(40)) \(node.frame)")
                    }
                    node.children.forEach(trace)
                }
                if let snapshot { trace(snapshot) }
                let predicate = NSPredicate { _, _ in key.exists && key.isHittable }
                let wait = XCTNSPredicateExpectation(predicate: predicate, object: nil)
                let recovered = XCTWaiter.wait(for: [wait], timeout: 5) == .completed
                print("LAYOUT \(phase) \(id) recovered=\(recovered) covering=\(covering)")
            }
            XCTAssertTrue(hit, info)
            XCTAssertTrue(window.contains(frame) && !frame.isEmpty, info)
            XCTAssertLessThanOrEqual(frame.maxY, top + 1, info)
        }
    }

    private func save(_ name: String, report: String? = nil) {
        guard let home = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else { return }
        let folder = URL(fileURLWithPath: home).appendingPathComponent("publit-shots")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try report?.write(to: folder.appendingPathComponent(name + ".json"), atomically: true, encoding: .utf8)
            let window = app.windows.firstMatch.frame
            func error(_ shot: XCUIScreenshot) -> CGFloat {
                let size = shot.image.size
                return abs(size.width / size.height - window.width / window.height)
            }
            let shot = XCUIScreen.screens.map { $0.screenshot() }.min { error($0) < error($1) }
            try XCTUnwrap(shot).pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
        } catch { XCTFail("Could not save \(name): \(error)") }
    }
}
