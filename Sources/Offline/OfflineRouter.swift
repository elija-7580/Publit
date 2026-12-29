// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Plans routes in an `OfflinePack`, without a network: RAPTOR (Delling, Pajor, Werneck: "Round-Based Public Transit
/// Routing"), one round per ride. A search by arrival runs the same way with time turned round.
/// Scheduled times only; walks are straight lines with a detour factor, because the file holds no streets.
struct OfflineRouter {
    let pack: OfflinePack

    /// A stop reached on foot from the start, or from which the destination is reached on foot.
    struct Access: Sendable {
        let stop: Int
        let seconds: Int
        let metres: Double
    }

    struct Query: Sendable {
        var from: [Access]
        var to: [Access]
        /// Seconds since 1970: leaving from (or, `arriveBy`, arriving until) then.
        var time: Int
        var arriveBy = false
        var maxTransfers = 6
        /// Allowed modes by their place in `OfflinePack.modes`; nil = all.
        var modes: Set<UInt8>? = nil
        /// Seconds between getting off and the next ride, at least (`TransferTime`).
        var minTransfer = TransferTime.minimumMinutes * 60
        /// Seconds of walking per metre as the crow flies.
        var pace = OfflineRouter.pace(speed: nil)
        /// Only journeys that are over this many seconds after the time asked (searching by arrival: begin before it).
        var within: Int? = nil
    }

    /// A ride: a trip of a pattern on a day, from one of its calls to a later one.
    struct Ride: Hashable, Sendable {
        let pattern: Int
        let trip: Int
        let day: Int
        let board: Int
        let alight: Int
    }

    struct Journey: Sendable {
        let access: Access
        let rides: [Ride]
        let egress: Access
        /// Leaving the start and reaching the destination, seconds since 1970.
        let departure: Int
        let arrival: Int
    }

    /// Streets are longer than the crow flies.
    static let detour = 1.3

    static func pace(speed: Double?) -> Double {
        let v = speed ?? 0
        return detour / (v > 0.3 ? v : 1.2)
    }

    // MARK: Times

    /// Arrival (0) or departure (1) at a call, seconds after the trip's service day began.
    @inline(__always)
    private func seconds(_ trip: Int, _ position: Int, departure: Int) -> Int {
        Int(pack.tripStart[trip]) + Int(pack.profiles[Int(pack.tripProfile[trip]) + 2 * position + departure]) * Int(OfflinePack.unit)
    }

    func arrival(_ r: Ride) -> Int { pack.start(ofDay: r.day) + seconds(r.trip, r.alight, departure: 0) }
    func departure(_ r: Ride) -> Int { pack.start(ofDay: r.day) + seconds(r.trip, r.board, departure: 1) }

    // MARK: Search

    /// One page runs several forward and reverse searches. Keep the table local to the page
    /// and allocate stop state in small blocks as the scan reaches them.
    private struct Scratch {
        static let far = Int.max / 4
        struct State {
            var arrived = far, ready = far
            var readyLabel: Int32 = -1, reachedLabel: Int32 = -1, target: Int32 = -1
            var marked = false
        }
        var queued: [Int32]
        private var offsets: [Int]
        var states: [State] = []
        private var touched: [Int] = []

        init(_ pack: OfflinePack) {
            offsets = Array(repeating: -1, count: (pack.stopCount + 255) >> 8)
            queued = Array(repeating: -1, count: pack.patternCount)
        }

        @inline(__always)
        mutating func slot(_ stop: Int) -> Int {
            let block = stop >> 8
            if offsets[block] < 0 {
                offsets[block] = states.count
                states.append(contentsOf: repeatElement(State(), count: 256))
            }
            return offsets[block] + (stop & 255)
        }

        mutating func touch(_ i: Int) {
            if states[i].arrived == Self.far && states[i].ready == Self.far && states[i].target < 0 {
                touched.append(i)
            }
        }

        mutating func reset() {
            for i in touched { states[i] = State() }
            touched.removeAll(keepingCapacity: true)
        }
    }

    /// The best journeys for the time asked, one per number of rides that arrives earlier than fewer rides do
    /// (searching by arrival: leaves later).
    func search(_ q: Query) -> [Journey] {
        var work = Scratch(pack)
        return search(q, work: &work)
    }

