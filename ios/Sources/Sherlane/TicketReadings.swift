// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The AI reading notices of the wallet: the account's readings, "Read again", and which readings this device has opened
/// or dismissed (kept on the device only). The card rule itself is `TicketReadingRule`.
enum TicketReadings {
    private static let openedKey = "ticketReadings.opened"
    private static let dismissedKey = "ticketReadings.dismissed"

    /// The readings of the signed-in account (`importedtickets/uploads/readings`). A failed call throws: the caller shows no
    /// card then, and never an earlier list as current.
    static func list() async throws -> [TicketReadingItem] {
        try await SherlaneImport.readings().map {
            TicketReadingItem(blobKey: $0.blobKey, state: $0.state, failure: $0.failure)
        }
    }

    /// Starts the reading of a failed upload again (`POST importedtickets/uploads/{blobKey}/read-again`).
    static func readAgain(blobKey: String) async throws {
        try await SherlaneClient.shared.postVoid("importedtickets/uploads/\(blobKey)/read-again", body: NoBody())
    }

    static var opened: Set<String> { Set(UserDefaults.standard.stringArray(forKey: openedKey) ?? []) }
    static var dismissed: Set<String> { Set(UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []) }

    static func markOpened(_ blobKey: String) { remember(blobKey, key: openedKey) }
    static func markDismissed(_ blobKey: String) { remember(blobKey, key: dismissedKey) }

    private static func remember(_ blobKey: String, key: String) {
        var keys = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        keys.insert(blobKey)
        UserDefaults.standard.set(keys.sorted(), forKey: key)
    }

    private struct NoBody: Encodable {}
}
