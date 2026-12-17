// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Plan → "Whole day" (Dec 2026): every connection of the searched day, with a small chart of how many
/// leave each hour and the routes by hour. A tap opens the route.
struct DayOverviewView: View {
    @Environment(AppState.self) private var app
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss
    let onOpen: (Itinerary) -> Void
    @State private var routes: [Itinerary]?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if let routes {
                    if routes.isEmpty {
                        Text("No connections found for this day.").foregroundStyle(.secondary)
                    } else {
                        Section {
                            HourBars(counts: DayOverview.perHour(routes))
                                .listRowBackground(Color.clear)
                        } footer: {
                            Text(verbatim: L10n.f("%lld connections", routes.count))
                        }
                        ForEach(DayOverview.byHour(routes), id: \.hour) { group in
                            Section {
                                ForEach(group.routes, id: \.routeKey) { it in
                                    Button { dismiss(); onOpen(it) } label: { DayRouteRow(itinerary: it) }
                                        .buttonStyle(.pressableRow)
                                        .accessibilityIdentifier("dayRoute")
                                }
                            } header: {
                                Text(verbatim: String(format: "%02d:00", group.hour))
                            }
                            .inkCard()
                        }
                    }
                } else if failed {
                    Text("Could not load the connections. Try again in a moment.").foregroundStyle(.secondary)
                } else {
                    LogoLoader().frame(maxWidth: .infinity)
                }
            }
            .inkList()
            .navigationTitle("Whole day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Whole day").font(.headline)
                        Text(verbatim: "\(app.plan.from.title) → \(app.plan.to?.title ?? "")")
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .screenTrail("Whole day")
            .task {
                do { routes = try await app.plan.dayRoutes(current: location.coordinate) } catch { failed = true }
            }
        }
    }
}

/// How many connections leave in each hour: 24 thin bars, the busiest hour full height.
private struct HourBars: View {
    let counts: [Int]

    var body: some View {
        let top = max(counts.max() ?? 1, 1)
        VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<24, id: \.self) { h in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(counts[h] > 0 ? Color.ink : Color.inkFill)
                        .frame(height: max(3, 44 * CGFloat(counts[h]) / CGFloat(top)))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 44, alignment: .bottom)
            HStack {
                ForEach([0, 6, 12, 18], id: \.self) { h in
                    Text(verbatim: String(format: "%02d", h)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    if h != 18 { Spacer() }
                }
                Spacer()
                Text(verbatim: "24").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Connections per hour"))
    }
}

/// One route of the day: times, duration, changes and the first lines.
private struct DayRouteRow: View {
    let itinerary: Itinerary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "\(Fmt.time(itinerary.startTime, tz: itinerary.legs.first?.from.tz)) – \(Fmt.time(itinerary.endTime, tz: itinerary.legs.last?.to.tz))")
                    .font(.headline.monospacedDigit())
                if itinerary.hasRealtime {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.caption).foregroundStyle(Color.live)
                        .accessibilityLabel("Live data")
                }
                Spacer(minLength: 8)
                Text(verbatim: Fmt.duration(seconds: itinerary.duration)).font(.subheadline.weight(.semibold).monospacedDigit())
            }
            HStack(spacing: 8) {
                RouteStrip(itinerary: itinerary, showsTime: false)
                Spacer(minLength: 0)
                Text(verbatim: Fmt.changes(itinerary.transfers)).font(.footnote).foregroundStyle(.secondary).fixedSize()
            }
        }
        .opacity(itinerary.isCancelled ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}
