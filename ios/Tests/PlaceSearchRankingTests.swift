// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// The place search shows the map's hits in the map's order (owner, 2026-12-09).
final class PlaceSearchRankingTests: XCTestCase {
    private func match(_ id: String, _ name: String, type: String = "STOP") throws -> GeocodeMatch {
        let o: [String: Any] = ["type": type, "name": name, "id": id, "lat": 48.2, "lon": 16.37, "areas": [] as [Any]]
        return try JSONDecoder().decode(GeocodeMatch.self, from: JSONSerialization.data(withJSONObject: o))
    }

    func testTheMapsOrderIsKept() throws {
        let found = [try match("a", "Westbahnstraße", type: "ADDRESS"), try match("s1", "Wien Westbahnhof"),
                     try match("p", "Westbahnhof Shopping", type: "PLACE")]
        XCTAssertEqual(PlaceSearchRanking.list(found, scope: .all).map(\.id), ["m|a", "m|s1", "m|p"])
    }

    func testStopsScopeKeepsStopsOnly() throws {
        let found = [try match("a", "Karlsplatz", type: "ADDRESS"), try match("s", "Karlsplatz")]
        XCTAssertEqual(PlaceSearchRanking.list(found, scope: .stops).map(\.id), ["m|s"])
    }

    func testEachPlaceOnceAndAtMostTheLimit() throws {
        let one = try match("r", "Ring")
        XCTAssertEqual(PlaceSearchRanking.list([one, one], scope: .all).count, 1)
        let many = try (0..<40).map { try match("r\($0)", "Ring \($0)") }
        XCTAssertEqual(PlaceSearchRanking.list(many, scope: .all).count, PlaceSearchRanking.limit)
    }
}
