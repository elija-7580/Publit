// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Refused requests (HTTP 400): the reason in diagnostics without places or times, known cases in words.
final class ServerErrorTests: XCTestCase {
    func testDiagnosticReasonDropsIdsAndTimes() {
        let time = TransitousClient.diagnosticReason("query time 2026-01-01 10:00 is outside of loaded timetable window [2026-11-09 00:00, 2027-12-10 00:00[")
        XCTAssertFalse(time.contains("2026"))
        XCTAssertTrue(time.contains("outside of loaded timetable window"))
        let stop = TransitousClient.diagnosticReason("Could not find timetable location \"at-PTA_at:49:1320:0:5\"")
        XCTAssertEqual(stop, "Could not find timetable location \"…\"")
        let param = TransitousClient.diagnosticReason("parameter \"time\": failed to parse timestamp \"2026-12-11T11:00:00 01:00\"")
        XCTAssertEqual(param, "parameter <time>: failed to parse timestamp \"…\"")
        let name = TransitousClient.diagnosticReason("Could not find timetable location \"Wien Hbf\"")
        XCTAssertEqual(name, "Could not find timetable location \"…\"")
    }

    func testKnownRefusals() {
        XCTAssertTrue(TransitousClient.isOutsideTimetable("query time 2026-01-01 10:00 is outside of loaded timetable window [a, b["))
        XCTAssertTrue(TransitousClient.isBadPageCursor(APIError(message: "invalid page cursor x, separator '|' not found")))
        XCTAssertFalse(TransitousClient.isBadPageCursor(APIError(message: "HTTP 500")))
    }
}
