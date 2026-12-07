// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class TripTilesTests: XCTestCase {
    private func step(_ kind: GuideStep.Kind, _ leg: Int) -> GuideStep { GuideStep(kind: kind, legIndex: leg) }

    /// Walk, U1, walk across, U4, walk: start, ride, change, ride, arrive. The change is one tile.
    func testRideChangeRide() {
        let steps = [step(.walk, 0), step(.wait, 1), step(.ride, 1), step(.walk, 2), step(.wait, 3), step(.ride, 3),
                     step(.walk, 4), step(.arrive, 4)]
        let tiles = TripTile.tiles(steps)
        XCTAssertEqual(tiles.map(\.kind), [.start, .ride, .change, .ride, .arrive])
        XCTAssertEqual(tiles.map(\.steps), [[0, 1], [2], [3, 4], [5], [6, 7]])
        XCTAssertEqual(tiles.map(\.legIndex), [1, 1, 3, 3, 4])
        XCTAssertEqual(TripTile.index(of: 4, in: tiles), 2)
        XCTAssertEqual(tiles[2].step(live: 4), 4, "on the tile you are on, the step you are on")
        XCTAssertEqual(tiles[2].step(live: 1), 3, "a tile ahead opens on its first step")
    }

    /// A change on the same platform has no walk: the wait alone is the change.
    func testChangeWithoutWalkAndStartAtTheStop() {
        let steps = [step(.wait, 0), step(.ride, 0), step(.wait, 1), step(.ride, 1), step(.arrive, 1)]
        let tiles = TripTile.tiles(steps)
        XCTAssertEqual(tiles.map(\.kind), [.start, .ride, .change, .ride, .arrive])
        XCTAssertEqual(tiles.map(\.steps), [[0], [1], [2], [3], [4]])
    }

    func testWalkOnly() {
        let tiles = TripTile.tiles([step(.walk, 0), step(.arrive, 0)])
        XCTAssertEqual(tiles.map(\.kind), [.arrive])
        XCTAssertEqual(tiles.first?.steps, [0, 1])
    }
}
