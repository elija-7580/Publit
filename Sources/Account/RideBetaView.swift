// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import AuthenticationServices

enum RideCopy {
    static func text(_ key: String) -> String { NSLocalizedString(key, tableName: "TicketBeta", comment: "") }
    static var warning: String { text("Test ticket · Not valid for travel") }
    static var payment: String { text("Test payment · No charge") }
    static var sample: String { text("Try a purchase") }
}

/// The wallet example never calls a server, creates a pass or displays a scannable code.
struct RideBetaEntry: View {
    var leg: Leg? = nil
    @State private var open = false

    var body: some View {
        if TicketShop.isTestBuild {
            Button { open = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "ticket.fill").foregroundStyle(Color.signature).font(.title2)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(leg == nil ? L10n.t("Buy tickets in Publit") : L10n.t("Tickets for this ride"))
                            .font(.headline).foregroundStyle(Color.ink)
                        Text(leg == nil ? RideCopy.sample : RideCopy.payment).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    BetaBadge()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                }
                .padding(leg == nil ? 16 : 0)
                .background(leg == nil ? Color.inkFill : Color.clear, in: RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableRow)
            .accessibilityIdentifier(leg == nil ? "tryTicketPurchase" : "checkRideBeta")
            .sheet(isPresented: $open) { RideBetaSheet(leg: leg) }
        } else if leg == nil {
            SoonBanner(title: L10n.t("Buy tickets in Publit"), systemImage: "cart")
        }
    }
}

private struct RideBetaSheet: View {
    let leg: Leg?
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var browser
    @State private var fare: RideBeta.Fare?
    @State private var busy = false
    @State private var problem: String?
    @State private var done = false
    @State private var signingIn = false
    @State private var sampleDeparture = Date.now.addingTimeInterval(3600)
    @State private var offset = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack { BetaBadge(); Text(RideCopy.warning).font(.subheadline.weight(.semibold)) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "\(leg?.from.name ?? "Krems Bahnhof") → \(leg?.to.name ?? "Dürnstein")")
                            .font(.title3.bold())
                        Text(verbatim: fare?.seller ?? leg?.agencyName ?? "Publit Demo")
                            .foregroundStyle(.secondary)
                    }
                    if leg == nil && !done {
                        Picker(L10n.t("Departure"), selection: $offset) {
                            ForEach([0, 30, 60], id: \.self) { minutes in
                                Text(sampleDeparture.addingTimeInterval(Double(minutes * 60)), style: .time).tag(minutes)
                            }
                        }
                        .pickerStyle(.segmented)
                    } else {
                        LabeledContent(L10n.t("Departure")) {
                            Text(leg?.scheduledStartTime ?? sampleDeparture.addingTimeInterval(Double(offset * 60)),
                                 format: .dateTime.day().month().hour().minute()).monospacedDigit()
                        }
                    }
                    if let cents = fare?.offer.quote.amount ?? (leg == nil ? 1000 : nil) {
                        LabeledContent(L10n.t("Single ticket"), value: TicketMoney.text(cents, "EUR"))
                            .font(.headline)
                    }
                }
                Section {
                    if done {
                        Label(leg == nil ? RideCopy.warning : L10n.t("Your tickets are in the Tickets tab."),
                              systemImage: "checkmark.circle.fill")
                    } else if busy {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if leg == nil {
                        Button(RideCopy.sample) { done = true }.buttonStyle(.ink)
                            .accessibilityIdentifier("confirmTicketPreview")
                    } else if let fare {
                        Button(account.isSignedIn ? RideCopy.payment : L10n.t("Sign in to buy")) {
                            if !account.isSignedIn { signingIn = true }
                            else { Task { await pay(fare) } }
                        }.buttonStyle(.ink)
                    } else if problem != nil {
                        Button(L10n.t("Try again")) { Task { await load() } }
                    }
                    if let problem { Text(problem).foregroundStyle(.secondary) }
                } footer: {
                    if leg == nil {
                        Text(RideCopy.text("No charge. For a test ride, open a bus route in the planner."))
                    }
                }
            }
            .inkList()
            .environment(\.timeZone, TimeZone(identifier: "Europe/Vienna") ?? .current)
            .navigationTitle(done ? L10n.t("Ticket") : L10n.t("Buy ticket"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.t("Done")) { dismiss() } } }
            .sheet(isPresented: $signingIn) { SignInSheet() }
            .task { await load() }
        }
    }

    private func load() async {
        guard let leg, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            fare = try await RideBeta.quote(leg, client: account.client)
            problem = fare == nil ? L10n.t("No ticket for this trip") : nil
        } catch {
            problem = L10n.t("Tickets cannot be bought right now. Please try again later.")
        }
    }

    private func pay(_ selected: RideBeta.Fare) async {
        guard !busy, !done else { return }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            _ = try await account.buyBeta(selected) { url in
                try await browser.authenticate(using: url, callbackURLScheme: PublitAccount.callbackScheme,
                                               preferredBrowserSession: .shared)
            }
            done = true
        } catch {
            if Double(selected.offer.expiresAt) <= Date.now.timeIntervalSince1970 * 1000 { fare = nil }
            problem = error.localizedDescription
        }
    }
}
