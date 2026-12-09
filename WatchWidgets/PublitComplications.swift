// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AppIntents
import SwiftUI
import WidgetKit

/// Apple Watch complications (#18, #222): the next departure at the stop nearest to the watch or at a saved
/// stop (optionally one line and direction), the countdown to the next ride of the trip under way, and one
/// tap into Publit. The trip under way also shows in the Smart Stack as the iPhone's Live Activity.
@main
struct PublitComplications: WidgetBundle {
    var body: some Widget {
        NextDepartureComplication()
        OpenPublitComplication()
    }
}

struct NextDepartureEntry: TimelineEntry {
    let date: Date
    let stop: NearbyBoardStop?
    var noLocation = false
    /// Location is allowed but there was no position in time: "Waiting for your location…", not "Location needed".
    var waiting = false
    /// The trip under way when the entry was made (countdown to its next ride until it has arrived).
    var trip: ComplicationTrip? = nil

    /// Departures still ahead at this entry's time.
    var upcoming: [WidgetDeparture] { stop?.departures.filter { $0.time > date.addingTimeInterval(-30) } ?? [] }

    /// The trip, while it has not arrived at this entry's time.
    var activeTrip: ComplicationTrip? { trip.flatMap { $0.end >= date ? $0 : nil } }

    /// Where a tap leads: the trip under way, else the next departure's whole trip (#222), else the stop's board.
    var link: URL? {
        if let trip = activeTrip { return DeepLink.trip(trip.id).url }
        guard let stop else { return nil }
        if let next = upcoming.first, !next.tripId.isEmpty {
            return DepartureRef(tripId: next.tripId, stopId: next.stopId ?? stop.id, stopName: stop.name,
                                lat: stop.lat, lon: stop.lon, time: next.time).url
        }
        return stop.deepLink
    }
}

struct NextDepartureProvider: AppIntentTimelineProvider {
    /// Saved stops offered as ready-made complications, with up to two lines each.
    static let recommendedStops = 8
    static let recommendedLinesPerStop = 2

    func placeholder(in context: Context) -> NextDepartureEntry { NextDepartureEntry(date: .now, stop: nil) }

    func snapshot(for configuration: NextDepartureIntent, in context: Context) async -> NextDepartureEntry {
        await load(configuration, now: .now)
    }

    func timeline(for configuration: NextDepartureIntent, in context: Context) async -> Timeline<NextDepartureEntry> {
        let now = Date()
        let first = await load(configuration, now: now)
        // One entry after each departure and each ride of the trip, so the next one moves up without a new request.
        var times = first.upcoming.prefix(8).map { $0.time.addingTimeInterval(30) }
        if let trip = first.trip {
            times += trip.legs.map { $0.departure.addingTimeInterval(30) }
            times.append(trip.end.addingTimeInterval(60))
        }
        let later = Set(times.filter { $0 > now }).sorted().prefix(16).map {
            NextDepartureEntry(date: $0, stop: first.stop, noLocation: first.noLocation, waiting: first.waiting, trip: first.trip)
        }
        return Timeline(entries: [first] + later, policy: .after(now.addingTimeInterval(15 * 60)))
    }

    /// watchOS has no settings screen for complications: it offers these. The nearest stop first, then the
    /// saved stops the watch app left in the App Group, each also with the lines seen there most.
    func recommendations() -> [AppIntentRecommendation<NextDepartureIntent>] {
        var list = [AppIntentRecommendation(intent: NextDepartureIntent(stop: nil), description: LocalizedStringResource("Nearest stop"))]
        for stop in ComplicationStore.read().stops.prefix(Self.recommendedStops) {
            let entity = WatchStopEntity(stop)
            list.append(AppIntentRecommendation(intent: NextDepartureIntent(stop: entity), description: stop.name))
            for line in stop.lines.prefix(Self.recommendedLinesPerStop) {
                let title = [stop.name, line.line].joined(separator: " · ") + (line.direction.map { " → \($0)" } ?? "")
                list.append(AppIntentRecommendation(intent: NextDepartureIntent(stop: entity, line: line.line, direction: line.direction),
                                                    description: title))
            }
        }
        return list
    }

