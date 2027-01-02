// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Dispatch

// The app's larger model types aren't needed by the CLI. All rows specify minTransfer.
struct LatLon { let lat: Double; let lon: Double }
enum TransferTime { static let minimumMinutes = 2 }

enum InputError: Error { case arguments, badQuery }

let args = CommandLine.arguments
guard args.count == 2 || (args.count == 3 && ["--list", "--full-list"].contains(args[2])) else { throw InputError.arguments }
let pack = try OfflinePack(url: URL(fileURLWithPath: args[1]))
try pack.check()
let router = OfflineRouter(pack: pack)

// No access walk or parent expansion: the comparison is between exact GTFS stop IDs.
func access(_ field: Substring) throws -> [OfflineRouter.Access] {
    guard let bytes = Data(base64Encoded: String(field)), let id = String(data: bytes, encoding: .utf8), !id.isEmpty
    else { throw InputError.badQuery }
    return pack.stops(id: id).filter { pack.string(pack.stopId[$0]) == id }
        .map { OfflineRouter.Access(stop: $0, seconds: 0, metres: 0) }
}

func ride(_ r: OfflineRouter.Ride) -> [String: Any] {
    let line = Int(pack.patternRoute[r.pattern])
    let calls = (r.board...r.alight).map { position -> [Any] in
        let i = Int(pack.patternStops[r.pattern]) + position
        let at = OfflineRouter.Ride(pattern: r.pattern, trip: r.trip, day: r.day, board: position, alight: position)
        return [pack.string(pack.stopId[Int(pack.callStop[i])]), router.arrival(at), router.departure(at), Int(pack.callFlags[i])]
    }
    return ["day": r.day, "short": pack.string(pack.routeShort[line]), "long": pack.string(pack.routeLong[line]),
            "name": pack.string(pack.tripName[r.trip]), "calls": calls]
}

while let row = readLine() {
    let fields = row.split(separator: "\t", omittingEmptySubsequences: false)
    guard fields.count == 6, let time = Int(fields[2]), fields[3] == "0" || fields[3] == "1",
          let change = Int(fields[4]), change >= 0, let limit = Int(fields[5]), limit >= 0 else { throw InputError.badQuery }
    let start = DispatchTime.now().uptimeNanoseconds
    let query = try OfflineRouter.Query(from: access(fields[0]), to: access(fields[1]), time: time,
                                        arriveBy: fields[3] == "1", maxTransfers: limit, minTransfer: change)
    let hits = args.count == 3 ? router.list(query, patience: args[2] == "--list" ? 3 : 3600).journeys : router.search(query)
    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
    let journeys = hits.map { j -> [String: Any] in
        ["departure": j.departure, "arrival": j.arrival, "rides": j.rides.map(ride)]
    }
    let missing = query.from.isEmpty || query.to.isEmpty
    var data = try JSONSerialization.data(withJSONObject: ["ms": ms, "journeys": journeys, "missing_stops": missing])
    data.append(0x0a)
    FileHandle.standardOutput.write(data)
}