    private func search(_ q: Query, work: inout Scratch) -> [Journey] {
        // Time runs backwards for "arrive by": every time is negated, the calls of a pattern are read from the end.
        let back = q.arriveBy
        let day = pack.day(of: Date(timeIntervalSince1970: TimeInterval(q.time)))
        // Yesterday's trips can still run past midnight, and a long journey goes on tomorrow (or began yesterday).
        let days = (back ? [day, day - 1, day - 2] : [day - 1, day, day + 1]).filter { pack.covers(day: $0) }
            .map { (day: $0, start: pack.start(ofDay: $0) - q.time) }
        guard !days.isEmpty else { return [] }

        /// How a stop was reached: by a ride (board call in `from`'s label) or on foot from another stop.
        struct Label { var parent: Int32; var stop: Int32; var pattern: Int32; var trip: Int32; var day: Int32; var board: Int32; var alight: Int32; var access: Int32 }
        let far = Scratch.far
        var labels: [Label] = []
        let (sources, targets) = back ? (q.to, q.from) : (q.from, q.to)
        defer { work.reset() }
        for (i, t) in targets.enumerated() {
            let index = work.slot(t.stop)
            let previous = Int(work.states[index].target)
            if t.seconds < (previous < 0 ? far : targets[previous].seconds) {
                work.touch(index)
                work.states[index].target = Int32(i)
            }
        }
        var marked: [Int] = []
        for (i, a) in sources.enumerated() {
            let index = work.slot(a.stop)
            guard a.seconds < work.states[index].ready else { continue }
            work.touch(index)
            work.states[index].ready = a.seconds
            work.states[index].readyLabel = Int32(labels.count)
            labels.append(Label(parent: -1, stop: Int32(a.stop), pattern: -1, trip: -1, day: 0, board: 0, alight: 0, access: Int32(i)))
            if !work.states[index].marked { work.states[index].marked = true; marked.append(a.stop) }
        }

        /// Time at a call in the direction of the search, relative to the time asked.
        @inline(__always)
        func time(_ start: Int, _ trip: Int, _ position: Int, leaving: Bool) -> Int {
            // Backwards, a ride is "boarded" where it arrives.
            back ? -(start + seconds(trip, position, departure: leaving ? 0 : 1)) : start + seconds(trip, position, departure: leaving ? 1 : 0)
        }

        var best = q.within.map { $0 + 1 } ?? far
        var found: [(label: Int32, target: Int, time: Int)] = []
        for _ in 0...max(0, q.maxTransfers) {
            // Patterns that call at a stop reached in the last round, each from its earliest such call.
            var patterns: [Int] = []
            for s in marked {
                for c in Int(pack.stopCalls[s])..<Int(pack.stopCalls[s + 1]) {
                    let p = Int(pack.atPattern[c])
                    let calls = Int(pack.patternStops[p + 1] - pack.patternStops[p])
                    let position = Int32(back ? calls - 1 - Int(pack.atPosition[c]) : Int(pack.atPosition[c]))
                    if work.queued[p] < 0 {
                        if let modes = q.modes, !modes.contains(pack.routeMode[Int(pack.patternRoute[p])]) { continue }
                        work.queued[p] = position
                        patterns.append(p)
                    } else if position < work.queued[p] { work.queued[p] = position }
                }
            }
            guard !patterns.isEmpty else { break }

            var reached: [Int] = []
            var roundBest: (label: Int32, target: Int)?
            for p in patterns {
                let first = Int(pack.patternStops[p]), calls = Int(pack.patternStops[p + 1]) - first
                let from = Int(work.queued[p])
                work.queued[p] = -1
                var trip = -1, tripStart = 0, tripDay = 0, boarded = 0
                var parent: Int32 = -1
                for i in from..<calls {
                    let position = back ? calls - 1 - i : i
                    let s = Int(pack.callStop[first + position])
                    let index = work.slot(s)
                    let flags = pack.callFlags[first + position]
                    if trip >= 0, flags & (back ? 1 : 2) == 0 {
                        let t = time(tripStart, trip, position, leaving: false)
                        if t < work.states[index].arrived, t < best {
                            work.touch(index)
                            work.states[index].arrived = t
                            let label = Int32(labels.count)
                            labels.append(Label(parent: parent, stop: Int32(s), pattern: Int32(p), trip: Int32(trip), day: Int32(tripDay),
                                                board: Int32(back ? position : boarded), alight: Int32(back ? boarded : position), access: -1))
                            if work.states[index].reachedLabel < 0 { reached.append(s) }
                            work.states[index].reachedLabel = label
                            let k = Int(work.states[index].target)
                            if k >= 0, t + targets[k].seconds < best {
                                best = t + targets[k].seconds
                                roundBest = (label, k)
                            }
                        }
                    }
                    // An earlier trip of the same pattern, from here on.
                    if work.states[index].marked, i < calls - 1, flags & (back ? 2 : 1) == 0, work.states[index].ready < best,
                       trip < 0 || work.states[index].ready <= time(tripStart, trip, position, leaving: true),
                       let next = earliest(p, position, notBefore: work.states[index].ready, days: days, back: back) {
                        if trip < 0 || next.time < time(tripStart, trip, position, leaving: true) {
                            trip = next.trip; tripStart = next.start; tripDay = next.day; boarded = position
                            parent = work.states[index].readyLabel
                        }
                    }
                }
            }
            if let roundBest { found.append((roundBest.label, roundBest.target, best)) }

            // Changing: at the same stop, or on foot to one nearby.
            for s in marked {
                let index = work.slot(s)
                work.states[index].marked = false
            }
            marked.removeAll(keepingCapacity: true)
            for s in reached {
                let index = work.slot(s)
                let label = work.states[index].reachedLabel
                work.states[index].reachedLabel = -1
                let t = work.states[index].arrived
                func reach(_ other: Int, _ time: Int) {
                    let index = work.slot(other)
                    guard time < work.states[index].ready, time < best else { return }
                    work.touch(index)
                    work.states[index].ready = time
                    work.states[index].readyLabel = label
                    if !work.states[index].marked { work.states[index].marked = true; marked.append(other) }
                }
                reach(s, t + q.minTransfer)
                for c in Int(pack.transferStart[s])..<Int(pack.transferStart[s + 1]) {
                    reach(Int(pack.transferStop[c]), t + max(q.minTransfer, Int(Double(pack.transferMetres[c]) * q.pace)))
                }
            }
            if marked.isEmpty { break }
        }

        return found.compactMap { hit in
            var rides: [Ride] = []
            var at = hit.label
            var source: Int32 = -1
            while at >= 0 {
                let l = labels[Int(at)]
                if l.pattern < 0 { source = l.access; break }
                rides.append(Ride(pattern: Int(l.pattern), trip: Int(l.trip), day: Int(l.day), board: Int(l.board), alight: Int(l.alight)))
                at = l.parent
            }
            guard source >= 0, !rides.isEmpty else { return nil }
            if !back { rides.reverse() }
            let access = back ? targets[hit.target] : sources[Int(source)]
            let egress = back ? sources[Int(source)] : targets[hit.target]
            return Journey(access: access, rides: rides, egress: egress, departure: departure(rides[0]) - access.seconds,
                           arrival: arrival(rides[rides.count - 1]) + egress.seconds)
        }
    }

