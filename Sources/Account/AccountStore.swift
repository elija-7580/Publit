// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation
import Security
import CryptoKit
import UIKit

/// The signed-in Publit account on this phone. The session token and the phone's ticket key live in the
/// keychain (this device only, never in a backup). Without an account nothing here does anything.
@MainActor
@Observable
final class AccountStore {
    static let shared = AccountStore()

    private(set) var user: AccountUser?
    private(set) var security: AccountSecurity?
    private(set) var tickets: [AccountTicketEntry] = []
    private(set) var providers: [AccountProvider] = []
    private(set) var syncOn: Bool
    private(set) var lastSync: Date?
    private(set) var syncProblem: String?
    private(set) var loadingTickets = false

    var isSignedIn: Bool { token != nil }

    @ObservationIgnored private var token: String?
    @ObservationIgnored let client = AccountClient()
    @ObservationIgnored private let ticketFile = JSONFile<[AccountTicketEntry]>(name: "account-tickets.json")
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private weak var favorites: FavoritesStore?
    @ObservationIgnored private weak var trips: TripStore?
    @ObservationIgnored private var pendingSync: Task<Void, Never>?
    @ObservationIgnored private var syncing = false

    private static let userKey = "publit.account.user"
    private static let syncKey = "publit.account.sync"
    private static let sentKey = "publit.account.syncSent"
    private static let lastSyncKey = "publit.account.lastSync"

    private init() {
        token = Keychain.read("session")
        syncOn = defaults.bool(forKey: Self.syncKey)
        lastSync = defaults.object(forKey: Self.lastSyncKey) as? Date
        if token != nil {
            user = defaults.data(forKey: Self.userKey).flatMap { try? JSONDecoder().decode(AccountUser.self, from: $0) }
            tickets = ticketFile.loadList() ?? []
        }
    }

    /// At launch: the stores whose saved items are synced when the person switched it on.
    func attach(favorites: FavoritesStore, trips: TripStore) {
        self.favorites = favorites
        self.trips = trips
        guard isSignedIn else { return }
        Task {
            await refresh()
            if syncOn { await syncNow() }
        }
    }

    // MARK: Signing in

    func loadOptions() async {
        if let options = try? await client.get("/v1/auth/options", as: AccountOptions.self) { providers = options.providers }
    }

    /// E-mail and password. Returns the two-factor ticket when a code is needed.
    func signIn(email: String, password: String) async throws -> String? {
        struct Body: Encodable { let kind = "passenger"; let email: String; let password: String }
        return try await enter(client.post("/v1/auth/login", Body(email: email.trimmingCharacters(in: .whitespaces), password: password), as: AccountSignIn.self))
    }

    func register(email: String, password: String, name: String) async throws -> String? {
        struct Body: Encodable { let kind = "passenger"; let email: String; let password: String; let name: String?; let locale: String }
        let body = Body(email: email.trimmingCharacters(in: .whitespaces), password: password,
                        name: name.trimmingCharacters(in: .whitespaces).isEmpty ? nil : name, locale: Self.language)
        return try await enter(client.post("/v1/auth/register", body, as: AccountSignIn.self))
    }

    func finishTwoFactor(ticket: String, code: String) async throws {
        struct Body: Encodable { let ticket: String; let code: String }
        _ = try await enter(client.post("/v1/auth/mfa", Body(ticket: ticket, code: code.filter { !$0.isWhitespace }), as: AccountSignIn.self))
    }

    func forgotPassword(email: String) async throws {
        struct Body: Encodable { let kind = "passenger"; let email: String; let locale: String }
        struct Answer: Decodable { let ok: Bool? }
        _ = try await client.post("/v1/auth/forgot", Body(email: email.trimmingCharacters(in: .whitespaces), locale: Self.language), as: Answer.self)
    }

