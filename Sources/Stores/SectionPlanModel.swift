// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import Observation

/// How one section of a journey planned section by section (#144) is travelled.
enum SectionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case transit, walk, bike, car

    var id: String { rawValue }

    /// The street mode asked of the router; nil for public transport.
    var streetMode: String? {
        switch self {
        case .transit: return nil
        case .walk: return "WALK"
        case .bike: return "BIKE"
        case .car: return "CAR"
        }
    }

    var symbol: String {
        switch self {
        case .transit: return "tram.fill"
        case .walk: return "figure.walk"
        case .bike: return "bicycle"
        case .car: return "car.fill"
        }
    }

    var title: String {
        switch self {
        case .transit: return L10n.t("Public transport")
        case .walk: return L10n.t("On foot")
        case .bike: return L10n.t("By bike")
        case .car: return L10n.t("By car")
        }
    }
}

/// What one section asks of the router on top of the user's own route options (Plan in sections, Dec 2026):
/// one part of a journey without long-distance trains or coaches, with the bike on board, step-free, or with
/// fewer changes, while the other parts go as usual. Only restricts: what the route options already leave
/// out stays out.
struct SectionOptions: Codable, Hashable, Sendable {
    var noLongDistanceTrains = false
    var noCoaches = false
    var bikeAlong = false
    var stepFree = false
    /// At most this many changes in this section; nil: as in the route options.
    var maxTransfers: Int?

    var isDefault: Bool { self == SectionOptions() }

    /// The route options for this section's search.
    func applied(to base: RouteOptions) -> RouteOptions {
        var o = base
        if noLongDistanceTrains { o.regionalOnly = true }
        if noCoaches { o.noCoaches = true }
        if bikeAlong { o.bikeAlong = true }
        if stepFree { o.wheelchair = true }
        if let maxTransfers { o.maxTransfers = maxTransfers }
        return o
    }