    /// The first trip of a pattern that can be boarded at a call from `notBefore` on (backwards: the last to arrive there).
    private func earliest(_ p: Int, _ position: Int, notBefore: Int, days: [(day: Int, start: Int)], back: Bool) -> (trip: Int, day: Int, start: Int, time: Int)? {
        let first = Int(pack.patternTrips[p]), count = Int(pack.patternTrips[p + 1]) - first
        var found: (trip: Int, day: Int, start: Int, time: Int)?
        for d in days {
            func time(_ k: Int) -> Int {
                back ? -(d.start + seconds(first + count - 1 - k, position, departure: 0)) : d.start + seconds(first + k, position, departure: 1)
            }
            var low = 0, high = count
            while low < high {
                let mid = (low + high) / 2
                if time(mid) < notBefore { low = mid + 1 } else { high = mid }
            }
            while low < count {
                let t = time(low)
                if let found, t >= found.time { break }
                let trip = back ? first + count - 1 - low : first + low
                if pack.runs(service: pack.tripService[trip], day: d.day) { found = (trip, d.day, d.start, t); break }
                low += 1
            }
        }
        return found
    }

    /// The trips of a pattern that leave a call from `time` on, on one service day, in order.
    func trips(of p: Int, at position: Int, day: Int, dayStart: Int, from time: Int) -> some Sequence<(trip: Int, time: Int)> {
        var low = Int(pack.patternTrips[p])
        let end = Int(pack.patternTrips[p + 1])
        var high = end
        while low < high {
            let mid = (low + high) / 2
            if dayStart + seconds(mid, position, departure: 1) < time { low = mid + 1 } else { high = mid }
        }
        return (low..<end).lazy.filter { pack.runs(service: pack.tripService[$0], day: day) }
            .map { (trip: $0, time: dayStart + seconds($0, position, departure: 1)) }
    }

