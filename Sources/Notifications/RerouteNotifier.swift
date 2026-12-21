// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import Observation
import UserNotifications

/// Offers of another way for running trips (#446), kept while the app runs: the live trip shows the
/// current one with "Switch" and "Keep my trip".
@MainActor @Observable
final class RerouteStore {
    static let shared = RerouteStore()
    private(set) var suggestions: [String: Reroute.Suggestion] = [:]

    /// The offer for a trip while its first ride can still be caught.
    func current(for tripId: String, now: Date = .now) -> Reroute.Suggestion? {
        guard let s = suggestions[tripId], let first = s.option.firstDeparture, first > now else { return nil }
        return s
    }

    func set(_ s: Reroute.Suggestion) { suggestions[s.tripId] = s }

    /// "Keep my trip": gone, and quiet for a while (`Reroute.shouldOffer`).
    func dismiss(_ tripId: String, now: Date = .now) {
        if var m = Reroute.memory(tripId) {
            m.dismissedAt = now
            Reroute.remember(tripId, m)
        }
        suggestions[tripId] = nil
    }

    func forget(_ tripId: String) { suggestions[tripId] = nil }
}

/// Looks for another way when the rest of a running trip goes wrong (`Reroute`), and tells with the
/// way, its arrival and the reason: on the live trip screen and as a notification (only when allowed;
/// this never asks). Called from `ChangeRiskNotifier.follow`, which then leaves out its general warning
/// for a change that got a concrete offer. Settings → Smart routing → "Suggest other ways".
@MainActor
enum RerouteNotifier {
    private static var lastSearch: [String: Date] = [:]

    /// Returns the change keys (`ChangeWatch.key`) that got an offer.
    @discardableResult
    static func follow(_ trip: SavedTrip, changes: [SmartRouting.Change], here: LatLon?, now: Date) async -> Set<String> {
        guard Reroute.isEnabled, let dest = trip.itinerary.legs.last?.to else { return [] }
        let it = trip.itinerary
        guard let found = Reroute.reason(it, changes: changes, now: now) else {
            RerouteStore.shared.forget(trip.id)
            return []
        }
        let (reason, change) = found
        let handled: Set<String> = change.map { [ChangeWatch.key($0)] } ?? []
        if let last = lastSearch[trip.id], now.timeIntervalSince(last) < Reroute.searchEvery { return [] }
        let origins = Reroute.origins(it, problem: change, here: here, now: now)
        guard !origins.isEmpty else { return [] }
        lastSearch[trip.id] = now
        var results: [(origin: Reroute.Origin, options: [Itinerary])] = []
        for o in origins {
            let res = try? await PlanBudget.$extra.withValue(true) {
                try await TransitousClient.shared.plan(from: o.coordinate, to: dest.coordinate, time: o.time, arriveBy: false,
                                                       stops: PlanStops(from: o.stopId, to: dest.stopId))
            }
            if let options = res?.itineraries { results.append((o, options)) }
        }
        guard let best = Reroute.pick(results, current: it, reason: reason, avoid: change?.outgoing, now: now) else { return [] }
        let s = Reroute.Suggestion(tripId: trip.id, reason: reason, origin: best.origin, option: best.option, foundAt: now)
        let memory = Reroute.memory(trip.id)
        // Shown on the screen whenever found; told again only by the cooldown.
        if memory?.dismissedAt == nil || Reroute.shouldOffer(arrival: s.option.endTime, key: s.key, memory: memory, now: now) {
            RerouteStore.shared.set(s)
        }
        guard Reroute.shouldOffer(arrival: s.option.endTime, key: s.key, memory: memory, now: now) else {
            return handled
        }
        Reroute.remember(trip.id, Reroute.Memory(arrival: s.option.endTime, at: now, key: s.key))
        await post(s, change: change)
        return handled
    }

    private static func post(_ s: Reroute.Suggestion, change: SmartRouting.Change?) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = Reroute.title(s.reason)
        content.body = Reroute.body(s)
        content.sound = .default
        content.interruptionLevel = .active
        content.userInfo = ["url": DeepLink.trip(s.tripId).url.absoluteString]
        // Same id as the general change warning: the offer replaces it.
        let id = change.map { "changerisk|\(ChangeWatch.key($0))" } ?? "reroute|\(s.tripId)"
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func forget(_ tripId: String) {
        lastSearch[tripId] = nil
        RerouteStore.shared.forget(tripId)
    }
}