    private func load(_ configuration: NextDepartureIntent, now: Date) async -> NextDepartureEntry {
        let trip = configuration.showTrip ? ComplicationStore.read().tripUnderWay(now: now) : nil
        let line = configuration.line, direction = configuration.direction
        func keep(_ d: WidgetDeparture) -> Bool {
            ComplicationFilter.matches(line: d.lineName, direction: d.headsign, wantLine: line, wantDirection: direction)
        }
        if let chosen = configuration.stop {
            let stop = await savedStop(chosen, now: now, filtered: line != nil || direction != nil, keep: keep)
            return NextDepartureEntry(date: now, stop: stop, trip: trip)
        }
        // Its own fix, else where the watch app last found the watch, else the first saved stop: "Location
        // needed" only when there is none of these (testers saw it with location allowed).
        let fix = await OneShotLocator.locate(timeout: 5)
        if let fix { ComplicationStore.notePosition(fix) }
        guard let here = fix ?? ComplicationStore.lastPosition(now: now) else {
            if let first = ComplicationStore.read().stops.first {
                let stop = await savedStop(WatchStopEntity(first), now: now, filtered: line != nil || direction != nil, keep: keep)
                return NextDepartureEntry(date: now, stop: stop, trip: trip)
            }
            let allowed = await OneShotLocator.mayLocate()
            return NextDepartureEntry(date: now, stop: nil, noLocation: trip == nil && !allowed,
                                      waiting: trip == nil && allowed, trip: trip)
        }
        let nearest = (try? await NearbyBoard.load(at: here, favorites: [], limit: 1, now: now))?.first
        let stop = nearest.map {
            NearbyBoardStop(id: $0.id, name: $0.name, lat: $0.lat, lon: $0.lon, distance: $0.distance,
                            favorite: false, departures: $0.departures.filter(keep))
        }
        return NextDepartureEntry(date: now, stop: stop, trip: trip)
    }

    /// The departures at a chosen stop (its platforms close by too, as the nearby widget does). With a line
    /// filter more are asked for, so a line that runs less often still has some.
    private func savedStop(_ chosen: WatchStopEntity, now: Date, filtered: Bool,
                           keep: (WidgetDeparture) -> Bool) async -> NearbyBoardStop {
        let res = try? await TransitousClient.shared.departures(stopId: chosen.stopId, count: filtered ? 60 : 20, radius: 150)
        let list = StopTime.upcoming(res?.stopTimes ?? [], now: now).map(WidgetDeparture.init).filter(keep)
        return NearbyBoardStop(id: chosen.stopId, name: chosen.name, lat: chosen.lat, lon: chosen.lon, distance: nil,
                               favorite: true, departures: Array(list.prefix(NearbyBoard.perStop)))
    }
}

