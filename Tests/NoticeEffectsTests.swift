// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
import Foundation
@testable import Publit

/// The map's notice layer (`notices/effects`, UI rework step 9): stops become pins with the notice's own words; trips (lines)
/// are not drawn; hidden text is never shown; the cap is reported.
final class NoticeEffectsTests: XCTestCase {
    private func decode(_ json: String) throws -> NoticeEffects {
        let wire = try JSONDecoder().decode(TransitGraphMapping.NoticeEffectsWire.self, from: Data(json.utf8))
        return TransitGraphMapping.noticeEffects(wire)
    }

    func testStopBecomesPinWithTheNoticesWords() throws {
        let result = try decode("""
        {"type":"FeatureCollection","truncated":true,"features":[
          {"type":"Feature","geometry":{"type":"Point","coordinates":[15.977,45.813]},
           "properties":{"kind":"skipped-stop","effect":"stop-closed","stationId":42,"name":"TRG BANA JELAČIĆA",
                         "operatorName":"ZET","header":"Stop closed","quote":"The stop is closed until Friday.",
                         "noticeDate":"2026-12-09","url":"https://example.org/notice","textHidden":false,"readByAi":true}},
          {"type":"Feature","geometry":{"type":"LineString","coordinates":[[15.9,45.8],[16.0,45.9]]},
           "properties":{"kind":"added-trip","header":"Extra trips"}}
        ]}
        """)
        XCTAssertTrue(result.truncated)
        XCTAssertEqual(result.pins.count, 1)
        let pin = try XCTUnwrap(result.pins.first)
        XCTAssertEqual(pin.stationId, 42)
        XCTAssertEqual(pin.stopName, "TRG BANA JELAČIĆA")
        XCTAssertEqual(pin.coordinate.lat, 45.813, accuracy: 0.0001)
        XCTAssertEqual(pin.coordinate.lon, 15.977, accuracy: 0.0001)
        XCTAssertEqual(pin.note.title, "Stop closed")
        XCTAssertTrue(pin.note.text.contains("The stop is closed until Friday."))
        XCTAssertTrue(pin.note.ai)
        XCTAssertEqual(pin.note.url, "https://example.org/notice")
        XCTAssertEqual(pin.note.source, "ZET")
    }

    func testHiddenTextIsNotShown() throws {
        let result = try decode("""
        {"features":[{"geometry":{"type":"Point","coordinates":[15.9,45.8]},
          "properties":{"effect":"stop-closed","header":"Secret","quote":"Hidden words","textHidden":true}}]}
        """)
        let pin = try XCTUnwrap(result.pins.first)
        XCTAssertNotEqual(pin.note.title, "Secret")
        XCTAssertEqual(pin.note.text, "")
        XCTAssertFalse(result.truncated)
    }

    func testEmptyAnswerIsNoPins() throws {
        let result = try decode("{}")
        XCTAssertTrue(result.pins.isEmpty)
        XCTAssertFalse(result.truncated)
    }
}
