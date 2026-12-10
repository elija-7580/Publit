// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Transitous' limit for route searches (and live map vehicles), per IP address, as its nginx sets it
/// (public-transport/transitous, ansible/roles/nginx: `limit_req zone=api_ip rate=20r/m burst=20 delay=10`,
/// `limit_conn api_ip_ua_conn 3` on `/plan` and `/map/trips`): 20 a minute, 10 more at once, every further one
/// is held back 3 s more than the one before, and a fourth at the same time is refused (429).
///
/// Publit asks for much more than the route list: a second walk limit, trains running late, cycling and
/// driving, catching a broken change earlier, longer waits, every minute again for "now", plus the map. Typing
/// a few destinations used up the allowance, and the next search then waited in the server's queue (diagnostics
/// 07.–10.12.2026: 3, 6, 9 … 18 s, then "timed out"). That was the "sometimes it loads for ages".
///
/// So the app keeps the same count: at most three at once (the rest wait here, not as 429), and extras
/// (`PlanBudget.$extra`) start only while enough of the allowance is left for what the person asks next.
/// An extra that would wait too long is dropped (`CancellationError`); it comes again with the next refresh.
actor PlanBudget {
    static let shared = PlanBudget()

    /// Extras: work nobody is waiting for right now. Marked with `PlanBudget.$extra.withValue(true) { … }`.
    @TaskLocal static var extra = false

    static let ratePerSecond = 20.0 / 60
    /// Searches that start without delay (nginx `delay=10`).
    static let capacity = 10.0
    static let maxAtOnce = 3
    /// What extras leave untouched for the person's next searches (two of them: both walk limits).
    static let reserve = 3.0
    /// An extra waits at most this long, then gives up.
    static let extraPatience: TimeInterval = 20

    private var tokens = PlanBudget.capacity
    private var updated = Date()
    private var running = 0

    /// Whether a request counts against the allowance.
    static func isLimited(_ url: URL?) -> Bool {
        guard let path = url?.path else { return false }
        return path.hasSuffix("/plan") || path.hasSuffix("/map/trips") || path.hasSuffix("/one-to-all")
    }

    private func refill(now: Date) {
        tokens = min(Self.capacity, tokens + now.timeIntervalSince(updated) * Self.ratePerSecond)
        updated = now
    }

    /// Searches left without delay (negative: the server queues).
    func available(now: Date = Date()) -> Double {
        refill(now: now)
        return tokens
    }

    var inFlight: Int { running }

    /// Waits for a slot. A person's search only waits for one of the three connections; an extra also
    /// for the allowance above `reserve` and for a connection left free for the person.
    func enter(extra: Bool, now: @Sendable () -> Date = { Date() }) async throws {
        let started = now()
        while true {
            try Task.checkCancellation()
            let t = now()
            refill(now: t)
            if extra {
                if running < Self.maxAtOnce - 1, tokens >= Self.reserve + 1 { break }
                if t.timeIntervalSince(started) > Self.extraPatience { throw CancellationError() }
            } else if running < Self.maxAtOnce {
                break
            }
            try await Task.sleep(nanoseconds: 150_000_000)
        }
        running += 1
        tokens -= 1
    }

    func leave(status: Int?) {
        running = max(0, running - 1)
        // Refused or queued by the server: our count was too kind, start from empty.
        if status == 429 { refill(now: Date()); tokens = min(tokens, 0) }
    }
}
