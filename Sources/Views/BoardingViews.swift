import SwiftUI

/// Where to go, at a glance: the stop (and platform) to get on at, for a quick look before leaving.
struct BoardingLine: View {
    let itinerary: Itinerary

    var body: some View {
        if let leg = itinerary.firstTransitLeg {
            let walk = itinerary.legs.prefix { !$0.isTransit }.reduce(0) { $0 + $1.duration }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: walk >= Self.walkWorthSaying ? "figure.walk" : "mappin.and.ellipse")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                // One line in the list: a long stop name shrinks a little before it wraps the row.
                Text(verbatim: Self.text(leg: leg, walkSeconds: walk))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("boardingLine")
        }
    }

    /// From this walk on the line says "Walk to …"; a minute inside the station or across the
    /// square is boarding there, not a walk worth a line.
    static let walkWorthSaying = RideDeparture.minimumWalkSeconds

    /// "Walk to Hauptbahnhof · Pl. 3 · 4 min" or "Board at Hauptbahnhof · Pl. 3".
    static func text(leg: Leg, walkSeconds: Int) -> String {
        let walks = walkSeconds >= walkWorthSaying
        var parts = [walks ? L10n.f("Walk to %@", leg.from.name) : L10n.f("Board at %@", leg.from.name)]
        if let track = TransitLabels.clean(leg.from.track) { parts.append(PlatformWord.short(track, mode: leg.mode)) }
        if walks { parts.append(Fmt.duration(seconds: walkSeconds)) }
        return parts.joined(separator: " · ")
    }
}

/// The two facts under a route's bar, each with its own symbol: where you get on, with the walk
/// there and when the ride itself leaves ("🚶 6 min  Unter-Meisling Ort · Pl. 3 · 10:58", wish #34),
/// and on the right how often you change.
/// Replaces one run of text joined by dots ("2 changes · Walk to … · 6 min", feedback on build 113).
struct RouteFacts: View {
    let itinerary: Itinerary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let leg = itinerary.firstTransitLeg {
                let walk = RideDeparture.walkSeconds(before: itinerary)
                let walks = walk >= BoardingLine.walkWorthSaying
                let live = !Connectivity.shared.isOffline
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    // A drive or a bike ride to the station shows its own symbol, not a walker (#308).
                    Image(systemName: walks ? (RideDeparture.accessLeg(before: itinerary)?.streetSymbol ?? "figure.walk")
                          : "mappin.and.ellipse").imageScale(.small)
                    if walks {
                        Text(verbatim: Fmt.duration(seconds: walk)).fontWeight(.semibold).monospacedDigit()
                            .fixedSize()
                    }
                    // The stop name gives way first on a narrow phone; the departure time stays whole.
                    Text(verbatim: Self.stop(leg)).lineLimit(1).truncationMode(.tail)
                    if let departure = RideDeparture.make(itinerary, live: live) {
                        RideDepartureTime(departure: departure)
                            .fixedSize()
                            .layoutPriority(1)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(RideDeparture.boardingSpoken(itinerary, live: live) ?? "")
                .accessibilityIdentifier("boardingLine")
            } else {
                let meters = itinerary.legs.compactMap(\.distance).reduce(0, +)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "figure.walk").imageScale(.small)
                    Text(verbatim: meters > 0 ? Fmt.distance(meters: meters) : Fmt.duration(seconds: itinerary.duration))
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("boardingLine")
            }
            Spacer(minLength: 0)
            if !itinerary.isDirect {
                let changeAdvice = ExitAdvice.firstChange(itinerary.legs)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: itinerary.transfers == 0 ? "arrow.right" : "arrow.triangle.swap").imageScale(.small)
                    Text(verbatim: Fmt.changes(itinerary.transfers))
                    // Where to board for the first change (front, middle, back), as in the route's steps.
                    if let part = changeAdvice?.part { TrainPartGlyph(part: part) }
                }
                .accessibilityValue(Text(verbatim: changeAdvice?.boardText ?? ""))
                .fixedSize()
                .layoutPriority(1)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("changesLine")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    /// "Unter-Meisling Ort · Pl. 3": the stop where the first ride starts, with its platform.
    static func stop(_ leg: Leg) -> String {
        var parts = [leg.from.name]
        if let track = TransitLabels.clean(leg.from.track) { parts.append(PlatformWord.short(track, mode: leg.mode)) }
        return parts.joined(separator: " · ")
    }
}

/// "· 10:58" after the boarding stop: the first ride's own departure. Live and on time in the live
/// colour, late in the delay colour with "+3" after it (as in the live trip bar), cancelled struck
/// through in red (as on the departure board); timetable times stay grey.
struct RideDepartureTime: View {
    let departure: RideDeparture

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(verbatim: "· ")
            Text(verbatim: departure.time)
                .fontWeight(.semibold).monospacedDigit()
                .strikethrough(departure.isCancelled, color: Color.danger)
                .foregroundStyle(tint)
            if let mark = departure.delayMark {
                Text(verbatim: mark)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.delay)
            }
        }
        .lineLimit(1)
        .accessibilityIdentifier("rideDeparture")
    }

    private var tint: Color {
        if departure.isCancelled { return .danger }
        if departure.delayMinutes > 0 { return .delay }
        return departure.isLive ? .live : .secondary
    }
}

/// Every boarding and the final stop in a few lines (route detail, above the full steps):
/// time, line, stop and platform, direction.
struct BoardingSteps: View {
    let itinerary: Itinerary

    var body: some View {
        let legs = itinerary.transitLegs
        if !legs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(legs.enumerated()), id: \.offset) { _, leg in
                    row(time: leg.startTime, tz: leg.from.tz, badge: leg,
                        title: L10n.f("Board at %@", leg.from.name), track: leg.from.track, mode: leg.mode,
                        detail: leg.shownDirection.map { L10n.f("→ %@", $0) })
                }
                if let last = legs.last {
                    row(time: last.endTime, tz: last.to.tz, badge: nil,
                        title: L10n.f("Get off at %@", last.to.name), track: last.to.track, mode: last.mode, detail: nil)
                }
            }
            .padding(.vertical, 2)
            .accessibilityIdentifier("boardingSteps")
        }
    }

    private func row(time: Date, tz: String?, badge: Leg?, title: String, track: String?, mode: String? = nil, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(Fmt.time(time, tz: tz))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(width: TimelineTime.width, alignment: .leading)
            // One column for the line badges, so every stop name starts at the same place.
            Group {
                if let badge {
                    LineBadge(badge, compact: true)
                } else {
                    Image(systemName: "flag.checkered").font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(verbatim: title).font(.subheadline.weight(.medium)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let t = TransitLabels.clean(track) {
                        Text(verbatim: "· " + PlatformWord.short(t, mode: mode)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let detail {
                    Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
