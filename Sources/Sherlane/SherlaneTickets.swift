// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The file of a ticket the account takes: the original as imported (Wallet pass, calendar file, email), else the shown
/// PDF or image. At most 10 MB; a larger file is not sent.
struct SherlaneTicketFile: Equatable, Sendable {
    var data: Data
    var name: String
    var mime: String
    /// The PDF page with the ticket (0-based), to pick that page's code from the upload.
    var page: Int?
}

extension TicketPass {
    /// How the ticket came in, for the account: its own source, else what its document says.
    var importSource: Source {
        source ?? (document?.kind == .pdf ? .pdf : document != nil ? .photo : .manual)
    }
}

extension PassStore {
    func accountFile(_ pass: TicketPass) -> SherlaneTicketFile? {
        let source = pass.importSource
        if let url = originalURL(pass), let mime = source.originalContentType, let ext = source.originalExtension,
           let data = try? Data(contentsOf: url), !data.isEmpty, data.count <= SherlaneTicketService.maxUploadBytes {
            return SherlaneTicketFile(data: data, name: "ticket.\(ext)", mime: mime, page: nil)
        }
        guard let url = documentURL(pass), let document = pass.document,
              let data = try? Data(contentsOf: url), !data.isEmpty, data.count <= SherlaneTicketService.maxUploadBytes else { return nil }
        if document.kind == .pdf { return SherlaneTicketFile(data: data, name: "ticket.pdf", mime: "application/pdf", page: document.page) }
        let mime = SherlaneTicketMapping.imageType(data)
        return SherlaneTicketFile(data: data, name: "ticket." + (mime.split(separator: "/").last.map(String.init) ?? "jpg"), mime: mime, page: nil)
    }
}

/// `CreateImportedTicketRequest`, the fields Publit sends when a ticket saved on this iPhone goes to the account. `clientId`
/// is the ticket's own id (a UUID): a retried create returns the ticket already made. Times are wall clocks in
/// `timeZoneId` (no offset), as the server reads them.
struct SherlaneCreateImportedTicket: Encodable, Equatable, Sendable {
    var clientId: String?
    var operatorNameSnapshot: String?
    var source: Int
    var ticketName: String?
    var routeDescription: String?
    var originName: String?
    var destinationName: String?
    var price: Decimal?
    var currency: String?
    var validFrom: String?
    var validTo: String?
    var timeZoneId: String?
    var validityHasTime: Bool
    var rawPayload: String?
    var payloadFormat: Int?
    var sourceFileBlobKey: String?
    var allowDuplicate: Bool = false
}

/// `TicketExtractionResult`, what a reading found. Times are wall clocks in `timeZoneId` when it is set, else printed days.
struct SherlaneTicketExtraction: Decodable, Equatable, Sendable {
    var ticketName: String? = nil
    var routeDescription: String? = nil
    var originName: String? = nil
    var destinationName: String? = nil
    var operatorNameSnapshot: String? = nil
    var price: Decimal? = nil
    var currency: String? = nil
    var validFrom: String? = nil
    var validTo: String? = nil
    var timeZoneId: String? = nil
    var validityHasTime: Bool? = nil
}

/// `TicketUploadResponse`: the upload's key (single use, for the create), what was read, one entry per code found, and
/// `reading` "Waiting" while an AI reading runs.
struct SherlaneTicketUpload: Decodable, Equatable, Sendable {
    struct Code: Decodable, Equatable, Sendable {
        var blobKey: String
        /// 1-based page of the file the code is on.
        var page: Int? = nil
    }

    var blobKey: String
    var contentType: String? = nil
    var extraction: SherlaneTicketExtraction? = nil
    var codes: [Code]? = nil
    var reading: String? = nil

    var isWaiting: Bool { reading == "Waiting" }

    /// The key of the code on a page (0-based, as Publit counts), else the file's first.
    func key(forPage page: Int?) -> String {
        guard let page, let match = codes?.first(where: { $0.page == page + 1 }) else { return blobKey }
        return match.blobKey
    }
}

/// `TicketReadingResponse`: one of the account's uploads with an AI reading.
struct SherlaneTicketReadingState: Decodable, Equatable, Sendable {
    var blobKey: String
    /// `Waiting`, `Ready` or `Failed`.
    var state: String
    var failure: String? = nil
}

/// `TicketAiReadingResponse`: whether the AI may read this rider's tickets now, and the rider's answer (nil: not asked).
struct SherlaneTicketAiReading: Decodable, Equatable, Sendable {
    var available: Bool
    var allowed: Bool?
}

private struct SherlaneImportedTicketPage: Decodable {
    let data: [SherlaneImportedTicket]
    let hasNextPage: Bool?
}

