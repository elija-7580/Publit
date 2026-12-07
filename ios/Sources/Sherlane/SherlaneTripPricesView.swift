// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// One journey handed over from the map's "More details", for the sheet that prices it.
struct SherlanePricedTrip: Identifiable, Equatable {
    let id = UUID()
    let legs: [SherlaneLeg]
}

/// The trip's tickets and honest total, from `fares/price`. A failed call is an error with Try again, never a substitute price.
struct SherlaneTripPricesView: View {
    let legs: [SherlaneLeg]

    @State private var phase: Phase = .loading

    private enum Phase {
        case loading
        case loaded(SherlanePriceResponse)
        case failed
    }

    var body: some View {
        List {
            switch phase {
            case .loading:
                Section { ProgressView() }
            case .failed:
                Section {
                    Text(L10n.t("Couldn't get the prices for this trip."))
                    Button(L10n.t("Try again")) { Task { await load() } }
                }
            case .loaded(let response):
                loadedSections(response)
            }
        }
        .navigationTitle(L10n.t("Tickets and prices"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @ViewBuilder
    private func loadedSections(_ response: SherlanePriceResponse) -> some View {
        let lines = SherlanePriceSummary.ticketLines(response)
        Section(L10n.t("Tickets")) {
            if lines.isEmpty {
                Text(L10n.t("No ticket is needed for this trip."))
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                ticketRow(line)
            }
        }
        Section(L10n.t("Total")) {
            totalRows(response)
        }
        if let asOf = SherlanePriceSummary.earliestAsOf(response) {
            Section {
                Text(L10n.f("Prices as of %@", displayDate(asOf)))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func ticketRow(_ line: SherlanePriceSummary.TicketLine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.name)
            switch line.state {
            case .priced:
                if let amount = line.amount {
                    Text(amount, format: .currency(code: line.currency))
                }
            case .free:
                Text(L10n.t("Free"))
            case .unknown:
                Text(L10n.t("Price unknown"))
                    .foregroundStyle(.secondary)
            case .lookupFailed:
                Text(L10n.t("Price unknown: the price could not be checked just now."))
                    .foregroundStyle(.secondary)
            }
            if line.isStale {
                Text(L10n.t("Check this price: it has not been confirmed for a year."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !line.channels.isEmpty {
                Text(L10n.f("Buy: %@", line.channels.joined(separator: ", ")))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func totalRows(_ response: SherlanePriceResponse) -> some View {
        let totals = SherlanePriceSummary.totals(response)
        let complete = SherlanePriceSummary.isComplete(response)
        if totals.isEmpty {
            Text(L10n.t("Price unknown"))
        }
        ForEach(Array(totals.enumerated()), id: \.offset) { _, total in
            Text(total.amount, format: .currency(code: total.currency))
        }
        if !complete {
            Text(L10n.t("This total is partial: some legs or tickets have no confirmed price."))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func load() async {
        phase = .loading
        do {
            phase = .loaded(try await SherlaneFares.price(legs))
        } catch {
            phase = .failed
        }
    }

    /// `yyyy-MM-dd` as a day in the phone's style.
    private func displayDate(_ text: String) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: text) else { return text }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