    /// Google or Apple: the provider's page opens in a browser sheet (`open`), which closes on `publit://auth/oidc`.
    /// Only this app knows the secret behind `bind`, so a code that leaks elsewhere is of no use.
    func signIn(provider: String, open: (URL) async throws -> URL) async throws -> String? {
        let secret = Self.randomSecret()
        let bind = SHA256.hash(data: Data(secret.utf8)).map { String(format: "%02x", $0) }.joined()
        struct Start: Encodable { let kind = "passenger"; let bind: String; let app = true }
        struct Started: Decodable { let url: URL }
        let started = try await client.post("/v1/auth/oidc/\(provider)/start", Start(bind: bind), as: Started.self)
        let back: URL
        do { back = try await open(started.url) } catch { throw AccountError(error: "cancelled", message: nil) }
        let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let failure = items.first(where: { $0.name == "error" })?.value { throw AccountError(error: failure, message: nil) }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw AccountError(error: "cancelled", message: nil) }
        struct Exchange: Encodable { let code: String; let secret: String }
        return try await enter(client.post("/v1/auth/oidc/exchange", Exchange(code: code, secret: secret), as: AccountSignIn.self))
    }

    private func enter(_ answer: AccountSignIn) async throws -> String? {
        if answer.mfa == true, let ticket = answer.ticket { return ticket }
        guard let token = answer.token else { throw AccountError(error: "http", message: nil) }
        self.token = token
        Keychain.write("session", token)
        set(user: answer.user)
        await refresh()
        if syncOn { await syncNow() }
        return nil
    }

    func signOut() async {
        if let token { struct Empty: Codable {}; _ = try? await client.post("/v1/auth/logout", Empty(), token: token, as: Empty.self) }
        forget()
    }

    /// Deletes the account and everything in it on the server (tickets stay valid on the phone they are on).
    func deleteAccount(password: String?) async throws {
        struct Body: Encodable { let password: String? }
        struct Answer: Decodable { let ok: Bool? }
        _ = try await client.post("/v1/auth/delete", Body(password: password?.isEmpty == false ? password : nil), token: token, as: Answer.self)
        forget()
    }

    private func forget() {
        token = nil
        Keychain.delete("session")
        set(user: nil)
        security = nil
        tickets = []
        ticketFile.saveInBackground([])
        syncOn = false
        defaults.set(false, forKey: Self.syncKey)
        defaults.removeObject(forKey: Self.sentKey)
        lastSync = nil
        defaults.removeObject(forKey: Self.lastSyncKey)
    }

    private func set(user: AccountUser?) {
        self.user = user
        if let user, let data = try? JSONEncoder().encode(user) { defaults.set(data, forKey: Self.userKey) } else { defaults.removeObject(forKey: Self.userKey) }
    }

    /// Who is signed in and their tickets, again from the server. A session that ended signs out.
    func refresh() async {
        guard let token else { return }
        do {
            let me = try await client.get("/v1/auth/me", token: token, as: AccountMe.self)
            set(user: me.user)
            security = me.security
            await refreshTickets()
        } catch let error as AccountError where error.status == 401 {
            forget()
        } catch {}
    }

    func refreshTickets() async {
        guard let token else { return }
        loadingTickets = true
        defer { loadingTickets = false }
        if let list = try? await client.get("/v1/account/tickets", token: token, as: AccountTicketList.self) {
            tickets = list.tickets.sorted { $0.ticket.validFrom > $1.ticket.validFrom }
            ticketFile.saveInBackground(tickets)
        }
    }

    func currentTickets(at now: Date = .now) -> [AccountTicketEntry] { tickets.filter { $0.ticket.isCurrent(at: now) } }
    func pastTickets(at now: Date = .now) -> [AccountTicketEntry] { tickets.filter { !$0.ticket.isCurrent(at: now) } }

    // MARK: The phone's ticket key and the live code

    /// The key this phone shows tickets with: in the Secure Enclave where there is one.
    var deviceKey: String? { DeviceTicketKey.publicKey().map(LiveTicketCode.deviceKey(rawPublicKey:)) }

    /// The ticket is bound to this phone.
    func isOnThisPhone(_ ticket: AccountTicket) -> Bool {
        guard ticket.live == true, let mine = deviceKey else { return false }
        return ticket.deviceKey == mine
    }

    /// What the checking device reads now: the live code from this phone, else the ticket's own code.
    func code(for ticket: AccountTicket, at date: Date = .now) -> String? {
        if ticket.live == true {
            guard isOnThisPhone(ticket), let signature = DeviceTicketKey.sign(LiveTicketCode.signedPart(token: ticket.token, at: date)) else { return nil }
            return LiveTicketCode.present(token: ticket.token, at: date, signature: signature)
        }
        return ticket.code ?? ticket.token
    }

    /// Brings a ticket that lives on another phone (or in the browser) to this one; the old copy stops counting.
    func moveHere(_ ticket: AccountTicket) async throws {
        guard let deviceKey else { throw AccountError(error: "http", message: nil) }
        struct Body: Encodable { let deviceKey: String }
        _ = try await client.post("/v1/account/tickets/\(ticket.id)/move", Body(deviceKey: deviceKey), token: token, as: MovedTicket.self)
        await refreshTickets()
    }

    // MARK: Buying from the route planner

    /// The tickets Publit sells for this route (nothing when the service has none or cannot be reached).
    func offers(for itinerary: Itinerary) async -> (offers: [TicketOffer], total: TicketPrice?) {
        guard let answer = try? await client.post("/v1/coverage", TicketCoverage.request(for: itinerary), as: CoverageAnswer.self) else { return ([], nil) }
        return TicketCoverage.offers(answer)
    }

    func product(_ id: String) async throws -> TicketProduct {
        try await client.get("/v1/products/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)", as: ProductAnswer.self).product
    }

    /// Orders, pays on Stripe's page in a browser sheet (`open`), and fetches the ticket into the account.
    func buy(_ request: OrderRequest, open: (URL) async throws -> URL) async throws -> AccountTicket {
        let answer = try await client.post("/v1/orders", request, token: token, as: OrderAnswer.self)
        if answer.payment.kind == "stripe" {
            // Only ever Stripe's own payment page, whatever the answer says.
            guard let url = answer.payment.url, url.scheme == "https", url.host == "checkout.stripe.com" else { throw AccountError(error: "no_payment", message: nil) }
            let back: URL
            do { back = try await open(url) } catch { throw AccountError(error: "payment_cancelled", message: L10n.t("The payment was cancelled. You were not charged.")) }
            if back.query?.contains("cancelled=1") == true { throw AccountError(error: "payment_cancelled", message: L10n.t("The payment was cancelled. You were not charged.")) }
        }
        struct Pay: Encodable { let secret: String }
        // The confirmation can take a few seconds after the payment page closes.
        for attempt in 0..<12 {
            do {
                let paid = try await client.post("/v1/orders/\(answer.order.id)/pay", Pay(secret: answer.order.secret), as: PaidAnswer.self)
                await refreshTickets()
                return paid.ticket
            } catch let error as AccountError where error.error == "payment_pending" && attempt < 11 {
                try await Task.sleep(for: .milliseconds(2500))
            }
        }
        throw AccountError(error: "payment_pending", message: nil)
    }

    // MARK: Saved places and routes in the account (opt-in)

    func setSync(_ on: Bool) async {
        syncOn = on
        defaults.set(on, forKey: Self.syncKey)
        syncProblem = nil
        if on {
            await syncNow()
        } else {
            defaults.removeObject(forKey: Self.sentKey)
            lastSync = nil
            defaults.removeObject(forKey: Self.lastSyncKey)
            struct Empty: Codable {}
            if let token { _ = try? await client.post("/v1/account/sync/off", Empty(), token: token, as: SyncAnswer.self) }
        }
    }

    /// Back in the app: what other phones saved meanwhile, at most once a minute.
    func syncIfDue() async {
        guard syncOn, isSignedIn, (lastSync ?? .distantPast).timeIntervalSinceNow < -60 else { return }
        await syncNow()
    }

    /// A change to the saved items: sent a few seconds later, once.
    func syncSoon() {
        guard syncOn, isSignedIn else { return }
        pendingSync?.cancel()
        pendingSync = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Both ways: first what other phones (or the website) changed, then what changed on this phone.
    func syncNow() async {
        guard syncOn, !syncing, let token, let favorites, let trips else { return }
        syncing = true
        defer { syncing = false }
        var previous = defaults.dictionary(forKey: Self.sentKey) as? [String: String] ?? [:]
        do {
            let remote = try await client.get("/v1/account/sync", token: token, as: SyncAnswer.self).sync
            if !remote.enabled && !previous.isEmpty {
                // Switched off (and deleted) on publit.eu: off here too, the phone keeps its items.
                syncOn = false
                defaults.set(false, forKey: Self.syncKey)
                defaults.removeObject(forKey: Self.sentKey)
                lastSync = nil
                defaults.removeObject(forKey: Self.lastSyncKey)
                return
            }
            let down = AccountSyncMapper.download(remote, places: favorites.items, connections: favorites.connections,
                                                  trips: trips.trips, previous: previous)
            if down.changed {
                favorites.applySync(items: down.places, connections: down.connections)
                trips.applySync(down.trips)
            }
            previous = down.sent
            let made = AccountSyncMapper.upload(places: favorites.items, connections: favorites.connections, trips: trips.trips,
                                                device: UIDevice.current.model, previous: previous)
            if !remote.enabled || !made.upload.places.isEmpty || !made.upload.routes.isEmpty || !made.upload.removed.isEmpty {
                _ = try await client.post("/v1/account/sync", made.upload, token: token, as: SyncAnswer.self)
            }
            defaults.set(made.sent, forKey: Self.sentKey)
            lastSync = .now
            defaults.set(lastSync, forKey: Self.lastSyncKey)
            syncProblem = nil
        } catch {
            syncProblem = error.localizedDescription
        }
    }

    // MARK: Helpers

    static var language: String { Locale.current.language.languageCode?.identifier == "de" ? "de" : "en" }

    private static func randomSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return LiveTicketCode.base64URL(Data(bytes))
    }
}

