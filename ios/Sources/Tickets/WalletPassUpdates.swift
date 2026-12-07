// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Keeps tickets imported from `.pkpass` files current (#325, #334), e.g. a Deutschlandticket whose code
/// changes every month. One request per pass to the address in the pass itself; no Publit server, nothing
/// else is sent. The new pass replaces the stored one only when it reads correctly.
enum WalletPassUpdates {
    /// At most one automatic check per pass in this time.
    static let interval: TimeInterval = 6 * 3600
    /// Pull to refresh asks again sooner, but not more than once a minute per pass.
    static let manualInterval: TimeInterval = 60
    /// A pass that ended this long ago and was not renewed is not asked about any more.
    static let giveUpAfterExpiry: TimeInterval = 45 * 24 * 3600
    /// Larger answers are not a pass.
    static let maxBytes = 25 * 1024 * 1024 // as PassStore.maxDocumentBytes

    /// The update address from the fields of a `pass.json`; nil when any part is missing or it is not https.
    static func webService(url: String?, passTypeIdentifier: String?, serialNumber: String?,
                           authenticationToken: String?) -> TicketPass.WebService? {
        guard let url = url?.trimmingCharacters(in: .whitespacesAndNewlines),
              let type = passTypeIdentifier?.nilIfEmpty, let serial = serialNumber?.nilIfEmpty,
              let token = authenticationToken?.nilIfEmpty,
              // Apple asks for 16 characters or more; a token with a line break cannot go into a header.
              token.count >= 16, token.count <= 4096, !token.contains(where: \.isNewline),
              let parsed = URL(string: url), parsed.scheme?.lowercased() == "https", parsed.host?.isEmpty == false
        else { return nil }
        return TicketPass.WebService(url: url, passTypeIdentifier: type, serialNumber: serial, authenticationToken: token)
    }

    /// `GET {webServiceURL}/v1/passes/{passTypeIdentifier}/{serialNumber}` with `Authorization: ApplePass {token}`
    /// and, after the first answer, `If-Modified-Since`. Nil for anything but https.
    static func request(_ ws: TicketPass.WebService, timeout: TimeInterval = 20) -> URLRequest? {
        guard let base = URL(string: ws.url), base.scheme?.lowercased() == "https", base.host?.isEmpty == false else { return nil }
        // Path segments are escaped one by one, so a "/" in a serial number stays inside it.
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#;")
        guard let type = ws.passTypeIdentifier.addingPercentEncoding(withAllowedCharacters: allowed),
              let serial = ws.serialNumber.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var path = base.absoluteString
        while path.hasSuffix("/") { path.removeLast() }
        guard let url = URL(string: "\(path)/v1/passes/\(type)/\(serial)"), url.scheme?.lowercased() == "https" else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue("ApplePass \(ws.authenticationToken)", forHTTPHeaderField: "Authorization")
        if let since = ws.lastModified?.nilIfEmpty { request.setValue(since, forHTTPHeaderField: "If-Modified-Since") }
        return request
    }

    /// Whether to ask the server about this pass now. Not for passes moved to the archive by hand, nor for
    /// passes that ended long ago; automatic checks every `interval`, pull to refresh every `manualInterval`.
    static func isDue(_ pass: TicketPass, now: Date = .now, manual: Bool = false) -> Bool {
        guard let ws = pass.webService, pass.archivedAt == nil else { return false }
        if let end = pass.validUntil, now.timeIntervalSince(end) > giveUpAfterExpiry { return false }
        guard let last = ws.lastChecked else { return true }
        let gap = now.timeIntervalSince(last)
        // The clock was set back: ask again rather than waiting for the old time.
        if gap < 0 { return true }
        return gap >= (manual ? manualInterval : interval)
    }

    enum Answer: Equatable {
        /// 200: a new `.pkpass`.
        case newPass(Data, lastModified: String?)
        /// 304: nothing changed.
        case unchanged
        /// Anything else (401, 404, 5xx, a redirect away from https, an empty or oversized body): keep the pass.
        case failed
    }

    static func answer(status: Int, body: Data, lastModified: String?, finalURL: URL?) -> Answer {
        guard finalURL == nil || finalURL?.scheme?.lowercased() == "https" else { return .failed }
        switch status {
        case 200:
            guard !body.isEmpty, body.count <= maxBytes else { return .failed }
            return .newPass(body, lastModified: lastModified?.nilIfEmpty)
        case 304: return .unchanged
        default: return .failed
        }
    }

    /// The stored pass with what the newer pass says: code, validity, route, passenger, class and number.
    /// What the user chose in Publit stays: title, operator, type, symbol, colour, logo, notes, trip, archive.
    static func merged(_ old: TicketPass, with new: TicketPass, lastModified: String?, now: Date = .now) -> TicketPass {
        var p = old
        p.barcode = new.barcode ?? old.barcode
        p.validFrom = new.validFrom
        p.validUntil = new.validUntil
        p.origin = new.origin ?? old.origin
        p.destination = new.destination ?? old.destination
        p.passenger = new.passenger ?? old.passenger
        p.travelClass = new.travelClass ?? old.travelClass
        p.reference = new.reference ?? old.reference
        // Renewed: an expired ticket the user had taken back out of the archive is ordinary again.
        if case .expired = p.validity(at: now) {} else { p.keptOut = nil }
        // The new pass may name a new address or token; without one the old address stays.
        var ws = new.webService ?? old.webService
        ws?.lastModified = lastModified ?? old.webService?.lastModified
        ws?.lastChecked = now
        ws?.lastUpdated = now
        p.webService = ws
        p.updatedAt = now
        return p
    }
}
