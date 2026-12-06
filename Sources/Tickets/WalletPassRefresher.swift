// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Asks the servers named in imported Wallet passes for newer versions (#325, #334): on app start, when the
/// tickets open (each pass at most every 6 hours) and on pull to refresh. Only the request of the PassKit
/// web service goes out, straight to the operator; a pass is replaced only when the new one reads correctly.
@MainActor
enum WalletPassRefresher {
    private static var running = false

    /// Without cookies, cache or stored credentials: nothing but the request itself.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        return URLSession(configuration: config, delegate: HTTPSOnly(), delegateQueue: nil)
    }()

    /// Checks every pass that is due. Returns how many passes changed.
    @discardableResult
    static func refresh(_ store: PassStore, manual: Bool = false, now: Date = .now) async -> Int {
        guard !running else { return 0 }
        running = true
        defer { running = false }
        var changed = 0
        for pass in store.passes where WalletPassUpdates.isDue(pass, now: now, manual: manual) {
            if Task.isCancelled { break }
            if await refresh(pass, in: store) { changed += 1 }
        }
        return changed
    }

    private static func refresh(_ pass: TicketPass, in store: PassStore) async -> Bool {
        guard let ws = pass.webService, let request = WalletPassUpdates.request(ws) else { return false }
        let answer: WalletPassUpdates.Answer
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            answer = WalletPassUpdates.answer(status: http.statusCode, body: data,
                                              lastModified: http.value(forHTTPHeaderField: "Last-Modified"), finalURL: http.url)
        } catch {
            // Offline or cancelled: nothing reached the server, so the next opening tries again.
            return false
        }
        let checkedAt = Date.now
        guard case .newPass(let data, let lastModified) = answer else {
            markChecked(pass.id, in: store, at: checkedAt)
            return false
        }
        let newer = await Task.detached(priority: .utility) { try? WalletPassImport.read(pkpass: data).pass }.value
        // Only the same pass replaces it; anything unreadable keeps the ticket as it is.
        guard let newer, newer.barcode != nil || newer.validUntil != nil,
              newer.webService == nil || newer.webService?.serialNumber == ws.serialNumber else {
            markChecked(pass.id, in: store, at: checkedAt)
            return false
        }
        store.applyWalletUpdate(newer, lastModified: lastModified, to: pass.id, now: checkedAt)
        return true
    }

    private static func markChecked(_ id: String, in store: PassStore, at date: Date) {
        guard var ws = store.pass(id)?.webService else { return }
        ws.lastChecked = date
        store.setWebService(ws, for: id)
    }

    /// Follows a redirect only to another https address and never sends the pass's token elsewhere.
    private final class HTTPSOnly: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            guard request.url?.scheme?.lowercased() == "https",
                  request.url?.host?.lowercased() == task.originalRequest?.url?.host?.lowercased() else { return nil }
            return request
        }
    }
}
