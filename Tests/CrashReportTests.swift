// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
import Foundation
@testable import Publit

/// Crash reports and "Report a problem" to Publit's server: the choice, the text (no identifiers) and the request body.
final class CrashReportTests: XCTestCase {
    private let what = """
    iOS recorded a crash in build 156 (iPhone OS 17.2 (21C62)). Exception 1 code 0 signal 6
    NSInvalidArgumentException: request https://api.example.org/plan?fromPlace=45.81234,15.97765&toPlace=lat=45.80123 failed for rider@example.com, id 123e4567-e89b-12d3-a456-426614174000 from 192.168.1.20
    """
    private let stack = "Call stack:\n    Publit  PlanModel.search() + 120\n"

    private func report() -> String {
        CrashReportText.compose(appVersion: "1.3 (156)", os: "iPhone OS 17.2 (21C62)", device: "iPhone15,2", what: what, stack: stack)
    }

    func testNothingIsSentBeforeTheRiderChose() {
        XCTAssertEqual(CrashReportPolicy.onLaunch(.unasked, pending: 1), .ask)
        XCTAssertEqual(CrashReportPolicy.onLaunch(.unasked, pending: 0), .nothing)
        XCTAssertEqual(CrashReportPolicy.onLaunch(.send, pending: 3), .send)
        XCTAssertEqual(CrashReportPolicy.onLaunch(.dontSend, pending: 2), .delete)
        XCTAssertEqual(CrashReportPolicy.onLaunch(.send, pending: 0), .nothing)
        XCTAssertEqual(CrashReportPolicy.afterChoice(.send), .send)
        XCTAssertEqual(CrashReportPolicy.afterChoice(.dontSend), .delete)
        XCTAssertEqual(CrashReportPolicy.afterChoice(.unasked), .nothing)
    }

    func testTheChoiceIsReadBack() {
        XCTAssertEqual(CrashChoice.from(nil), .unasked)
        XCTAssertEqual(CrashChoice.from(""), .unasked)
        XCTAssertEqual(CrashChoice.from("something"), .unasked)
        XCTAssertEqual(CrashChoice.from(CrashChoice.send.rawValue), .send)
        XCTAssertEqual(CrashChoice.from(CrashChoice.dontSend.rawValue), .dontSend)
    }

    func testEachReportIsSentOnceAndAFailureKeepsTheRest() async {
        var deleted: [String] = []
        let sent = await CrashReportPolicy.sendEach(["a", "b", "c"], send: { $0 != "b" }, delete: { deleted.append($0) })
        XCTAssertEqual(sent, 1)
        XCTAssertEqual(deleted, ["a"])
    }

    func testTheReportHoldsVersionsAndDeviceButNoPlaceAddressOrId() {
        let text = report()
        XCTAssertTrue(text.hasPrefix("Publit 1.3 (156) · iPhone OS 17.2 (21C62) · iPhone15,2\n"))
        XCTAssertTrue(text.contains("Publit  PlanModel.search() + 120"))
        XCTAssertTrue(text.contains("https://api.example.org/…"))
        for secret in ["45.81234", "15.97765", "45.80123", "fromPlace=", "rider@example.com", "123e4567", "192.168.1.20"] {
            XCTAssertFalse(text.contains(secret), secret)
        }
        XCTAssertLessThanOrEqual(text.utf16.count, Feedback.messageMax)
        XCTAssertEqual(CrashReportText.subject(text), "iOS recorded a crash in build 156 (iPhone OS 17.2 (21C62)). Exception 1 code 0 signal 6")
    }

    func testStepsBelowTheMarkerAreNeverSent() {
        let saved = report() + "\n\n" + CrashReportText.stepsMarker + "\n10:00 Plan"
        XCTAssertEqual(CrashReportText.forSending(saved), report())
    }

    func testALongReportIsCutToTheServersCap() {
        let long = CrashReportText.compose(appVersion: "1", os: "iOS", device: "iPhone", what: "x", stack: String(repeating: "frame\n", count: 5000))
        XCTAssertLessThanOrEqual(long.utf16.count, Feedback.messageMax)
        XCTAssertLessThanOrEqual(CrashReportText.subject("Publit\n\n" + String(repeating: "y", count: 500)).count, Feedback.subjectMax)
        XCTAssertEqual(Feedback.clip("aaa🚋", 4), "aaa")
        XCTAssertEqual(Feedback.clip("aaa🚋", 5), "aaa🚋")
    }

    func testAtMostFiveReportsAreKeptAndTheOldestGoFirst() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("crash-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CrashReportStore(directory: dir)
        for i in 1...7 { try store.save("report \(i)", at: Date(timeIntervalSince1970: 1 + Double(i) / 1000)) }
        XCTAssertEqual(store.count, 5)
        XCTAssertEqual(store.all().compactMap(store.read), ["report 3", "report 4", "report 5", "report 6", "report 7"])
        store.deleteAll()
        XCTAssertEqual(store.count, 0)
    }

    @MainActor
    func testTheQuestionComesOnceAndDontSendDeletes() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("crash-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let suite = "crash-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CrashReportStore(directory: dir)
        let outbox = CrashReportOutbox(store: store, defaults: defaults)
        outbox.reconcile()
        XCTAssertFalse(outbox.asking, "no report, no question")
        outbox.add([report()])
        XCTAssertTrue(outbox.asking)
        XCTAssertEqual(outbox.pending, 1)
        outbox.choose(.dontSend)
        XCTAssertFalse(outbox.asking)
        XCTAssertEqual(store.count, 0)
        XCTAssertEqual(CrashChoice.from(defaults.string(forKey: CrashChoice.defaultsKey)), .dontSend)
        outbox.add([report()])
        XCTAssertFalse(outbox.asking, "asked once")
        XCTAssertEqual(store.count, 0, "not allowed: deleted, never sent")
    }

    func testTheCrashBodyIsCategoryCrashWithoutEmailOrStation() throws {
        let body = Feedback.crash(report() + "\n\n" + CrashReportText.stepsMarker + "\nstep", appVersion: "1.3 (156)")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["message", "subject", "category", "appVersion", "platform"])
        XCTAssertEqual(json["category"] as? String, "Crash")
        XCTAssertEqual(json["platform"] as? String, "iOS")
        XCTAssertEqual(json["appVersion"] as? String, "1.3 (156)")
        XCTAssertFalse((json["message"] as? String ?? "").contains("step"))
    }

    func testAProblemIsTheRidersWordsOnly() throws {
        XCTAssertNil(Feedback.problem("  \n ", appVersion: "1"))
        let body = try XCTUnwrap(Feedback.problem("  The map is empty.  ", appVersion: "1.3 (156)"))
        XCTAssertEqual(body, FeedbackBody(message: "The map is empty.", category: "Problem", appVersion: "1.3 (156)", platform: "iOS"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["message", "category", "appVersion", "platform"])
        XCTAssertEqual(Feedback.problem(String(repeating: "a", count: 5000), appVersion: "1")?.message.count, Feedback.messageMax)
        XCTAssertEqual(Feedback.appVersion(version: "1.3", build: "156"), "1.3 (156)")
    }
}
