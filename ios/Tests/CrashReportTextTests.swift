// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class CrashReportTextTests: XCTestCase {
    func testWebAddressIsCutToHost() {
        XCTAssertEqual(CrashReportText.clean("loaded https://api.example.com/v1/stops?key=abc now"),
                       "loaded api.example.com now")
    }

    func testEmailAddressIsReplaced() {
        XCTAssertEqual(CrashReportText.clean("mail anna.b@example.com now"), "mail [email] now")
    }

    func testCoordinatePairIsReplaced() {
        XCTAssertEqual(CrashReportText.clean("at 45.81321, 15.97771 ok"), "at [coordinates] ok")
    }

    func testShortDecimalsAreKept() {
        XCTAssertEqual(CrashReportText.clean("build 1.3 value 12.5"), "build 1.3 value 12.5")
    }

    func testFilePathsAreReplaced() {
        XCTAssertEqual(CrashReportText.clean("at /var/containers/Bundle/Publit.app/Publit ok"), "at [path] ok")
        XCTAssertEqual(CrashReportText.clean("file /Users/matej/x.txt ok"), "file [path] ok")
    }

    func testIdentifiersAreReplaced() {
        XCTAssertEqual(CrashReportText.clean("id 3F2504E0-4F89-11D3-9A0C-0305E82C3301 end"), "id [id] end")
        XCTAssertEqual(CrashReportText.clean("key 0123456789abcdef0123456789abcdef end"), "key [id] end")
    }

    func testExceptionAndStackFramesStayReadable() {
        let text = "Exception EXC_BAD_ACCESS code 1 signal 11\nReason: bad memory\n    Publit  renderRoute + 42"
        XCTAssertEqual(CrashReportText.clean(text), text)
    }

    func testTextIsCappedAt4000Characters() {
        let long = String(repeating: "a", count: 5000)
        XCTAssertEqual(CrashReportText.clean(long).count, 4000)
    }
}
