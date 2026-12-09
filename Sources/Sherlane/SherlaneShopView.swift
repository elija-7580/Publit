// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The Shop: find a place to leave from and to arrive at, a day, the sellers' offers, a sandbox order for one offer, and that
/// order's status. Opened only when the server's switch is on (`SherlaneShop.isShown`); buying also needs the server's buying switch.
struct SherlaneShopView: View {
    @State private var fromText = ""
    @State private var toText = ""
    @State private var fromMatches: [SherlaneShop.Place] = []
    @State private var toMatches: [SherlaneShop.Place] = []
    @State private var fromPlace: SherlaneShop.Place?
    @State private var toPlace: SherlaneShop.Place?
    @State private var day = Date()
    @State private var givenName = ""
    @State private var familyName = ""
    @State private var results: [SherlaneShop.Result] = []
    @State private var searching = false
    @State private var searched = false
    @State private var order: SherlaneShop.Order?
    @State private var ordering = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                TextField(L10n.t("From"), text: $fromText)
                    .autocorrectionDisabled()
                    .onSubmit { Task { fromMatches = await places(fromText) } }
                ForEach(fromMatches) { place in
                    Button { fromPlace = place; fromMatches = []; fromText = place.name } label: { placeRow(place) }
                }
                TextField(L10n.t("To"), text: $toText)
                    .autocorrectionDisabled()
                    .onSubmit { Task { toMatches = await places(toText) } }
                ForEach(toMatches) { place in
                    Button { toPlace = place; toMatches = []; toText = place.name } label: { placeRow(place) }
                }
                DatePicker(L10n.t("Day"), selection: $day, displayedComponents: .date)
            } header: {
                Text("Where and when")
            } footer: {
                Text("Type a place and press return, then tap the place it means.")
            }

            Section {
                TextField(L10n.t("First name"), text: $givenName)
                    .textContentType(.givenName)
                TextField(L10n.t("Last name"), text: $familyName)
                    .textContentType(.familyName)
            } header: {
                Text("Traveller")
            } footer: {
                Text("The name on the ticket. Needed before you order.")
            }

            Section {
                Button {
                    Task { await search() }
                } label: {
                    if searching { ProgressView() } else { Text("Search tickets") }
                }
                .buttonStyle(.ink)
                .disabled(fromPlace == nil || toPlace == nil || searching)
            }

            if searched && results.isEmpty && !searching {
                Section { Text("No tickets found for this trip.").foregroundStyle(.secondary) }
            }

            if !results.isEmpty {
                Section {
                    ForEach(results, id: \.offer.offerRef) { result in
                        offerRow(result.offer)
                    }
                } header: {
                    Text("Offers")
                }
            }

            if let order {
                Section {
                    LabeledContent(L10n.t("Status"), value: order.statusName)
                    if let reference = order.bookingReference { LabeledContent(L10n.t("Booking"), value: reference) }
                    if let failure = order.failureCode { LabeledContent(L10n.t("Problem"), value: failure) }
                    Button(L10n.t("Check status again")) { Task { await refreshOrder(order.id) } }
                } header: {
                    Text("Your order")
                } footer: {
                    Text("This is a test order when the seller is a sandbox.")
                }
            }

            if let message {
                Section { InlineNotice(text: message, tint: .danger) }
            }
        }
        .inkList()
        .navigationTitle(L10n.t("Shop"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func placeRow(_ place: SherlaneShop.Place) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: place.name)
            if let parent = place.parentName { Text(verbatim: parent).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func offerRow(_ offer: SherlaneShop.Offer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: offer.carrierName ?? offer.sellerName)
            if let departure = offer.departure, let date = SherlaneDates.parse(departure) {
                Text(date, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            if let price = offer.price {
                Text(verbatim: SherlaneMoney.text(price.amount, price.currency))
            } else if let problem = offer.priceProblem {
                Text(verbatim: problem).font(.caption).foregroundStyle(.secondary)
            }
            Text(verbatim: offer.sellerName).font(.caption).foregroundStyle(.secondary)
            Button(L10n.t("Order a test ticket")) { Task { await buy(offer) } }
                .buttonStyle(.soft)
                .disabled(ordering || offer.price == nil)
        }
    }

    // MARK: Actions

    private func places(_ text: String) async -> [SherlaneShop.Place] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return [] }
        do {
            return try await SherlaneShop.placeSearch(query)
        } catch {
            message = ApiMessages.text(for: error)
            return []
        }
    }

    private func dayText() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: day)
    }

    private func search() async {
        guard let fromPlace, let toPlace else { return }
        searching = true
        message = nil
        defer { searching = false; searched = true }
        let request = SherlaneShop.SearchRequest(
            fromPlaceId: fromPlace.globalId,
            toPlaceId: toPlace.globalId,
            date: dayText(),
            travellers: [.init(ref: "traveller-1", type: "Adult", age: nil)],
            currency: nil,
            sort: nil,
            includeSandbox: false,
            showWithheld: false)
        do {
            results = try await SherlaneShop.search(request)
        } catch {
            results = []
            message = ApiMessages.text(for: error)
        }
    }

    /// One adult, named by the rider. The order is created by the server; nothing is paid here.
    private func buy(_ offer: SherlaneShop.Offer) async {
        let given = givenName.trimmingCharacters(in: .whitespaces)
        let family = familyName.trimmingCharacters(in: .whitespaces)
        guard !given.isEmpty, !family.isEmpty else {
            message = L10n.t("Enter your first and last name first.")
            return
        }
        ordering = true
        message = nil
        defer { ordering = false }
        do {
            let created = try await SherlaneShop.order(
                offerRef: offer.offerRef,
                travellers: [.init(givenName: given, familyName: family, bornOn: nil, type: 0)])
            order = created
        } catch {
            message = ApiMessages.text(for: error)
        }
    }

    private func refreshOrder(_ id: Int) async {
        do {
            order = try await SherlaneShop.orderStatus(id: id)
        } catch {
            message = ApiMessages.text(for: error)
        }
    }
}
