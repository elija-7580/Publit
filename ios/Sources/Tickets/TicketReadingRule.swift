// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One AI reading as the server's list gives it (`importedtickets/uploads/readings`): `state` is Waiting, Ready or Failed.
struct TicketReadingItem: Equatable, Sendable {
    let blobKey: String
    let state: String
    let failure: String?
}

/// A card under the wallet about a reading: one that is ready to check, or one that failed.
enum TicketReadingCard: Equatable, Sendable {
    case ready(blobKey: String)
    case failed(blobKey: String, failure: String?)
}

enum TicketReadingRule {
    /// The cards to show. A Ready reading the rider has not opened on this device gets a card; a Failed reading the rider
    /// has not dismissed gets one. A Waiting reading shows nothing yet.
    static func cards(_ items: [TicketReadingItem], opened: Set<String>, dismissed: Set<String>) -> [TicketReadingCard] {
        items.compactMap { item in
            switch item.state {
            case "Ready":
                return opened.contains(item.blobKey) ? nil : .ready(blobKey: item.blobKey)
            case "Failed":
                return dismissed.contains(item.blobKey) ? nil : .failed(blobKey: item.blobKey, failure: item.failure)
            default:
                return nil
            }
        }
    }
}
