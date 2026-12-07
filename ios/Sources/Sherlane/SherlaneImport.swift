// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import UserNotifications
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Ticket import through SherlaneAPI (`importedtickets` routes): the rider's consent to an AI reading, the upload of a photo or
/// PDF, the reading's status, and a local notification when it is ready. Nothing becomes a ticket here: the rider confirms the
/// fields the reading gives, through `importedtickets` POST, as the MAUI app did.
enum SherlaneImport {
    /// `TicketAiReadingResponse`: whether the AI is open to the account now, and the rider's answer (nil = not asked yet).
    struct Consent: Decodable, Equatable, Sendable {
        let available: Bool
        let allowed: Bool?
    }

    /// `TicketUploadResponse`, the fields used. `reading` is the answer when the upload asked for one.
    struct Upload: Decodable, Equatable, Sendable {
        let blobKey: String
        let fileType: Int?
        let contentType: String?
        let sizeBytes: Int?
        let reading: String?
        let extraction: Extraction?
    }

    /// The fields a reading can give (`TicketExtractionResult`); each may be missing.
    struct Extraction: Decodable, Equatable, Sendable {
        let ticketName: String?
        let routeDescription: String?
        let originName: String?
        let destinationName: String?
    }

    /// `TicketReadingResponse`: `state` is Waiting, Ready or Failed (`TicketReadingStates`).
    struct Reading: Decodable, Equatable, Sendable {
        let blobKey: String
        let state: String
        let failure: String?
    }

    static func consent() async throws -> Consent {
        try await SherlaneClient.shared.get("importedtickets/ai-reading")
    }

    static func setConsent(_ allowed: Bool) async throws {
        try await SherlaneClient.shared.putVoid("importedtickets/ai-reading", body: ConsentBody(allowed: allowed))
    }

    /// Uploads a photo or PDF. The reading is asked only when the rider allowed it (`reading=async`); otherwise the upload is
    /// stored and nothing is read, as the server's rule says.
    static func upload(data: Data, fileName: String, mimeType: String, allowReading: Bool) async throws -> Upload {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        func append(_ text: String) { body.append(Data(text.utf8)) }
        if allowReading {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"reading\"\r\n\r\nasync\r\n")
        }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        append("\r\n--\(boundary)--\r\n")

        let (status, answer) = try await sendAuthorized(path: "importedtickets/upload", method: "POST", body: body,
                                                        contentType: "multipart/form-data; boundary=\(boundary)")
        guard (200..<300).contains(status) else { throw ApiProblem.decode(status: status, data: answer) }
        return try APITransport.decode(Upload.self, from: answer)
    }

    /// The caller's uploads whose AI reading is waiting, ready or failed (`uploads/readings`, light; the app polls it).
    static func readings() async throws -> [Reading] {
        try await SherlaneClient.shared.get("importedtickets/uploads/readings")
    }

    /// The form of an upload whose reading has ended (`uploads/{blobKey}/reading`). The server answers 409 while it still waits.
    static func readingForm(blobKey: String) async throws -> Upload {
        try await SherlaneClient.shared.get("importedtickets/uploads/\(blobKey)/reading")
    }

    /// Polls the list until this upload is no longer Waiting, every `interval`, at most `attempts` times. A reading still waiting
    /// after that is returned as Waiting, never guessed. An upload missing from the list is reported as Waiting too.
    static func waitForReading(blobKey: String, attempts: Int = 40, interval: Duration = .seconds(5)) async throws -> Reading {
        var tries = 1
        while true {
            let list = try await readings()
            if let found = list.first(where: { $0.blobKey == blobKey }), found.state != "Waiting" { return found }
            guard tries < attempts else { return Reading(blobKey: blobKey, state: "Waiting", failure: nil) }
            try await Task.sleep(for: interval)
            tries += 1
        }
    }

    /// The local notification that the reading is done. The text never claims a ticket was made.
    static func notify(_ reading: Reading, center: UNUserNotificationCenter = .current()) async {
        guard reading.state == "Ready" || reading.state == "Failed" else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.t("Ticket import")
        content.body = reading.state == "Ready"
            ? L10n.t("Your ticket was read. Open Tickets to check it.")
            : L10n.t("We could not read this ticket. Try a clearer photo.")
        content.sound = .default
        let request = UNNotificationRequest(identifier: "sherlane.import.\(reading.blobKey)", content: content,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        try? await center.add(request)
    }

    /// One authorized call that is not JSON-encoded. A refused token is refreshed once, as `SherlaneClient` does.
    private static func sendAuthorized(path: String, method: String, body: Data, contentType: String) async throws -> (Int, Data) {
        var token = await SherlaneTokens.shared.accessToken()
        var refreshed = false
        while true {
            var request = URLRequest(url: try APITransport.url(base: AppConfig.apiBaseURL, path: path, query: []))
            request.httpMethod = method
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            let (status, data) = try await APITransport.send(request, on: .shared)
            guard status == 401, token != nil, !refreshed else { return (status, data) }
            refreshed = true
            switch await SherlaneTokens.shared.refresh(after: token) {
            case .refreshed(let fresh): token = fresh
            case .rejected: return (status, data)
            case .unavailable: throw ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil)
            }
        }
    }

    private struct ConsentBody: Encodable {
        let allowed: Bool
    }
}
