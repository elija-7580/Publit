import SwiftUI

@MainActor
extension AppState {
    /// Same route again: same places, next week at the same time, in the Plan screen.
    func planAgain(_ t: SavedTrip) {
        plan.from = .place(SavedPlace(id: "trip-from-\(t.id)", name: t.fromName, subtitle: nil,
            lat: t.itinerary.legs.first?.from.lat ?? 0, lon: t.itinerary.legs.first?.from.lon ?? 0, stopId: nil))
        plan.to = .place(SavedPlace(id: "trip-to-\(t.id)", name: t.toName, subtitle: nil,
            lat: t.itinerary.legs.last?.to.lat ?? 0, lon: t.itinerary.legs.last?.to.lon ?? 0, stopId: nil))
        plan.timeMode = .departAt
        plan.date = PlanView.nextOccurrence(of: t.startTime)
        plan.searchStarted = true
        showPlan = true
    }
}

/// Picks the symbol of an own shortcut.
struct ShortcutSymbolMenu: View {
    let place: SavedPlace
    @Environment(FavoritesStore.self) private var favorites

    var body: some View {
        Menu {
            ForEach(SavedPlace.shortcutSymbols, id: \.self) { symbol in
                Button { favorites.setSymbol(symbol, for: place.id) } label: { Image(systemName: symbol) }
            }
        } label: {
            Label("Icon", systemImage: place.shownSymbol)
        }
    }
}

/// A saved line: badge, its direction (when saved for one) and stop, and the next times there.
struct SavedLineRow: View {
    let line: SavedLine
    @State private var next: [StopTime] = []

    var body: some View {
        HStack(spacing: 10) {
            LineBadge(line)
            VStack(alignment: .leading, spacing: 1) {
                if let h = line.headsign { Text(verbatim: "→ \(h)").font(.subheadline.weight(.semibold)).lineLimit(1) }
                Text(L10n.f("At %@", line.stopName)).font(line.headsign == nil ? .body : .caption)
                    .foregroundStyle(line.headsign == nil ? .primary : .secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if !next.isEmpty {
                Text(verbatim: next.prefix(2).map { Fmt.time($0.departureTime, tz: $0.place.tz) }.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(next.first?.realTime == true ? Color.live : .secondary)
            }
        }
        .task(id: line.id) {
            // Only for a line saved in one direction: the times say when to leave.
            guard line.directionId != nil,
                  let res = try? await TransitousClient.shared.departures(stopId: line.stopId, count: 60,
                                                                          radius: StopDeparturesView.stationRadius) else { return }
            next = Array(StopTime.upcoming(res.stopTimes).filter { line.matches($0) && !$0.isCancelled }.prefix(2))
        }
    }

    /// "→ Destination · At Stop", or "At Stop" for every direction.
    static func subtitle(_ line: SavedLine) -> String {
        let at = L10n.f("At %@", line.stopName)
        return line.headsign.map { "→ \($0) · \(at)" } ?? at
    }
}

/// A saved connection: from → to, and when the next one leaves (with its first line).
struct SavedConnectionRow: View {
    let connection: SavedConnection
    @State private var next: Itinerary?
    @State private var loaded = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.swap")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .frame(width: 34, height: 34)
                .background(Color.inkFill, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: connection.from.name).font(.body.weight(.semibold)).lineLimit(1)
                Text(verbatim: "→ " + connection.to.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let next {
                VStack(alignment: .trailing, spacing: 2) {
                    if let leg = next.firstTransitLeg { LineBadge(leg) }
                    Text(Fmt.time(next.firstDeparture ?? next.startTime))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(next.hasRealtime ? Color.live : .primary)
                }
            } else if !loaded {
                ProgressView().controlSize(.small)
            }
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: connection.id) {
            let res = try? await TransitousClient.shared.plan(
                from: connection.from.coordinate, to: connection.to.coordinate, time: nil, arriveBy: false,
                stops: PlanStops(from: connection.from.stopId, to: connection.to.stopId))
            next = res?.itineraries.first { !$0.isCancelled && ($0.firstDeparture ?? $0.startTime) > .now.addingTimeInterval(-60) }
            loaded = true
        }
    }
}
