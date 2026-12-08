// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The wallet's search, kind filter and sort. Kept on the device for the session only (the tickets tab holds it).
/// Platform-free, so the rules are tested in the SwiftPM core as well.
struct WalletFilter: Equatable, Sendable {
    enum Sort: CaseIterable, Sendable {
        /// The wallet's own order: the earliest validity first.
        case validFrom
        /// The newest added first.
        case dateAdded
        /// By title, A to Z.
        case name
    }

    var query = ""
    /// nil = every kind.
    var kind: TicketPass.Symbol?
    var sort: Sort = .validFrom

    /// The filter button is shown as set when a kind or a sort other than the default is chosen (the search is its own field).
    var isFilterSet: Bool { kind != nil || sort != .validFrom }

    /// The wallet is one flat list while a search or a filter narrows or orders it; otherwise it keeps its validity groups.
    var isFlat: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || isFilterSet }
}

enum WalletList {
    /// The kinds the passes have, in the order of `TicketPass.Symbol`.
    static func kinds(in passes: [TicketPass]) -> [TicketPass.Symbol] {
        let present = Set(passes.map(\.symbol))
        return TicketPass.Symbol.allCases.filter { present.contains($0) }
    }

    /// The passes the search and the kind keep, in the chosen order. `passes` is the wallet's own list (not the archive).
    static func apply(_ passes: [TicketPass], filter: WalletFilter) -> [TicketPass] {
        let shown = passes.filter { pass in
            (filter.kind == nil || pass.symbol == filter.kind) && PassArchive.matches(pass, filter.query)
        }
        switch filter.sort {
        case .validFrom:
            return shown.sorted { a, b in
                (a.validFrom ?? .distantFuture, a.createdAt) < (b.validFrom ?? .distantFuture, b.createdAt)
            }
        case .dateAdded:
            return shown.sorted { $0.createdAt > $1.createdAt }
        case .name:
            return shown.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        }
    }
}