/// The phone's own key for live ticket codes. In the Secure Enclave where there is one (it never leaves the chip),
/// else a software key in the keychain. Never in a backup: a restored phone fetches its tickets again.
enum DeviceTicketKey {
    private static let account = "device-ticket-key"

    static func publicKey() -> Data? {
        if let key = enclaveKey() { return key.publicKey.rawRepresentation }
        return softwareKey()?.publicKey.rawRepresentation
    }

    static func sign(_ text: String) -> Data? {
        let data = Data(text.utf8)
        if let key = enclaveKey() { return try? key.signature(for: data).rawRepresentation }
        return try? softwareKey()?.signature(for: data).rawRepresentation
    }

    private static func enclaveKey() -> SecureEnclave.P256.Signing.PrivateKey? {
        guard SecureEnclave.isAvailable else { return nil }
        if let stored = Keychain.readData(account), let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: stored) { return key }
        guard Keychain.readData(account) == nil, let key = try? SecureEnclave.P256.Signing.PrivateKey() else { return nil }
        Keychain.writeData(account, key.dataRepresentation)
        return key
    }

    private static func softwareKey() -> P256.Signing.PrivateKey? {
        if let stored = Keychain.readData(account) { return try? P256.Signing.PrivateKey(rawRepresentation: stored) }
        let key = P256.Signing.PrivateKey()
        Keychain.writeData(account, key.rawRepresentation)
        return key
    }
}

/// Small keychain wrapper: generic passwords of this app, available after the first unlock, this device only.
enum Keychain {
    private static let service = "eu.publit.account"

    static func read(_ key: String) -> String? { readData(key).flatMap { String(data: $0, encoding: .utf8) } }
    static func write(_ key: String, _ value: String) { writeData(key, Data(value.utf8)) }

    static func readData(_ key: String) -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess ? item as? Data : nil
    }

    static func writeData(_ key: String, _ data: Data) {
        delete(key)
        let attributes: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                         kSecAttrAccount as String: key, kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }
}
