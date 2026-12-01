// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One-tap filters above the routes in Plan (like Moovit and Citymapper): each switches one route
/// option on or off without opening Route options. The same options, kept between launches.
enum PlanQuickFilter: String, CaseIterable, Identifiable, Sendable {
    case direct, lessWalking, stepFree, regionalOnly, noCoaches, bikeAlong

    var id: String { rawValue }

    /// "Less walking": at most this many minutes to the first and from the last stop.
    static let shortWalkMinutes = 10

    var title: String {
        switch self {
        case .direct: return L10n.t("Direct only")
        case .lessWalking: return L10n.t("Less walking")
        case .stepFree: return L10n.t("Step-free")
        case .regionalOnly: return L10n.t("Without long-distance trains")
        case .noCoaches: return L10n.t("Without long-distance buses")
        case .bikeAlong: return L10n.t("Bike on board")
        }
    }

    var symbol: String {
        switch self {
        case .direct: return "arrow.right"
        case .lessWalking: return "figure.walk"
        case .stepFree: return "figure.roll"
        case .regionalOnly: return "train.side.rear.car"
        case .noCoaches: return "bus.doubledecker"
        case .bikeAlong: return "bicycle"
        }
    }

    func isOn(_ o: RouteOptions) -> Bool {
        switch self {
        case .direct: return o.maxTransfers == 0
        case .lessWalking: return o.maxWalkMinutes <= Self.shortWalkMinutes
        case .stepFree: return o.wheelchair
        case .regionalOnly: return o.regionalOnly
        case .noCoaches: return o.noCoaches
        case .bikeAlong: return o.bikeAlong
        }
    }

    /// The options with this filter switched the other way. Off goes back to the default
    /// (any number of changes, the usual walk), not to an earlier custom value.
    func toggled(_ o: RouteOptions) -> RouteOptions {
        var o = o
        let on = !isOn(o)
        switch self {
        case .direct: o.maxTransfers = on ? 0 : nil
        case .lessWalking: o.maxWalkMinutes = on ? Self.shortWalkMinutes : RouteOptions.defaultWalkMinutes
        case .stepFree: o.wheelchair = on
        case .regionalOnly: o.regionalOnly = on
        case .noCoaches: o.noCoaches = on
        case .bikeAlong: o.bikeAlong = on
        }
        return o
    }

    /// Switched-on filters first, so what limits the routes is in sight without scrolling the row.
    static func ordered(for o: RouteOptions) -> [PlanQuickFilter] {
        allCases.filter { $0.isOn(o) } + allCases.filter { !$0.isOn(o) }
    }
}