    /// One line under the section while something is set, e.g. "Without long-distance trains · Direct only".
    var summary: String? {
        var parts: [String] = []
        if noLongDistanceTrains { parts.append(L10n.t("Without long-distance trains")) }
        if noCoaches { parts.append(L10n.t("Without long-distance buses")) }
        if let t = maxTransfers { parts.append(t == 0 ? L10n.t("Direct only") : L10n.f("Changes: up to %lld", t)) }
        if stepFree { parts.append(L10n.t("Step-free")) }
        if bikeAlong { parts.append(L10n.t("Bike on board")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension SectionOptions {
    private enum CodingKeys: String, CodingKey { case noLongDistanceTrains, noCoaches, bikeAlong, stepFree, maxTransfers }

    /// Drafts saved by an older version lack newer keys; they keep their defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        noLongDistanceTrains = try c.decodeIfPresent(Bool.self, forKey: .noLongDistanceTrains) ?? false
        noCoaches = try c.decodeIfPresent(Bool.self, forKey: .noCoaches) ?? false
        bikeAlong = try c.decodeIfPresent(Bool.self, forKey: .bikeAlong) ?? false
        stepFree = try c.decodeIfPresent(Bool.self, forKey: .stepFree) ?? false
        maxTransfers = try c.decodeIfPresent(Int.self, forKey: .maxTransfers)
    }
}

/// A journey laid out section by section (#144): places in order, a way to travel between each
/// two, and a stay at the places in between. Sections are searched one after the other, each not
/// before the one in front of it arrives plus the stay; together they are one route (`RouteBuilder.chain`).
///
/// Dec 2026, a full section planner: "Be there by" at any place (the section towards it is searched to
/// arrive in time, a late plan says by how much and offers to leave earlier), overnight stays over
/// several days, search options per section, keeping a chosen connection while earlier parts change,
/// the time to change at each place, earlier and later departures per section, a place inserted at any
/// position, the journey reversed, and drafts kept between launches (`SectionPlanDraft`).
@MainActor
@Observable
final class SectionPlanModel {
    /// One search for one section.
    struct Query: Hashable, Sendable {
        var from: LatLon
        var to: LatLon
        var stops: PlanStops
        /// Leave at this time or later; with `arriveBy`, arrive at this time or earlier.
        var time: Date
        var arriveBy = false
        var mode: SectionMode
        var options = SectionOptions()
    }

    /// The routes for one query (the router's answer, unfiltered).
    typealias Search = @Sendable (_ query: Query) async throws -> [Itinerary]

    enum SectionState: Equatable {
        case idle, loading, failed
        /// Nothing found that leaves after the section in front arrives.
        case empty
        case found
    }

    /// More departures for one section ("Earlier" / "Later" in its list).
    enum Direction: Equatable, Sendable { case earlier, later }

    struct Section: Identifiable {
        let id = UUID()
        var mode: SectionMode = .transit
        /// Search options for this section only.
        var searchOptions = SectionOptions()
        var state: SectionState = .idle
        /// The ways to travel this section, earliest arrival first.
        var options: [Itinerary] = []
        var chosen = 0
        /// "Keep this connection": the chosen way stays when anything before it changes (it is not searched
        /// again); `isMissed` says when it can no longer be reached.
        var pinned = false
        /// Earlier or later departures being loaded.
        var loadingMore: Direction?
        /// With "Be there by" at its end and no way in time: when it would have to leave (the latest way
        /// that arrives in time), for `fix`.
        var neededDeparture: Date?
        var route: Itinerary? { options.indices.contains(chosen) ? options[chosen] : nil }
    }

    struct Stop: Identifiable {
        let id = UUID()
        var place: Endpoint?
        /// Minutes spent here before going on (a place in between; unused at the start and the end).
        var stay = SectionPlanModel.defaultStay
        /// Leave from here not before this time ("Leave at 14:30"), instead of the stay after arriving.
        /// If the section in front arrives later, it goes on as soon as it is there. A full date: with an
        /// overnight stay it is on another day.
        var leaveAt: Date?
        /// "Be there by": arrive here at this time at the latest (a meeting at 10:00). The section towards
        /// this place is the latest way that is still in time.
        var arriveBy: Date?
        /// A night here (Interrail style): it goes on the next morning, at `leaveAt` if set, else at
        /// `morningHour` the day after arriving.
        var overnight = false
    }

    /// The whole journey at a glance: from the first departure to the last arrival, the rides, the
    /// changes between them (also where one section's ride meets the next one's) and the time spent
    /// at the places in between.
    struct Summary: Equatable {
        var start: Date
        var end: Date
        var rides: Int
        var changes: Int
        /// Seconds between arriving at a place in between and leaving it, all places together.
        var stayed: Int
        /// Calendar days the journey touches (1: all on one day).
        var days = 1
        /// The sections' fares added up, where every section with a ride has one (`price`).
        var price: FareEstimate?
        var duration: Int { Int(end.timeIntervalSince(start)) }
    }

    /// A ride the user already has a ticket for (#24): section `index` leaves at `time` (the train on
    /// the ticket), and the section in front of it is the latest way that still arrives in time.
    struct Anchor: Equatable {
        var index: Int
        var time: Date
    }

    /// Changing from one section to the next at a place in between.
    struct Change: Equatable {
        var arrival: Date
        var departure: Date
        /// Seconds it takes at least (`minimumChange`).
        var minimum: Int
        /// Seconds between arriving and leaving.
        var buffer: Int { Int(departure.timeIntervalSince(arrival)) }
        var isTight: Bool { buffer < minimum }
    }

    /// What resolves a "Be there by" the plan misses.
    enum Fix: Equatable {
        /// Start the journey at this time.
        case startEarlier(Date)
        /// Leave the place in between at `stop` at this time (it has a set departure or an overnight stay).
        case leaveEarlier(stop: Int, Date)
    }

    nonisolated static let defaultStay = 5
    nonisolated static let stays = [0, 5, 10, 15, 30, 60, 120, 180]
    /// Start, destination and up to this many places in between.
    nonisolated static let maxStops = 6
    /// After a night: on at this hour the next day, unless a time is set.
    nonisolated static let morningHour = 9
    /// From a ride to a ride at least this long (seconds), plus the walk between the two.
    nonisolated static let minimumChangeTime = 180
    /// Walking pace for the way between where one section arrives and the next leaves (m/s, detours included).
    nonisolated static let changeWalkSpeed = 1.0

    private(set) var stops: [Stop]
    /// `sections[i]` leads from `stops[i]` to `stops[i + 1]`.
    private(set) var sections: [Section]
    var date: Date
    /// The start time follows the clock until it is set by hand.
    var leavesNow = true
    /// Counts up whenever something changed that needs a new search.
    private(set) var revision = 0
    /// The ride fixed by a ticket, if the plan was started from one.
    private(set) var anchor: Anchor?
    /// Which draft this plan is kept as (`SectionPlanDrafts`).
    private(set) var draftId = UUID()
    /// Days are counted in this zone (headers, overnight stays).
    var timeZone: TimeZone = .current

    @ObservationIgnored private let search: Search
    @ObservationIgnored private var token = UUID()
    /// Searches started ahead for sections that do not wait for the one in front (`prefetchIndependent`),
    /// taken by `run` when the same query comes up.
    @ObservationIgnored private var prefetched: [Query: Task<[Itinerary]?, Never>] = [:]

    init(from: Endpoint? = .currentLocation, to: Endpoint? = nil, date: Date = .now, search: @escaping Search = SectionPlanModel.liveSearch) {
        stops = [Stop(place: from), Stop(place: to)]
        sections = [Section()]
        self.date = date
        self.search = search
    }

    /// A plan with these places in order (at least two), optionally around a ride fixed by a ticket.
    init(places: [Endpoint?], anchor: Anchor? = nil, date: Date = .now, search: @escaping Search = SectionPlanModel.liveSearch) {
        let list = places.count >= 2 ? Array(places.prefix(Self.maxStops)) : [.currentLocation, nil]
        stops = list.enumerated().map { i, p in
            var stop = Stop(place: p)
            // Changing onto the ticket's train: no stay planned there, the arrival is planned around it.
            if let anchor, i == anchor.index { stop.stay = 0 }
            return stop
        }
        sections = (0..<(list.count - 1)).map { _ in Section() }
        self.date = date
        self.search = search
        if let anchor, sections.indices.contains(anchor.index) {
            self.anchor = anchor
            // The ticket's train is a ride, whatever was chosen before.
            sections[anchor.index].mode = .transit
        }
    }

    /// A plan around a ticket (#24): from `start` to where the ticket starts, the ticket's ride, then on
    /// to `destination` (nil: chosen next). `departure` is when the ride on the ticket leaves, if known.
    static func aroundTicket(start: Endpoint?, origin: Endpoint, destinationOfTicket: Endpoint, destination: Endpoint?,
                             departure: Date?, now: Date = .now, search: @escaping Search = SectionPlanModel.liveSearch) -> SectionPlanModel {
        let anchor = departure.flatMap { $0 > now ? Anchor(index: 1, time: $0) : nil }
        let model = SectionPlanModel(places: [start, origin, destinationOfTicket, destination], anchor: anchor,
                                     date: anchor.map { max(now, $0.time.addingTimeInterval(-Self.leadForTicket)) } ?? now, search: search)
        if anchor != nil { model.leavesNow = false }
        return model
    }

    /// The Plan form's journey with its stops in between, each part its own section: the stays carry over,
    /// and the parts can then go different ways ("Plan each part separately"). An "Arrive by" search
    /// becomes "Be there by" at the destination.
    static func fromPlan(from: Endpoint?, vias: [PlanVia], to: Endpoint?, date: Date = .now, arriveBy: Date? = nil,
                         search: @escaping Search = SectionPlanModel.liveSearch) -> SectionPlanModel {
        let model = SectionPlanModel(places: [from] + vias.map { Endpoint.place($0.place) } + [to], date: date, search: search)
        for (i, via) in vias.enumerated() where model.stops.indices.contains(i + 1) {
            model.stops[i + 1].stay = via.stayMinutes
        }
        if let arriveBy { model.stops[model.stops.count - 1].arriveBy = arriveBy }
        model.leavesNow = abs(date.timeIntervalSinceNow) < 90
        return model
    }

    /// How long before the ticket's ride the way there is searched from.
    nonisolated static let leadForTicket: TimeInterval = 3 * 3600

    // MARK: Layout

    var canAddStop: Bool { stops.count < Self.maxStops }

    /// Only a start so far: nothing laid out yet (the place to offer the drafts).
    var isBlank: Bool { stops.count == 2 && stops[1].place == nil }

    /// A new place in between, before the destination; the last section is split in two.
    func addStop() {
        insertStop(at: stops.count - 1)
    }

    /// A new place at position `index` (1 … the destination's position): the section that ran across it is
    /// split in two, both keep its way to travel and its options.
    func insertStop(at index: Int) {
        guard canAddStop, index > 0, index < stops.count else { return }
        let split = sections[index - 1]
        stops.insert(Stop(), at: index)
        sections[index - 1].pinned = false
        sections.insert(Section(mode: split.mode, searchOptions: split.searchOptions), at: index)
        if let a = anchor {
            // Splitting the ticket's ride breaks it; a ride after the new place moves one on.
            if a.index == index - 1 { anchor = nil } else if a.index >= index { anchor = Anchor(index: a.index + 1, time: a.time) }
        }
        invalidate(from: index - 1)
    }

    /// Takes a place in between out; its two sections become one.
    func removeStop(at index: Int) {
        guard index > 0, index < stops.count - 1 else { return }
        stops.remove(at: index)
        sections.remove(at: index)
        sections[index - 1].pinned = false
        anchor = nil
        invalidate(from: index - 1)
    }

    /// Moves places to another position, the start and the destination too (feedback on build 98:
    /// "you must be able to move the single parts"). Each place keeps its stay; each section keeps
    /// its way to travel by position; every section from the first one touched is searched again.
    func moveStops(from offsets: IndexSet, to destination: Int) {
        let moving = offsets.filter { stops.indices.contains($0) }.sorted()
        guard !moving.isEmpty, (0...stops.count).contains(destination) else { return }
        let picked = moving.map { stops[$0] }
        var rest = stops.enumerated().filter { !moving.contains($0.offset) }.map(\.element)
        let insertAt = destination - moving.filter { $0 < destination }.count
        rest.insert(contentsOf: picked, at: min(max(0, insertAt), rest.count))
        guard rest.map(\.id) != stops.map(\.id) else { return }
        let first = zip(rest, stops).enumerated().first { $0.element.0.id != $0.element.1.id }?.offset ?? 0
        stops = rest
        anchor = nil
        for i in sections.indices where i >= first - 1 { sections[i].pinned = false }
        invalidate(from: max(0, first - 1))
    }

    /// The way back (#144 polish): the places the other way round, each keeping its stay and overnight
    /// stay; the sections keep their ways to travel, reversed. Set times belong to the way there and go.
    func reverse() {
        guard stops.count >= 2 else { return }
        stops = stops.reversed().map { stop in
            var s = stop
            s.leaveAt = nil
            s.arriveBy = nil
            return s
        }
        sections = sections.reversed().map { Section(mode: $0.mode, searchOptions: $0.searchOptions) }
        anchor = nil
        invalidate(from: 0)
    }

    func setPlace(_ place: Endpoint?, at index: Int) {
        guard stops.indices.contains(index) else { return }
        stops[index].place = place
        for i in [index - 1, index] where sections.indices.contains(i) { sections[i].pinned = false }
        invalidate(from: max(0, index - 1))
    }

    /// A stay in minutes at a place in between (instead of a night there).
    func setStay(_ minutes: Int, at index: Int) {
        guard index > 0, index < stops.count - 1 else { return }
        stops[index].stay = max(0, minutes)
        stops[index].overnight = false
        invalidate(from: index)
    }

    /// A fixed time to leave a place in between (nil: the stay after arriving counts again, or the next
    /// morning after a night there).
    func setLeaveAt(_ time: Date?, at index: Int) {
        guard index > 0, index < stops.count - 1, stops[index].leaveAt != time else { return }
        stops[index].leaveAt = time
        invalidate(from: index)
    }

    /// A night at a place in between: on the next morning (`morningHour`) unless a time is set; off: the
    /// stay counts again.
    func setOvernight(_ on: Bool, at index: Int) {
        guard index > 0, index < stops.count - 1, stops[index].overnight != on || stops[index].leaveAt != nil else { return }
        stops[index].overnight = on
        stops[index].leaveAt = nil
        invalidate(from: index)
    }

    /// "Be there by" a time at a place after the start (nil: no deadline). The section towards it is searched again.
    func setArriveBy(_ time: Date?, at index: Int) {
        guard index > 0, stops.indices.contains(index), stops[index].arriveBy != time else { return }
        stops[index].arriveBy = time
        sections[index - 1].pinned = false
        invalidate(from: index - 1)
    }

    /// A "Be there by" time to start from: the current arrival there rounded up to the quarter hour,
    /// else an hour after the section towards it may start.
    func suggestedArriveBy(at index: Int) -> Date {
        let base = (index > 0 ? sections[index - 1].route?.endTime : nil)
            ?? (index > 0 ? earliest(for: index - 1) : nil).map { $0.addingTimeInterval(3600) } ?? date.addingTimeInterval(3600)
        let step: TimeInterval = 900
        return Date(timeIntervalSince1970: (base.timeIntervalSince1970 / step).rounded(.up) * step)
    }

    func setMode(_ mode: SectionMode, at index: Int) {
        guard sections.indices.contains(index), sections[index].mode != mode else { return }
        sections[index].mode = mode
        sections[index].pinned = false
        invalidate(from: index)
    }

    /// This section's own search options; it is searched again (and stops being kept).
    func setOptions(_ options: SectionOptions, at index: Int) {
        guard sections.indices.contains(index), sections[index].searchOptions != options else { return }
        sections[index].searchOptions = options
        sections[index].pinned = false
        invalidate(from: index)
    }

    /// Another way for one section; the sections after it are searched again from its arrival.
    /// A kept section stays kept with the new choice.
    func choose(_ option: Int, at index: Int) {
        guard sections.indices.contains(index), sections[index].options.indices.contains(option) else { return }
        sections[index].chosen = option
        invalidate(from: index + 1)
    }

    /// "Keep this connection" on or off. Nothing is searched again: a kept section is simply left as it is
    /// the next time something before it changes.
    func setPinned(_ on: Bool, at index: Int) {
        guard sections.indices.contains(index), !on || sections[index].route != nil else { return }
        sections[index].pinned = on
    }

    /// A kept connection that can no longer be reached: searched again from when the section may start.
    func planAgain(_ index: Int) {
        guard sections.indices.contains(index) else { return }
        sections[index].pinned = false
        invalidate(from: index)
    }

    /// A change point of the route found for a section (#10): the section is split there, so the
    /// part after it can go another way (another mode, another departure, a stay).
    func split(_ index: Int, at place: Place) {
        guard sections.indices.contains(index), canAddStop else { return }
        let sid = place.parentId ?? place.stopId
        var stop = Stop(place: .place(SavedPlace(id: "change|\(sid ?? "\(place.lat),\(place.lon)")", name: place.name, subtitle: nil,
                                                 lat: place.lat, lon: place.lon, stopId: sid)))
        stop.stay = 0
        stops.insert(stop, at: index + 1)
        sections[index].pinned = false
        sections.insert(Section(mode: sections[index].mode, searchOptions: sections[index].searchOptions), at: index + 1)
        if let a = anchor, a.index > index { anchor = Anchor(index: a.index + 1, time: a.time) }
        invalidate(from: index)
    }

    /// Where the chosen way of a section stops on the way: where it changes and every stop of its
    /// rides, in order, the same station once. Section ends are left out.
    func changePoints(of index: Int) -> [Place] {
        guard sections.indices.contains(index), let route = sections[index].route else { return [] }
        return Self.changePoints(route)
    }

    nonisolated static func changePoints(_ route: Itinerary) -> [Place] {
        var result: [Place] = []
        var seen = Set<String>()
        let rides = route.legs.filter(\.isTransit)
        for (i, leg) in rides.enumerated() {
            var stops = leg.intermediateStops ?? []
            if i < rides.count - 1 { stops.append(leg.to) }
            if i > 0 { stops.insert(leg.from, at: 0) }
            for p in stops where seen.insert(StopGrouping.normalizedName(p.name)).inserted { result.append(p) }
        }
        return result
    }

    func setDate(_ new: Date, now: Date = .now) {
        date = new
        leavesNow = abs(new.timeIntervalSince(now)) < 90
        invalidate(from: 0)
    }

    /// Sections from `index` on lose their ways and are searched again, up to the first kept one: it and
    /// everything after it depend only on its own arrival, which stays.
    private func invalidate(from index: Int) {
        token = UUID()
        revision += 1
        for task in prefetched.values { task.cancel() }
        prefetched = [:]
        var i = max(0, index)
        while i < sections.count, !sections[i].pinned {
            sections[i].options = []
            sections[i].chosen = 0
            sections[i].state = .idle
            sections[i].loadingMore = nil
            sections[i].neededDeparture = nil
            i += 1
        }
    }

    // MARK: Result

    /// Every place is set.
    var isComplete: Bool { stops.allSatisfy { $0.place != nil } }
    var isLoading: Bool { sections.contains { $0.state == .loading } }

    /// The whole journey as one route, once every section has a way.
    var route: Itinerary? {
        let chosen = sections.compactMap(\.route)
        guard chosen.count == sections.count else { return nil }
        return RouteBuilder.chain(chosen)
    }

    /// When section `index` may start at the earliest: the start time for the first, else the
    /// arrival of the section in front plus the stay at the place between them (or its set
    /// departure, or the next morning after a night there).
    func earliest(for index: Int) -> Date? {
        if let anchor, anchor.index == index { return anchor.time.addingTimeInterval(-60) }
        guard index > 0 else { return date }
        guard sections.indices.contains(index - 1), let arrival = sections[index - 1].route?.endTime else { return nil }
        if let leave = stops[index].leaveAt { return max(arrival, leave) }
        if stops[index].overnight { return Self.nextMorning(after: arrival, timeZone: timeZone) }
        return arrival.addingTimeInterval(Double(stops[index].stay) * 60)
    }

    /// `morningHour` o'clock on the day after `date`.
    nonisolated static func nextMorning(after date: Date, timeZone: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date)) ?? date.addingTimeInterval(86_400)
        return cal.date(bySettingHour: morningHour, minute: 0, second: 0, of: next) ?? next
    }

    /// Calendar days from `start` to `end`, both counted (the same day: 1).
    nonisolated static func dayCount(from start: Date, to end: Date, timeZone: TimeZone) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return (cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: end)).day ?? 0) + 1
    }

    /// The day section `index` starts on, when the itinerary needs a day header above it: the first section
    /// of a journey over several days, and every section that starts on a later day than the one before.
    func newDay(atSection index: Int) -> Date? {
        guard sections.indices.contains(index), let start = sections[index].route?.startTime else { return nil }
        if index == 0 { return (summary?.days ?? 1) > 1 ? start : nil }
        guard let before = sections[index - 1].route?.startTime else { return nil }
        return Self.dayCount(from: before, to: start, timeZone: timeZone) > 1 ? start : nil
    }

    /// The journey's facts, once every section has a way.
    var summary: Summary? {
        let chosen = sections.compactMap(\.route)
        guard chosen.count == sections.count else { return nil }
        return Self.summary(chosen, timeZone: timeZone)
    }

    nonisolated static func summary(_ chosen: [Itinerary], timeZone: TimeZone = .current) -> Summary? {
        guard let first = chosen.first, let last = chosen.last else { return nil }
        let rides = chosen.reduce(0) { $0 + $1.legs.filter(\.isTransit).count }
        let stayed = zip(chosen, chosen.dropFirst()).reduce(0) { $0 + max(0, Int($1.1.startTime.timeIntervalSince($1.0.endTime))) }
        return Summary(start: first.startTime, end: last.endTime, rides: rides, changes: max(0, rides - 1), stayed: stayed,
                       days: dayCount(from: first.startTime, to: last.endTime, timeZone: timeZone), price: price(chosen))
    }

    /// The fare of the whole journey: the sections' fares added up. Sections on foot, by bike or by car cost
    /// nothing here; nil when a section with a ride has no fare or the currencies differ.
    nonisolated static func price(_ chosen: [Itinerary]) -> FareEstimate? {
        sum(chosen.filter { !$0.transitLegs.isEmpty }.map(\.fareEstimate))
    }

    nonisolated static func sum(_ fares: [FareEstimate?]) -> FareEstimate? {
        var total = Decimal.zero
        var currency: String?
        for fare in fares {
            guard let fare, currency == nil || currency == fare.currency else { return nil }
            currency = fare.currency
            total += fare.amount
        }
        return currency.map { FareEstimate(amount: total, currency: $0) }
    }

    // MARK: Conflicts and changes

    /// Seconds the journey reaches place `index` after its "Be there by" time; nil when in time or not known yet.
    func lateness(at index: Int) -> Int? {
        guard index > 0, stops.indices.contains(index), let deadline = stops[index].arriveBy,
              let arrival = sections[index - 1].route?.endTime, arrival > deadline else { return nil }
        return Int(arrival.timeIntervalSince(deadline))
    }

    /// Places reached too late.
    var lateStops: [Int] { stops.indices.filter { lateness(at: $0) != nil } }

    /// What gets the journey to place `index` in time: the latest set departure before it (a set time or
    /// a night at a place in between) that holds the journey back, moved earlier; else the whole journey
    /// earlier. By how much: as much earlier as the section towards the place would have to leave for the
    /// latest way in time (`neededDeparture`), else by the lateness; in whole minutes. Nil when not late,
    /// when the ticket's ride is in between, or when the start would be in the past.
    func fix(forLateArrivalAt index: Int, now: Date = .now) -> Fix? {
        guard let late = lateness(at: index) else { return nil }
        var seconds = Double(late)
        if let needed = sections[index - 1].neededDeparture, let from = earliest(for: index - 1), from > needed {
            seconds = from.timeIntervalSince(needed)
        }
        let shift = max(60, (seconds / 60).rounded(.up) * 60)
        for j in stride(from: index - 1, through: 1, by: -1) {
            if let anchor, anchor.index == j { return nil }
            guard stops[j].leaveAt != nil || stops[j].overnight,
                  let arrival = sections[j - 1].route?.endTime, let leave = earliest(for: j), leave > arrival else { continue }
            return .leaveEarlier(stop: j, leave.addingTimeInterval(-shift))
        }
        if anchor.map({ $0.index < index }) == true { return nil }
        let start = date.addingTimeInterval(-shift)
        return start < now.addingTimeInterval(-60) ? nil : .startEarlier(start)
    }

    func apply(_ fix: Fix, now: Date = .now) {
        switch fix {
        case .startEarlier(let start):
            setDate(start, now: now)
        case let .leaveEarlier(stop, time):
            setLeaveAt(time, at: stop)
        }
    }

    /// Arriving at place `stop` in between and leaving it again, once both sections have a way.
    func change(at stop: Int) -> Change? {
        guard stop > 0, stop < stops.count - 1, let a = sections[stop - 1].route, let b = sections[stop].route else { return nil }
        return Change(arrival: a.endTime, departure: b.startTime, minimum: Self.minimumChange(from: a, to: b))
    }

    /// From a ride to a ride: `minimumChangeTime` plus walking from where one arrives to where the next
    /// leaves (a walk the sections do not include). Anything else (on foot, by bike, by car, or a section
    /// that starts with its own walk) needs nothing extra.
    nonisolated static func minimumChange(from a: Itinerary, to b: Itinerary) -> Int {
        guard let last = a.legs.last, let first = b.legs.first, last.isTransit, first.isTransit else { return 0 }
        let meters = last.to.coordinate.distance(to: first.from.coordinate)
        let walk = meters > 50 ? Int((meters / changeWalkSpeed).rounded()) : 0
        return minimumChangeTime + walk
    }

    /// A kept connection that can no longer be reached: the start is after it leaves, or the section in
    /// front arrives later than its departure minus the time to change.
    func isMissed(_ index: Int) -> Bool {
        guard sections.indices.contains(index), sections[index].pinned, let route = sections[index].route else { return false }
        guard index > 0 else { return route.startTime < date.addingTimeInterval(-60) }
        guard let before = sections[index - 1].route else { return false }
        return route.startTime.timeIntervalSince(before.endTime) < Double(Self.minimumChange(from: before, to: route))
    }

    var missedSections: [Int] { sections.indices.filter(isMissed) }

    /// What a section shows while it has no way: it waits for the one in front (which found nothing or
    /// failed), or for a place still to be chosen at either end.
    enum Waiting: Equatable { case place, sectionBefore }

    func waiting(_ index: Int) -> Waiting? {
        guard sections.indices.contains(index), sections[index].state == .idle else { return nil }
        if stops[index].place == nil || stops[index + 1].place == nil { return .place }
        if index > 0, sections[index - 1].state != .found { return .sectionBefore }
        return nil
    }

    // MARK: Searching

    private enum Outcome {
        case stale, cancelled, failed
        case found([Itinerary])
    }

    private func run(_ query: Query, _ mine: UUID) async -> Outcome {
        var result: [Itinerary]?
        if let ahead = prefetched.removeValue(forKey: query) {
            result = await ahead.value
            // Failed ahead (or cancelled with an old plan): asked once more, in turn.
            if result == nil, !Task.isCancelled { result = try? await search(query) }
        } else {
            result = try? await search(query)
        }
        guard token == mine else { return .stale }
        if Task.isCancelled { return .cancelled }
        guard let result else { return .failed }
        return .found(result)
    }

    private func query(for index: Int, current: LatLon?, time: Date, arriveBy: Bool = false) -> Query? {
        guard let from = stops[index].place, let to = stops[index + 1].place,
              let a = from.coordinate(current: current), let b = to.coordinate(current: current) else { return nil }
        return Query(from: a, to: b, stops: PlanStops(from: from.stopId, to: to.stopId), time: time, arriveBy: arriveBy,
                     mode: sections[index].mode, options: sections[index].searchOptions)
    }

    /// `plan(current:)` from where the phone is now: `locate` is asked (and waited for) only while a section still to
    /// be searched starts or ends at "Current location". The last known position can be from before the app was in
    /// the background: with it still at the destination, a drive of 15 min was "1 min" (12.12.2026).
    func plan(locate: @MainActor () async -> LatLon?) async {
        guard let first = sections.indices.first(where: { sections[$0].state != .found }) else { return }
        let needsPosition = sections.indices.contains { i in
            sections[i].state != .found && (stops[i].place == .currentLocation || stops[i + 1].place == .currentLocation)
        }
        guard needsPosition else { return await plan(current: nil) }
        let mine = UUID()
        token = mine
        sections[first].state = .loading
        let here = await locate()
        // Changed or searched again meanwhile: that search counts.
        guard token == mine else { return }
        sections[first].state = .idle
        guard !Task.isCancelled else { return }
        await plan(current: here)
    }

    /// Searches every section that has no way yet, in order. `current` stands in for "Current location".
    func plan(current: LatLon?, now: Date = .now) async {
        if leavesNow { date = now }
        let mine = UUID()
        token = mine
        prefetchIndependent(current: current)
        for i in sections.indices {
            if sections[i].state == .found { continue }
            guard let time = earliest(for: i), let base = query(for: i, current: current, time: time) else { return }
            sections[i].state = .loading
            let mode = sections[i].mode
            // The way to the ticket's ride: searched from a while before it, the latest that arrives in time.
            let ticketDeadline = anchor.flatMap { $0.index == i + 1 ? $0.time.addingTimeInterval(-Double(stops[i + 1].stay) * 60) : nil }
            var usable: [Itinerary]
            var chosen = 0
            var needed: Date?
            if let ticketDeadline {
                let searchTime = max(time, ticketDeadline.addingTimeInterval(-Self.leadForTicket))
                var q = base
                q.time = searchTime
                guard let found = await outcome(run(q, mine), at: i) else { return }
                usable = Self.usable(found, notBefore: searchTime, mode: mode).filter { $0.endTime <= ticketDeadline }
                // The latest that is still in time: no long wait at the station.
                chosen = max(0, usable.count - 1)
            } else if let deadline = stops[i + 1].arriveBy {
                // Be there by: the ways that arrive in time and leave once this section may start; the latest of them.
                var q = base
                q.time = deadline
                q.arriveBy = true
                guard let found = await outcome(run(q, mine), at: i) else { return }
                usable = Self.usable(found, notBefore: time, mode: mode).filter { $0.endTime <= deadline }
                chosen = max(0, usable.count - 1)
                if usable.isEmpty {
                    needed = found.filter { !$0.legs.isEmpty && $0.endTime <= deadline && !$0.isCancelled }.map(\.startTime).max()
                    // Not possible in time: the earliest way from when it may start, shown as late (`lateness`).
                    guard let later = await outcome(run(base, mine), at: i) else { return }
                    usable = Self.usable(later, notBefore: time, mode: mode)
                    chosen = 0
                }
            } else {
                guard let found = await outcome(run(base, mine), at: i) else { return }
                usable = Self.usable(found, notBefore: time, mode: mode)
            }
            sections[i].options = usable
            sections[i].chosen = chosen
            sections[i].neededDeparture = needed
            sections[i].state = usable.isEmpty ? .empty : .found
            if usable.isEmpty { return }
        }
    }

    /// Dec 2026, "Plan in sections is slow": sections are searched one after the other, because each starts when
    /// the one in front arrives. A section towards a "Be there by" place does not wait for that (it is searched
    /// backwards from the deadline), and one leaving a place at a set time usually does not either (unless the
    /// section in front arrives after it). Those searches start at once, side by side, and the loop in `plan`
    /// takes their answers when it gets there; a guess that turned out wrong is simply not used.
    func prefetchIndependent(current: LatLon?) {
        for task in prefetched.values { task.cancel() }
        prefetched = [:]
        let search = self.search
        for i in sections.indices where i > 0 && sections[i].state != .found {
            guard anchor == nil else { break }
            var guess: Query?
            if let deadline = stops[i + 1].arriveBy {
                guess = query(for: i, current: current, time: deadline, arriveBy: true)
            } else if let leave = stops[i].leaveAt {
                guess = query(for: i, current: current, time: leave)
            }
            guard let q = guess, prefetched[q] == nil else { continue }
            prefetched[q] = Task { try? await search(q) }
        }
    }

    /// The routes of a search, or nil when the plan stops here (the section's state then says why).
    private func outcome(_ outcome: Outcome, at index: Int) -> [Itinerary]? {
        switch outcome {
        case .stale: return nil
        // The screen went away mid-search: not a failure, the next search starts over here.
        case .cancelled: sections[index].state = .idle; return nil
        case .failed: sections[index].state = .failed; return nil
        case .found(let list): return list
        }
    }

    /// Earlier or later departures for a section, added to its list (the chosen one stays chosen).
    /// Later: from just after the last departure listed. Earlier: arriving just before the first arrival
    /// listed, still not before the section may start (`earliest`; the first section: not before `now`
    /// while the journey leaves now). Returns how many ways were added.
    @discardableResult
    func loadMore(_ direction: Direction, at index: Int, current: LatLon?, now: Date = .now) async -> Int {
        guard sections.indices.contains(index), sections[index].state == .found, sections[index].loadingMore == nil,
              let firstArrival = sections[index].options.map(\.endTime).min(),
              let lastDeparture = sections[index].options.map(\.startTime).max() else { return 0 }
        let time = direction == .later ? lastDeparture.addingTimeInterval(60) : firstArrival.addingTimeInterval(-60)
        guard let q = query(for: index, current: current, time: time, arriveBy: direction == .earlier) else { return 0 }
        let mine = token
        let id = sections[index].id
        sections[index].loadingMore = direction
        let result = try? await search(q)
        guard let i = sections.firstIndex(where: { $0.id == id }) else { return 0 }
        sections[i].loadingMore = nil
        guard token == mine, let found = result else { return 0 }
        let bound: Date = i == 0 ? (leavesNow ? now.addingTimeInterval(-60) : .distantPast) : (earliest(for: i) ?? .distantPast)
        let key = sections[i].route?.routeKey
        let before = sections[i].options.count
        let merged = Self.usable(sections[i].options + found, notBefore: bound, mode: sections[i].mode)
        sections[i].options = merged
        sections[i].chosen = merged.firstIndex { $0.routeKey == key } ?? 0
        return max(0, merged.count - before)
    }

    /// What can be taken: it leaves at `time` or later; earliest arrival first, the same rides once.
    /// Public transport sections list rides only (the walk is its own mode).
    nonisolated static func usable(_ found: [Itinerary], notBefore time: Date, mode: SectionMode) -> [Itinerary] {
        var seen = Set<String>()
        return found
            .filter { !$0.legs.isEmpty && $0.startTime >= time.addingTimeInterval(-30) && !$0.isCancelled }
            .filter { mode != .transit || !$0.isDirect }
            .filter { seen.insert($0.routeKey).inserted }
            .sorted { ($0.endTime, $0.startTime) < ($1.endTime, $1.startTime) }
    }

    nonisolated static let liveSearch: Search = { q in
        if let street = q.mode.streetMode {
            return try await TransitousClient.shared.streetRoutes(from: q.from, to: q.to, time: q.time, arriveBy: q.arriveBy, mode: street)
        }
        // Walking to the first stop of a section (Dec 2026): Park & Ride and shared bikes from the route options
        // made every section a search of up to half a minute, one after the other, and a car or a rented
        // bike is not waiting at a place in between anyway. A section by car or bike is its own way to travel.
        return try await TransitousClient.shared.plan(from: q.from, to: q.to, time: q.time, arriveBy: q.arriveBy,
                                                      options: q.options.applied(to: SectionPlanModel.sectionBase(RouteOptions.load())), stops: q.stops,
                                                      // Several sections are searched at once: without the next vehicles per
                                                      // ride each answer is about a third as large (Dec 2026, timeouts).
                                                      legAlternatives: false).itineraries
    }

    /// The route options for a section by public transport: the user's own, walking to the first stop.
    nonisolated static func sectionBase(_ options: RouteOptions) -> RouteOptions {
        var base = options
        base.firstMile = .walk
        base.sharing = false
        return base
    }

    // MARK: Drafts

    /// Worth keeping as a draft: at least two places, and more than Plan itself does (a place in between,
    /// a "Be there by", another way to travel or section options).
    var isWorthKeeping: Bool {
        stops.filter { $0.place != nil }.count >= 2
            && (stops.count > 2 || stops.contains { $0.arriveBy != nil }
                || sections.contains { $0.mode != .transit || !$0.searchOptions.isDefault })
    }

    /// The plan's layout (no ways found: they are searched again when it is opened).
    func draft(now: Date = .now) -> SectionPlanDraft {
        SectionPlanDraft(id: draftId, savedAt: now,
                         stops: stops.map { .init(place: $0.place, stay: $0.stay, leaveAt: $0.leaveAt, arriveBy: $0.arriveBy, overnight: $0.overnight) },
                         sections: sections.map { .init(mode: $0.mode, options: $0.searchOptions) },
                         date: leavesNow ? nil : date)
    }

    /// A draft opened again: times already past are dropped (it leaves now, without those set times).
    static func restore(_ draft: SectionPlanDraft, now: Date = .now, search: @escaping Search = SectionPlanModel.liveSearch) -> SectionPlanModel {
        let model = SectionPlanModel(places: draft.stops.map(\.place), date: now, search: search)
        model.draftId = draft.id
        for (i, saved) in draft.stops.enumerated() where model.stops.indices.contains(i) {
            model.stops[i].stay = max(0, saved.stay)
            model.stops[i].overnight = saved.overnight && i > 0 && i < model.stops.count - 1
            model.stops[i].leaveAt = saved.leaveAt.flatMap { $0 > now ? $0 : nil }
            model.stops[i].arriveBy = saved.arriveBy.flatMap { $0 > now ? $0 : nil }
        }
        for (i, saved) in draft.sections.enumerated() where model.sections.indices.contains(i) {
            model.sections[i].mode = saved.mode
            model.sections[i].searchOptions = saved.options
        }
        if let date = draft.date, date > now {
            model.date = date
            model.leavesNow = false
        }
        return model
    }
}
