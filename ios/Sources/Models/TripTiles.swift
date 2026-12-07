// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The live trip as tiles, one per thing you do (Dec 2026, feedback on build 145): get to the first vehicle,
/// each ride, each change, arrive. A change is one tile (get off, walk across, wait for the next vehicle),
/// not "Get off at …" on the ride and the walk and the wait as three cards of their own; a ride is the ride
/// itself (line, where you are, where you get off). Citymapper, Transit and Google Maps step through a trip
/// the same way: one card per step, the map above it.
struct TripTile: Hashable, Sendable, Identifiable {
    enum Kind: Hashable, Sendable { case start, ride, change, arrive }

    let kind: Kind
    /// The guide's steps in this tile (indices into `TripGuide.steps`), in order. Never empty.
    let steps: [Int]
    /// The leg it is about: the ride's; for the start and a change the next ride's; for the arrival the last leg.
    let legIndex: Int

    var id: Int { steps[0] }

    /// The tiles of a trip. Rides stand alone; what lies between them (walks, waits) is one tile:
    /// before the first ride the start, between two rides a change, after the last the arrival.
    static func tiles(_ steps: [GuideStep]) -> [TripTile] {
        var out: [TripTile] = []
        var group: [Int] = []
        var hadRide = false
        func flush() {
            guard let last = group.last else { return }
            let kind: Kind = steps[last].kind == .arrive ? .arrive : hadRide ? .change : .start
            out.append(TripTile(kind: kind, steps: group, legIndex: steps[last].legIndex))
            group = []
        }
        for (i, step) in steps.enumerated() {
            if step.kind == .ride {
                flush()
                out.append(TripTile(kind: .ride, steps: [i], legIndex: step.legIndex))
                hadRide = true
            } else {
                group.append(i)
            }
        }
        flush()
        return out
    }

    /// The tile that holds a step.
    static func index(of step: Int, in tiles: [TripTile]) -> Int? {
        tiles.firstIndex { $0.steps.contains(step) }
    }

    /// The step a tile opens on: the one you are on when it is in the tile, else its first.
    func step(live: Int) -> Int {
        steps.contains(live) ? live : steps[0]
    }
}
