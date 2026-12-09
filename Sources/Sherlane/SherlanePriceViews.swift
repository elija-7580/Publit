// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Observation
import SwiftUI

/// The route's tickets and honest total from `fares/price`, as a section of the route screen. A failed call says so with
/// Try again, never a substitute price; a ticket with no price says "Price unknown", never zero.
struct SherlanePriceSection: View {
    let itinerary: Itinerary

    @State private var phase: Phase = .loading

    private enum Phase {
        case loading
        case loaded(SherlanePriceResponse)
        case failed(String)
    }

    var body: some View {
        if !itinerary.isDirect {
            Section {
                switch phase {
                case .loading:
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Checking prices…").foregroundStyle(.secondary)
                    }
                case .failed(let message):
                    VStack(alignment: .leading, spacing: 8) {
                        InlineNotice(text: message)
                        Button(L10n.t("Try again")) { Task { await load() } }
                            .buttonStyle(.soft)
                            .accessibilityIdentifier("sherlanePricesRetry")
                    }
                case .loaded(let response):
                    loaded(response)
                }
            } header: {
                Text("Prices")
            } footer: {
                Text("Prices from the operators' fare files and from staff, checked by Sherlane. Nothing is bought here.")
            }
            .inkCard()
            .task(id: itinerary.routeKey) { await load() }
        }
    }

    @ViewBuilder
    private func loaded(_ response: SherlanePriceResponse) -> some View {
        let lines = SherlanePriceSummary.ticketLines(response)
        if lines.isEmpty, SherlanePriceSummary.isComplete(response) {
            Text("No ticket is needed for this trip.")
        }
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            SherlaneTicketLineRow(line: line)
        }
        LabeledContent {
            Text(verbatim: SherlaneMoney.totals(response) ?? L10n.t("Price unknown"))
                .monospacedDigit()
                .foregroundStyle(SherlaneMoney.totals(response) == nil ? .secondary : Color.ink)
        } label: {
            Text("Total").font(.subheadline.weight(.semibold))
        }
        if !SherlanePriceSummary.isComplete(response) {
            Text("This total is partial: some legs or tickets have no confirmed price.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if response.groupedGreedily == true {
            Text("There may be a cheaper set of tickets for this trip.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if let asOf = SherlanePriceSummary.earliestAsOf(response) {
            Text(L10n.f("Prices as of %@", SherlaneMoney.day(asOf)))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        phase = .loading
        do {
            phase = .loaded(try await SherlaneFares.price(itinerary.legs.map { SherlaneLeg($0) }))
        } catch {
            if ApiMessages.isCancellation(error) { return }
            phase = .failed(L10n.t("Couldn't get the prices for this trip."))
        }
    }
}

/// One ticket of a price answer: its name, the price or why there is none, and where to buy it.
struct SherlaneTicketLineRow: View {
    let line: SherlanePriceSummary.TicketLine

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                switch line.state {
                case .priced:
                    if let amount = line.amount {
                        Text(verbatim: SherlaneMoney.text(amount, line.currency)).monospacedDigit()
                    } else {
                        Text("Price unknown").foregroundStyle(.secondary)
                    }
                case .free:
                    Text("Free")
                case .unknown, .lookupFailed:
                    Text("Price unknown").foregroundStyle(.secondary)
                }
            } label: {
                Text(verbatim: line.name.isEmpty ? L10n.t("Ticket") : line.name)
            }
            if line.state == .lookupFailed {
                Text("The price could not be checked just now.").font(.footnote).foregroundStyle(.secondary)
            }
            if line.isStale {
                Text("Check this price: it has not been confirmed for a year.").font(.footnote).foregroundStyle(.secondary)
            }
            if !line.channels.isEmpty {
                Text(L10n.f("Buy: %@", line.channels.joined(separator: ", "))).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// The planner's route cards priced in one call (`fares/price-many`), by route. A failed call is said once above the
/// routes, with Try again; a card then shows no price rather than a guess.
@MainActor
@Observable
final class SherlaneRoutePrices {
    private(set) var lines: [String: String] = [:]
    private(set) var failed = false
    @ObservationIgnored private var asked: [String] = []

    /// The card's price line, or nil while it is not known (not asked yet, a walk, or the call failed).
    func line(for itinerary: Itinerary) -> String? { lines[itinerary.routeKey] }

    /// Prices the routes not priced yet. At most 20 at a time, the order of the list.
    func load(_ itineraries: [Itinerary]) async {
        let wanted = itineraries.filter { !$0.isDirect && lines[$0.routeKey] == nil }.prefix(20)
        guard !wanted.isEmpty else { return }
        let keys = wanted.map(\.routeKey)
        guard keys != asked else { return }
        asked = keys
        do {
            let answers = try await SherlaneFares.priceMany(wanted.map { $0.legs.map { SherlaneLeg($0) } })
            failed = false
            for (key, answer) in zip(keys, answers) { lines[key] = SherlaneMoney.cardLine(answer) }
        } catch {
            if ApiMessages.isCancellation(error) { asked = []; return }
            asked = []
            failed = true
        }
    }

    func retry(_ itineraries: [Itinerary]) async {
        failed = false
        await load(itineraries)
    }
}
