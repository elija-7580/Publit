// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import AuthenticationServices
import UIKit

// MARK: - Entry in Settings

/// First row in Settings: who is signed in, or that an account is possible (and optional).
struct AccountSettingsRow: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        NavigationLink { AccountView() } label: {
            HStack(spacing: 12) {
                Image(systemName: account.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                    .font(.title2)
                    .foregroundStyle(Color.ink)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(account.user?.shownName ?? L10n.t("Publit account"))
                            .foregroundStyle(Color.ink)
                        BetaBadge()
                    }
                    Text(account.isSignedIn ? L10n.t("Signed in · tickets, saved routes") : L10n.t("Sign in (optional)"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("settingsAccount")
    }
}

// MARK: - Beta

/// The account is still being finished (Dec 2026: signing in does not work for everyone yet), so it says so.
struct BetaBadge: View {
    var body: some View {
        Text("Beta")
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.onInk)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color.ink, in: Capsule())
            .accessibilityIdentifier("accountBeta")
    }
}

/// The first section of the account screens: what "beta" means here, and that Publit works without it.
struct AccountBetaNotice: View {
    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                BetaBadge()
                Text(L10n.t("The Publit account is still in beta: signing in may not work yet. Everything else in Publit works without an account."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - The account screen

struct AccountView: View {
    @Environment(AccountStore.self) private var account
    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var deletePassword = ""
    @State private var problem: String?

    var body: some View {
        List {
            AccountBetaNotice()
            if account.isSignedIn {
                signedIn
            } else {
                Section {
                    Text(L10n.t("With a Publit account your tickets are kept safe and also show on publit.eu and on another phone. If you like, your saved places and routes too. Publit works the same without an account."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                SignInForm()
            }
        }
        .inkList()
        .navigationTitle(L10n.t("Publit account"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await account.refresh() }
        .task { await account.refresh() }
    }

    @ViewBuilder
    private var signedIn: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(account.user?.shownName ?? "").font(.headline)
                if let email = account.user?.email, email != account.user?.shownName {
                    Text(verbatim: email).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
        AccountTicketsSection()
        AccountSyncSection()
        Section {
            Link(destination: PublitAccount.webAccountURL) {
                Label(L10n.t("Manage on publit.eu"), systemImage: "safari")
            }
            Button { confirmSignOut = true } label: {
                Label(L10n.t("Sign out"), systemImage: "rectangle.portrait.and.arrow.right")
            }
            .accessibilityIdentifier("accountSignOut")
            Button(role: .destructive) { confirmDelete = true } label: {
                Label(L10n.t("Delete account"), systemImage: "trash")
            }
        } footer: {
            if let problem { Text(problem).foregroundStyle(Color.danger) }
        }
        .confirmationDialog(L10n.t("Sign out on this iPhone?"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(L10n.t("Sign out"), role: .destructive) { Task { await account.signOut() } }
        } message: {
            Text(L10n.t("Your tickets stay in your account and come back when you sign in again."))
        }
        .alert(L10n.t("Delete account?"), isPresented: $confirmDelete) {
            if account.security?.password == true {
                SecureField(L10n.t("Password"), text: $deletePassword)
            }
            Button(L10n.t("Delete"), role: .destructive) {
                Task {
                    do { try await account.deleteAccount(password: deletePassword) } catch { problem = error.localizedDescription }
                    deletePassword = ""
                }
            }
            Button(L10n.t("Cancel"), role: .cancel) { deletePassword = "" }
        } message: {
            Text(L10n.t("Your account, its saved places and routes are deleted for good. Tickets you bought stay valid on the phone that shows them."))
        }
    }
}

// MARK: - Signing in

struct SignInForm: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var creating = false
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var notice: String?
    @State private var twoFactorTicket: String?
    @State private var code = ""

    var body: some View {
        Section {
            ForEach(account.providers, id: \.id) { provider in
                Button { Task { await withProvider(provider.id) } } label: {
                    Label(provider.id == "apple" ? L10n.t("Continue with Apple") : provider.id == "google" ? L10n.t("Continue with Google")
                          : L10n.f("Continue with %@", provider.name ?? provider.id),
                          systemImage: provider.id == "apple" ? "apple.logo" : "person.badge.key")
                }
                .disabled(busy)
                .accessibilityIdentifier("signIn-\(provider.id)")
            }
        } header: {
            Text(L10n.t("Sign in"))
        }
        Section {
            if creating {
                TextField(L10n.t("Name (optional)"), text: $name)
                    .textContentType(.name)
            }
            TextField(L10n.t("E-mail address"), text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(L10n.t("Password"), text: $password)
                .textContentType(creating ? .newPassword : .password)
            Button {
                Task { await withPassword() }
            } label: {
                HStack {
                    Text(creating ? L10n.t("Create account") : L10n.t("Sign in"))
                    if busy { Spacer(); ProgressView() }
                }
            }
            .disabled(busy || !email.contains("@") || password.count < (creating ? 10 : 1))
            .accessibilityIdentifier("signInEmail")
            Button(creating ? L10n.t("I already have an account") : L10n.t("Create a new account")) {
                creating.toggle(); problem = nil
            }
            if !creating {
                Button(L10n.t("Forgot password?")) { Task { await forgot() } }
                    .disabled(busy || !email.contains("@"))
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if creating { Text(L10n.t("At least 10 characters.")) }
                if let notice { Text(notice) }
                if let problem { Text(problem).foregroundStyle(Color.danger) }
            }
        }
        .task { await account.loadOptions() }
        .alert(L10n.t("Code from your authenticator app"), isPresented: Binding(get: { twoFactorTicket != nil }, set: { if !$0 { twoFactorTicket = nil } })) {
            TextField(L10n.t("Code"), text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
            Button(L10n.t("Sign in")) {
                guard let ticket = twoFactorTicket else { return }
                Task { await run { try await account.finishTwoFactor(ticket: ticket, code: code) }; code = "" }
            }
            Button(L10n.t("Cancel"), role: .cancel) { code = "" }
        }
    }

    private func withPassword() async {
        await run {
            twoFactorTicket = creating ? try await account.register(email: email, password: password, name: name)
                : try await account.signIn(email: email, password: password)
        }
    }

    private func withProvider(_ id: String) async {
        await run {
            twoFactorTicket = try await account.signIn(provider: id) { url in
                try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: PublitAccount.callbackScheme,
                                                                preferredBrowserSession: .shared)
            }
        }
    }

    private func forgot() async {
        await run {
            try await account.forgotPassword(email: email)
            notice = L10n.t("If there is an account with this address, a mail with a link is on its way.")
        }
    }

    private func run(_ work: () async throws -> Void) async {
        busy = true
        problem = nil
        defer { busy = false }
        do { try await work() } catch { problem = error.localizedDescription }
    }
}

/// Signing in as a sheet, from places that need an account (buying a ticket).
struct SignInSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                AccountBetaNotice()
                Section {
                    Text(L10n.t("Tickets you buy are kept in your Publit account, so they are safe and also on publit.eu."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                SignInForm()
            }
            .inkList()
            .navigationTitle(L10n.t("Publit account"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L10n.t("Cancel")) { dismiss() } } }
            .onChange(of: account.isSignedIn) { _, now in if now { dismiss() } }
        }
    }
}

// MARK: - Saved places and routes in the account

struct AccountSyncSection: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { account.syncOn }, set: { on in Task { await account.setSync(on) } })) {
                Label(L10n.t("Keep saved places and routes in my account"), systemImage: "arrow.triangle.2.circlepath")
            }
            .accessibilityIdentifier("accountSync")
            if account.syncOn {
                Link(destination: PublitAccount.webAccountURL) {
                    Label(L10n.t("See them on publit.eu"), systemImage: "safari")
                }
                if let last = account.lastSync {
                    Text(L10n.f("Last synced %@", last.formatted(date: .abbreviated, time: .shortened)))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(L10n.t("Saved places and routes"))
        } footer: {
            if let problem = account.syncProblem {
                Text(problem).foregroundStyle(Color.danger)
            } else {
                Text(L10n.t("Off by default. When on, Home, Work, saved stops, places, connections and trips with all their details are kept in your account and shown on publit.eu. Turning it off deletes them there.")
                     + " " + L10n.t("Your other phones with the same account get them too."))
            }
        }
    }
}

// MARK: - Tickets of the account

struct AccountTicketsSection: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        let current = account.currentTickets()
        let past = account.pastTickets()
        Section {
            if current.isEmpty {
                Text(L10n.t("No valid ticket right now. You buy tickets at a connection in the route planner."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(current) { entry in AccountTicketLink(entry: entry) }
        } header: {
            HStack {
                Text(L10n.t("My Publit tickets"))
                if account.loadingTickets { Spacer(); ProgressView().controlSize(.mini) }
            }
        }
        if !past.isEmpty {
            Section(L10n.t("Past tickets")) {
                ForEach(past.prefix(30)) { entry in AccountTicketLink(entry: entry) }
            }
        }
    }
}

struct AccountTicketLink: View {
    let entry: AccountTicketEntry

    var body: some View {
        NavigationLink { AccountTicketView(ticketId: entry.ticket.id) } label: {
            AccountTicketRow(ticket: entry.ticket)
        }
    }
}

struct AccountTicketRow: View {
    let ticket: AccountTicket

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "ticket.fill")
                .foregroundStyle(ticket.isCurrent() ? Color.signature : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ticket.name.text).foregroundStyle(Color.ink)
                Text(verbatim: "\(ticket.operator) · \(AccountTicketView.validity(ticket))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// One ticket: its code for the inspection (live from this phone where it is bound to it), what it is valid for.
struct AccountTicketView: View {
    let ticketId: String
    @Environment(AccountStore.self) private var account
    @State private var moving = false
    @State private var problem: String?

    private var entry: AccountTicketEntry? { account.tickets.first { $0.ticket.id == ticketId } }

    var body: some View {
        List {
            if let ticket = entry?.ticket {
                Section {
                    VStack(spacing: 12) {
                        codeView(ticket)
                        Text(ticket.name.text).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        Text(verbatim: ticket.operator).foregroundStyle(.secondary)
                        Text(verbatim: Self.validity(ticket)).font(.subheadline)
                        if ticket.isRevoked {
                            Text(L10n.t("Refunded, no longer valid")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.danger)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                if let text = ticket.description?.text, !text.isEmpty {
                    Section(L10n.t("Valid for")) { Text(text).font(.subheadline) }
                }
                Section {
                    LabeledContent(L10n.t("Ticket number"), value: ticket.id)
                    if let amount = ticket.amount, let currency = ticket.currency {
                        LabeledContent(L10n.t("Price"), value: TicketMoney.text(amount, currency))
                    }
                    Link(destination: PublitAccount.webAccountURL) {
                        Label(L10n.t("Print, Wallet or pass on: on publit.eu"), systemImage: "safari")
                    }
                } footer: {
                    if let problem { Text(problem).foregroundStyle(Color.danger) }
                }
            }
        }
        .inkList()
        .navigationTitle(L10n.t("Ticket"))
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func codeView(_ ticket: AccountTicket) -> some View {
        if !ticket.isCurrent() {
            EmptyView()
        } else if ticket.live == true, !account.isOnThisPhone(ticket) {
            VStack(spacing: 10) {
                Image(systemName: "iphone.and.arrow.forward").font(.largeTitle).foregroundStyle(.secondary)
                Text(L10n.t("This ticket is shown on another phone or in the browser. Bring it here to show it on this iPhone; the other copy then stops counting."))
                    .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button {
                    Task {
                        moving = true
                        defer { moving = false }
                        do { try await account.moveHere(ticket) } catch { problem = error.localizedDescription }
                    }
                } label: {
                    HStack { Text(L10n.t("Show on this iPhone")); if moving { ProgressView() } }
                }
                .buttonStyle(.ink)
                .disabled(moving)
            }
        } else {
            // A live code changes every 10 seconds, so a screenshot of it stops working.
            TimelineView(.periodic(from: .now, by: 10)) { context in
                if let text = account.code(for: ticket, at: context.date),
                   let image = BarcodeRenderer.image(TicketPass.Barcode(format: Self.format(ticket.symbology), message: text)) {
                    VStack(spacing: 6) {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 260)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(L10n.t("Ticket code"))
                        if ticket.live == true {
                            Label(L10n.t("Live code, renewed every 10 seconds"), systemImage: "dot.radiowaves.left.and.right")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    static func format(_ symbology: String?) -> TicketPass.Barcode.Format {
        switch symbology?.lowercased() {
        case "aztec": .aztec
        case "pdf417": .pdf417
        case "code128": .code128
        case "datamatrix", "data_matrix": .dataMatrix
        default: .qr
        }
    }

    static func validity(_ ticket: AccountTicket) -> String {
        let from = ticket.validFrom.formatted(date: .abbreviated, time: .shortened)
        let until = ticket.validUntil.formatted(date: Calendar.current.isDate(ticket.validFrom, inSameDayAs: ticket.validUntil) ? .omitted : .abbreviated, time: .shortened)
        return "\(from) – \(until)"
    }
}

enum TicketMoney {
    static func text(_ amount: Int, _ currency: String) -> String {
        (Decimal(amount) / 100).formatted(.currency(code: currency))
    }
}

/// Publit tickets of the account on the Tickets tab (only when signed in and there is one).
struct AccountTicketsCard: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        let current = account.currentTickets()
        if account.isSignedIn, !current.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.t("My Publit tickets")).font(.headline).padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(current) { entry in
                    NavigationLink { AccountTicketView(ticketId: entry.ticket.id) } label: {
                        HStack {
                            AccountTicketRow(ticket: entry.ticket)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Buying from a route

/// On a route: "Buy ticket · €2.40" when Publit sells a ticket for its rides. Shows nothing otherwise.
struct PublitTicketBuySection: View {
    let itinerary: Itinerary
    @Environment(AccountStore.self) private var account
    @State private var offers: [TicketOffer] = []
    @State private var total: TicketPrice?
    @State private var buying = false

    var body: some View {
        Group {
            if !offers.isEmpty {
                Section {
                    Button { buying = true } label: {
                        Label(total.map { L10n.f("Buy ticket · %@", TicketMoney.text($0.amount, $0.currency)) } ?? L10n.t("Buy ticket"),
                              systemImage: "ticket.fill")
                    }
                    .accessibilityIdentifier("buyPublitTicket")
                } header: {
                    Text(L10n.t("Tickets from Publit"))
                } footer: {
                    Text(offers.map { "\($0.name.text) (\($0.operator))" }.joined(separator: ", "))
                }
                .sheet(isPresented: $buying) { BuyTicketSheet(offers: offers, itinerary: itinerary) }
            }
        }
        .task(id: itinerary.id) {
            guard !itinerary.transitLegs.isEmpty else { return }
            let found = await account.offers(for: itinerary)
            offers = found.offers
            total = found.total
        }
    }
}

struct BuyTicketSheet: View {
    let offers: [TicketOffer]
    let itinerary: Itinerary
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var products: [String: TicketProduct] = [:]
    @State private var travellers = 1
    @State private var holderName = ""
    @State private var holderBorn = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var bought: [AccountTicket] = []
    @State private var signingIn = false

    private var needsHolder: Bool { products.values.contains(where: \.needsHolder) }
    private var anyGroup: Bool { products.values.contains(where: \.isGroup) }
    private var sum: Int { offers.reduce(0) { $0 + $1.price.amount * (products[$1.productId]?.isGroup == true ? 1 : travellers) } }
    private var holderOK: Bool { !needsHolder || (holderName.trimmingCharacters(in: .whitespaces).count >= 3 && Int(holderBorn).map { $0 >= 1900 } == true) }

    var body: some View {
        NavigationStack {
            List {
                if !bought.isEmpty {
                    Section {
                        Label(L10n.t("Bought. The ticket is in your account and on the Tickets tab."), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.ink)
                        ForEach(bought) { t in
                            NavigationLink { AccountTicketView(ticketId: t.id) } label: { AccountTicketRow(ticket: t) }
                        }
                    }
                } else {
                    Section {
                        ForEach(offers) { offer in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(offer.name.text).font(.headline)
                                    Spacer()
                                    Text(TicketMoney.text(offer.price.amount, offer.price.currency)).monospacedDigit()
                                }
                                Text(offer.operator).font(.subheadline).foregroundStyle(.secondary)
                                if let od = offer.od, let from = od.from.name, let to = od.to.name {
                                    Text(verbatim: "\(from) → \(to)").font(.footnote).foregroundStyle(.secondary)
                                }
                                if let text = products[offer.productId]?.description?.text, !text.isEmpty {
                                    Text(text).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Text(offers.count == 1 ? L10n.t("Ticket") : L10n.t("Tickets"))
                    }
                    if !anyGroup || offers.count > 1 {
                        Section {
                            Stepper(value: $travellers, in: 1...9) {
                                Text(L10n.f("Travellers: %d", travellers))
                            }
                        }
                    }
                    if needsHolder {
                        Section {
                            TextField(L10n.t("Full name"), text: $holderName).textContentType(.name)
                            TextField(L10n.t("Year of birth"), text: $holderBorn).keyboardType(.numberPad)
                        } header: {
                            Text(L10n.t("Personal ticket"))
                        } footer: {
                            Text(L10n.t("The name is printed on the ticket and checked against an ID."))
                        }
                    }
                    Section {
                        Button {
                            if account.isSignedIn { Task { await buy() } } else { signingIn = true }
                        } label: {
                            HStack {
                                Text(account.isSignedIn ? L10n.f("Pay %@", TicketMoney.text(sum, offers.first?.price.currency ?? "EUR"))
                                     : L10n.t("Sign in to buy"))
                                if busy { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(busy || !holderOK || products.count < offers.count)
                        .accessibilityIdentifier("payPublitTicket")
                    } footer: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.t("You pay on Stripe's secure page (card, Apple Pay). The ticket is bound to this iPhone and shows a live code."))
                            if let problem { Text(problem).foregroundStyle(Color.danger) }
                        }
                    }
                }
            }
            .inkList()
            .navigationTitle(L10n.t("Buy ticket"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(bought.isEmpty ? L10n.t("Cancel") : L10n.t("Done")) { dismiss() } } }
            .sheet(isPresented: $signingIn) { SignInSheet() }
            .task {
                for offer in offers where products[offer.productId] == nil {
                    do { products[offer.productId] = try await account.product(offer.productId) } catch { problem = error.localizedDescription }
                }
            }
        }
    }

    private func between(_ offer: TicketOffer) -> OrderRequest.Between? {
        guard let od = offer.od else { return nil }
        return OrderRequest.Between(from: OrderRequest.Stop(id: od.from.id, name: od.from.name), to: OrderRequest.Stop(id: od.to.id, name: od.to.name))
    }

    /// One order per ticket, one after the other; each pays on its own page.
    private func buy() async {
        busy = true
        problem = nil
        defer { busy = false }
        let departure = itinerary.firstTransitLeg?.startTime ?? itinerary.startTime
        do {
            for offer in offers {
                guard let product = products[offer.productId] else { continue }
                var start: Date?
                if product.start == "chosen", departure > Date.now.addingTimeInterval(5 * 60) {
                    start = product.wholeDays && Calendar.current.isDateInToday(departure) ? nil
                        : product.wholeDays ? Calendar.current.startOfDay(for: departure) : departure
                }
                let request = OrderRequest(
                    productId: offer.productId, travellers: product.isGroup ? 1 : travellers, start: start,
                    od: product.needsRoute ? between(offer) : nil,
                    holder: product.needsHolder ? OrderRequest.Holder(name: holderName.trimmingCharacters(in: .whitespaces), birthYear: Int(holderBorn) ?? 0) : nil,
                    deviceKey: account.deviceKey, locale: AccountStore.language)
                let ticket = try await account.buy(request) { url in
                    try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: PublitAccount.callbackScheme,
                                                                    preferredBrowserSession: .shared)
                }
                bought.append(ticket)
            }
        } catch {
            problem = error.localizedDescription
        }
    }
}