private struct SherlaneAiReadingAnswer: Encodable { let allowed: Bool }
private struct SherlaneTicketStatusChange: Encodable { let status: Int }
private struct SherlaneExtractText: Encodable { let text: String }
/// `JourneyMembershipRequest`.
private struct SherlaneJourneyMembership: Encodable {
    let ticketIds: [Int]
    let importedTicketIds: [Int]
}

/// The account's imported tickets (`importedtickets` routes, and a trip's tickets through `journeys/{id}/tickets`). Every
/// call carries the account's token. Used only while signed in: by the sync, and by the AI reading a rider switched on.
enum SherlaneTicketService {
    /// `ImportedTicketStatus` as numbers.
    static let active = 0, used = 1, expired = 2, cancelled = 3
    /// The largest file the account takes (10 MB); a larger one goes without its file.
    static let maxUploadBytes = 10 * 1024 * 1024

    /// Every imported ticket of the account, cancelled ones included (they mark a ticket deleted elsewhere).
    static func list() async throws -> [SherlaneImportedTicket] {
        var all: [SherlaneImportedTicket] = []
        var page = 1
        while true {
            let answer: SherlaneImportedTicketPage = try await SherlaneClient.shared.get(
                "importedtickets", query: [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "perPage", value: "500")])
            all += answer.data
            guard answer.hasNextPage == true, page < 20 else { break }
            page += 1
        }
        return all
    }

    /// One ticket with its code.
    static func get(id: Int) async throws -> SherlaneImportedTicket {
        try await SherlaneClient.shared.get("importedtickets/\(id)")
    }

    static func create(_ request: SherlaneCreateImportedTicket) async throws -> SherlaneImportedTicket {
        try await SherlaneClient.shared.post("importedtickets", body: request)
    }

    /// `POST importedtickets/upload`. `asyncReading` asks for the AI reading (only sent when the rider switched it on).
    static func upload(_ data: Data, fileName: String, mimeType: String, asyncReading: Bool) async throws -> SherlaneTicketUpload {
        try await SherlaneClient.shared.upload("importedtickets/upload", fileName: fileName, mimeType: mimeType, data: data,
                                               fields: asyncReading ? ["reading": "async"] : [:])
    }

    /// The file a ticket was imported from.
    static func file(id: Int) async throws -> Data {
        try await SherlaneClient.shared.getData("importedtickets/\(id)/file")
    }

    /// The checked image of the ticket's code (PNG).
    static func code(id: Int) async throws -> Data {
        try await SherlaneClient.shared.getData("importedtickets/\(id)/code")
    }

    static func markUsed(id: Int) async throws {
        let _: SherlaneImportedTicket = try await SherlaneClient.shared.patch("importedtickets/\(id)/status",
                                                                              body: SherlaneTicketStatusChange(status: used))
    }

    /// `DELETE importedtickets/{id}`: the account cancels it (a used or expired ticket stays, 400).
    static func cancel(id: Int) async throws {
        try await SherlaneClient.shared.delete("importedtickets/\(id)")
    }

    static func aiReading() async throws -> SherlaneTicketAiReading {
        try await SherlaneClient.shared.get("importedtickets/ai-reading")
    }

    static func setAiReading(_ allowed: Bool) async throws {
        try await SherlaneClient.shared.putVoid("importedtickets/ai-reading", body: SherlaneAiReadingAnswer(allowed: allowed))
    }

    static func readings() async throws -> [SherlaneTicketReadingState] {
        try await SherlaneClient.shared.get("importedtickets/uploads/readings")
    }

    /// What a reading that has ended found. 409 while it still runs.
    static func reading(blobKey: String) async throws -> SherlaneTicketUpload {
        try await SherlaneClient.shared.get("importedtickets/uploads/\(pathSegment(blobKey))/reading")
    }

    static func readAgain(blobKey: String) async throws {
        try await SherlaneClient.shared.postVoid("importedtickets/uploads/\(pathSegment(blobKey))/read-again", body: [String: String]())
    }

    /// `POST importedtickets/extract-text`: the account reads pasted text (no file is kept).
    static func extractText(_ text: String) async throws -> SherlaneTicketExtraction {
        try await SherlaneClient.shared.post("importedtickets/extract-text", body: SherlaneExtractText(text: text))
    }

    static func addToTrip(journeyId: Int, ticketId: Int) async throws {
        let _: SherlaneJourney = try await SherlaneClient.shared.post(
            "journeys/\(journeyId)/tickets", body: SherlaneJourneyMembership(ticketIds: [], importedTicketIds: [ticketId]))
    }

    static func removeFromTrip(journeyId: Int, ticketId: Int) async throws {
        try await SherlaneClient.shared.delete("journeys/\(journeyId)/tickets",
                                               body: SherlaneJourneyMembership(ticketIds: [], importedTicketIds: [ticketId]))
    }

    private static func pathSegment(_ key: String) -> String {
        key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? key
    }
}