struct NextDepartureComplication: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "nextDeparture", intent: NextDepartureIntent.self, provider: NextDepartureProvider()) { entry in
            NextDepartureView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(entry.link)
        }
        .configurationDisplayName("Next departure")
        .description("The next departure at the stop nearest to you or at a saved stop.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct NextDepartureView: View {
    let entry: NextDepartureEntry

    var body: some View {
        Group {
            if let trip = entry.activeTrip {
                TripCountdownView(trip: trip, date: entry.date)
            } else {
                DepartureBoardView(entry: entry)
            }
        }
        // The slots are fixed (rectangular about three lines, circular some 40 pt): with the largest text
        // sizes the third line and the countdown were cut off (wish #55). Text stays this size at most.
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// The trip under way: the next ride with the countdown to its departure; after the last ride, the arrival.
struct TripCountdownView: View {
    let trip: ComplicationTrip
    let date: Date
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let next = trip.nextLeg(at: date)
        let target = next?.departure ?? trip.end
        switch family {
        case .accessoryCircular:
            CircularSlot {
                if let next {
                    Text(verbatim: next.line).font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
                } else {
                    Image(systemName: "flag.checkered").font(.system(size: 12, weight: .bold))
                }
                SlotCountdown(target: target, now: date, tz: next?.tz)
            }
        case .accessoryCorner:
            Image(systemName: next == nil ? "flag.checkered" : "tram.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    if let next { Text(verbatim: "\(next.line) \(Fmt.time(next.departure, tz: next.tz))") } else { Text(verbatim: trip.toName) }
                }
        case .accessoryInline:
            // One line of the watch face: the stop goes first when it does not fit.
            if let next {
                ViewThatFits {
                    Text(verbatim: "\(next.line) \(Fmt.time(next.departure, tz: next.tz)) · \(next.fromName)")
                    Text(verbatim: "\(next.line) \(Fmt.time(next.departure, tz: next.tz))")
                }
            } else {
                ViewThatFits {
                    Text(verbatim: "\(trip.toName) \(Fmt.time(trip.end))")
                    Text(verbatim: Fmt.time(trip.end))
                }
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: next?.fromName ?? trip.toName).font(.headline)
                    .lineLimit(1).minimumScaleFactor(0.75).widgetAccentable()
                if let next {
                    HStack(spacing: 4) {
                        Text(verbatim: next.line).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                            .layoutPriority(1)
                        Text(verbatim: TransitLabels.clean(next.headsign) ?? "").font(.caption).lineLimit(1)
                    }
                }
                HStack(spacing: 4) {
                    Text(next == nil ? "Arrive in" : "Departs in").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(timerInterval: date...max(date, target), countsDown: true)
                        .font(.caption.monospacedDigit()).lineLimit(1).layoutPriority(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The next departures at the stop.
struct DepartureBoardView: View {
    let entry: NextDepartureEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let next = entry.upcoming.first
        switch family {
        case .accessoryCircular:
            CircularSlot {
                Text(verbatim: next?.lineName ?? "–").font(.system(size: 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
                if let next { SlotCountdown(target: next.time, now: entry.date, tz: next.tz) }
            }
        case .accessoryCorner:
            Image(systemName: "tram.fill")
                .font(.title3)
                .widgetAccentable()
                .widgetLabel {
                    if let next { Text(verbatim: "\(next.lineName) \(Fmt.time(next.time, tz: next.tz))") } else { Text(verbatim: "Publit") }
                }
        case .accessoryInline:
            if let next {
                ViewThatFits {
                    Text(verbatim: "\(next.lineName) \(Fmt.time(next.time, tz: next.tz)) · \(entry.stop?.name ?? "")")
                    Text(verbatim: "\(next.lineName) \(Fmt.time(next.time, tz: next.tz))")
                }
            } else {
                Text("No departures soon")
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.stop?.name ?? "Publit").font(.headline)
                    .lineLimit(1).minimumScaleFactor(0.75).widgetAccentable()
                if entry.noLocation {
                    Text("Location needed").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else if entry.waiting {
                    Text("Waiting for your location…").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else if entry.upcoming.isEmpty {
                    Text("No departures soon").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                // Two rows when they fit, else one (smaller watches, larger text): never cut off (wish #55).
                ViewThatFits(in: .vertical) {
                    rows(2)
                    rows(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func rows(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(entry.upcoming.prefix(count)) { d in
                HStack(spacing: 3) {
                    Text(verbatim: d.lineName).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .layoutPriority(1)
                    Text(verbatim: TransitLabels.clean(d.headsign) ?? "").font(.caption).lineLimit(1)
                    Spacer(minLength: 2)
                    // The time is never cut: the direction gives way first.
                    Text(Fmt.time(d.time, tz: d.tz)).font(.caption.monospacedDigit()).strikethrough(d.cancelled)
                        .lineLimit(1).fixedSize().layoutPriority(2)
                }
            }
        }
    }
}

/// The round slot: the system's backdrop behind two short lines, both in the accent tint.
private struct CircularSlot<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) { content }
                .padding(.horizontal, 3)
        }
        .widgetAccentable()
    }
}

/// The countdown in the round slot: minutes and seconds within the hour ("12:34"); further ahead the clock
/// time. A running timer does not shrink, and "1:02:03" was wider than the slot (wish #55).
private struct SlotCountdown: View {
    let target: Date
    let now: Date
    var tz: String? = nil

    var body: some View {
        Group {
            if target.timeIntervalSince(now) < 3600 {
                Text(timerInterval: now...max(now, target), countsDown: true, showsHours: false)
            } else {
                Text(verbatim: Fmt.time(target, tz: tz))
            }
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .multilineTextAlignment(.center)
        .lineLimit(1)
    }
}

/// The Publit logo on the watch face: one tap opens the app (the trip under way opens by itself).
struct OpenPublitComplication: Widget {
    struct Entry: TimelineEntry { let date: Date }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry(date: .now)], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "openPublit", provider: Provider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "tram.fill").font(.title3.weight(.semibold)).widgetAccentable()
            }
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Publit")
        .description("Opens Publit.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}