    // MARK: List

    /// A page of connections, and where the pages before and after it go on.
    struct Page: Sendable {
        var journeys: [Journey] = []
        /// Everything leaving after (searching by arrival: arriving before) this time is still to be found.
        var frontier: Int
        /// The first journey's arrival (searching by arrival: departure); the page on the other side starts from it.
        var edge: Int?
    }

    /// An extra change has to win at least this much.
    static let worthAChange = 120

    /// Connections from the time asked on (arriving by it: before it), without ones another beats: complete up to
    /// the page's `frontier`. Where nothing runs for a while (a village at the weekend) the search goes on a few days.
    /// Across a large country one search takes a while: after `patience` seconds the page ends with what it has, and
    /// the next page goes on from there.
    func list(_ q: Query, count: Int = 5, daysAhead: Int = 3, patience: Double = 3) -> Page {
        let began = ContinuousClock.now
        var page = Page(frontier: q.time)
        var work = Scratch(pack)
        var all: [Journey] = []
        var step = q
        let day = pack.day(of: Date(timeIntervalSince1970: TimeInterval(q.time)))
        for _ in 0..<(count * 4) {
            let hits = search(step, work: &work)
            guard !hits.isEmpty else {
                // A search looks to the end of the next day (back: to the start of the day before the last).
                let now = pack.day(of: Date(timeIntervalSince1970: TimeInterval(step.time)))
                let next = q.arriveBy ? now - 2 : now + 2
                guard all.isEmpty, abs(next - day) <= daysAhead, pack.covers(day: next) else { break }
                step.time = q.arriveBy ? pack.start(ofDay: next + 1) : pack.start(ofDay: next)
                page.frontier = step.time
                continue
            }
            if page.edge == nil { page.edge = q.arriveBy ? hits.map(\.departure).max() : hits.map(\.arrival).min() }
            let tight = hits.map { tightened($0, step, work: &work) }
            step.time = q.arriveBy ? tight.map(\.arrival).max()! - 1 : tight.map(\.departure).min()! + 1
            page.frontier = step.time
            all = Self.best(all + tight)
            let enough = ready(all, step).count
            if enough >= count { break }
            if enough > 0, abs(step.time - q.time) > 24 * 3600 || ContinuousClock.now - began > .seconds(patience) { break }
        }
        page.journeys = ready(all, step).sorted { ($0.departure, $0.arrival) < ($1.departure, $1.arrival) }
        return page
    }

    /// The journeys nothing found later can come before: one far beyond the time searched so far would leave a gap.
    private func ready(_ all: [Journey], _ step: Query) -> [Journey] {
        all.filter { step.arriveBy ? $0.arrival > step.time : $0.departure < step.time }
    }

    /// The same arrival with the latest departure (no waiting that could be spent at home), and the other way round.
    private func tightened(_ j: Journey, _ q: Query, work: inout Scratch) -> Journey {
        var other = q
        other.arriveBy.toggle()
        other.time = q.arriveBy ? j.departure : j.arrival
        other.maxTransfers = j.rides.count - 1
        other.within = j.arrival - j.departure
        let options = search(other, work: &work).filter { q.arriveBy ? $0.arrival <= j.arrival : $0.departure >= j.departure }
        return options.max { q.arriveBy ? $0.arrival > $1.arrival : $0.departure < $1.departure } ?? j
    }

    /// Without journeys another one beats: leaves no earlier and arrives no later, where fewer rides may take a little
    /// longer (`worthAChange` per ride).
    static func best(_ list: [Journey]) -> [Journey] {
        func beats(_ a: Journey, _ b: Journey) -> Bool {
            guard a.rides.count <= b.rides.count else { return false }
            let slack = (b.rides.count - a.rides.count) * worthAChange
            return a.departure >= b.departure - slack && a.arrival <= b.arrival + slack
        }
        var kept: [Journey] = []
        for j in list where !kept.contains(where: { beats($0, j) }) {
            kept.removeAll { beats(j, $0) }
            kept.append(j)
        }
        return kept
    }
}
