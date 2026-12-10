// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Tickets with the Sherlane account (owner, 2026-12-10): device first, the account only through the sync.
final class SherlaneTicketSyncPlanTests: XCTestCase {
    private typealias Plan = SherlaneTicketSyncPlan
    private let a = "6F1C2B0E-1111-4C1D-9E7A-000000000001"
    private let b = "6F1C2B0E-1111-4C1D-9E7A-000000000002"

    private func remote(_ key: String, client: String? = nil, status: Int = SherlaneTicketService.active) -> Plan.Remote {
        Plan.Remote(key: key, clientId: client, status: status)
    }

    func testFirstSyncUploadsWhatTheAccountLacksAndFetchesTheRest() {
        let result = Plan.plan(local: [Plan.Local(id: a)], server: [remote("10")], state: SherlaneTicketSyncState())
        XCTAssertEqual(result.plan.create, [a])
        XCTAssertEqual(result.plan.adopt, ["10"])
        XCTAssertTrue(result.plan.deleteRemote.isEmpty)
        XCTAssertTrue(result.plan.deleteLocal.isEmpty)
    }

    func testAnAccountTicketNamingThisTicketIsLinkedNotCopied() {
        let result = Plan.plan(local: [Plan.Local(id: a)], server: [remote("10", client: a.lowercased())], state: SherlaneTicketSyncState())
        XCTAssertEqual(result.plan.kept, [a])
        XCTAssertTrue(result.plan.create.isEmpty)
        XCTAssertTrue(result.plan.adopt.isEmpty)
        XCTAssertEqual(result.state.links[a], "10")
    }

    func testDeletedHereIsCancelledOnTheAccount() {
        let state = SherlaneTicketSyncState(links: [a: "10"], base: ["10"])
        let result = Plan.plan(local: [], server: [remote("10")], state: state)
        XCTAssertEqual(result.plan.deleteRemote, ["10"])
        XCTAssertTrue(result.plan.adopt.isEmpty)
    }

    func testCancelledOnTheAccountIsDeletedHere() {
        let state = SherlaneTicketSyncState(links: [a: "10"], base: ["10"])
        let result = Plan.plan(local: [Plan.Local(id: a)], server: [remote("10", status: SherlaneTicketService.cancelled)], state: state)
        XCTAssertEqual(result.plan.deleteLocal, [a])
        XCTAssertTrue(result.plan.create.isEmpty)
    }

    func testACancelledTicketIsNeverFetched() {
        let result = Plan.plan(local: [], server: [remote("10", status: SherlaneTicketService.cancelled)], state: SherlaneTicketSyncState())
        XCTAssertTrue(result.plan.adopt.isEmpty)
    }

    func testADroppedTicketNeverComesBack() {
        // Deleted here while used: the account keeps it as a record, and it is not fetched again.
        let state = SherlaneTicketSyncState(links: [:], base: [], dropped: ["10"])
        let result = Plan.plan(local: [], server: [remote("10", status: SherlaneTicketService.used)], state: state)
        XCTAssertTrue(result.plan.adopt.isEmpty)
        XCTAssertEqual(result.state.dropped, ["10"])
        // Gone from the account: nothing to remember.
        XCTAssertTrue(Plan.plan(local: [], server: [], state: state).state.dropped.isEmpty)
    }

    func testATicketWaitingForItsReadingIsNotSentYet() {
        let result = Plan.plan(local: [Plan.Local(id: a, waitsForReading: true), Plan.Local(id: b)], server: [], state: SherlaneTicketSyncState())
        XCTAssertEqual(result.plan.create, [b])
    }

    func testRebaseKeepsOnlyLinkedTickets() {
        let state = SherlaneTicketSyncState(links: [a: "10"], base: ["10", "11"], trips: ["10": "5", "11": "6"])
        let rebased = Plan.rebased(state)
        XCTAssertEqual(rebased.base, ["10"])
        XCTAssertEqual(rebased.trips, ["10": "5"])
    }

    func testUsedGoesBothWays() {
        XCTAssertEqual(Plan.statusMove(usedHere: true, remoteStatus: SherlaneTicketService.active), .markUsedOnAccount)
        XCTAssertEqual(Plan.statusMove(usedHere: false, remoteStatus: SherlaneTicketService.used), .markUsedHere)
        XCTAssertEqual(Plan.statusMove(usedHere: true, remoteStatus: SherlaneTicketService.used), .none)
        XCTAssertEqual(Plan.statusMove(usedHere: false, remoteStatus: SherlaneTicketService.expired), .none)
    }

    func testTripLinkMovesBothWays() {
        XCTAssertEqual(Plan.tripMove(here: "5", account: "5", base: nil), .none)
        // Put on a trip here.
        XCTAssertEqual(Plan.tripMove(here: "5", account: nil, base: nil), .push(add: "5", remove: nil))
        // Taken off its trip here.
        XCTAssertEqual(Plan.tripMove(here: nil, account: "5", base: "5"), .push(add: nil, remove: "5"))
        // Moved on another phone.
        XCTAssertEqual(Plan.tripMove(here: "5", account: "6", base: "5"), .pull("6"))
        XCTAssertEqual(Plan.tripMove(here: "5", account: nil, base: "5"), .pull(nil))
    }

    @MainActor func testSignedOutSyncDoesNothing() async throws {
        guard !SherlaneAuth.shared.isSignedIn else { throw XCTSkip("A Sherlane session is stored on this device.") }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ticket-sync-\(UUID().uuidString)"))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PassStore(directory: dir)
        _ = try await store.add(TicketPass(title: "Ticket"))
        let sync = SherlaneSync(defaults: defaults)
        let trips = TripStore(directory: dir.appendingPathComponent("trips")), favorites = FavoritesStore(defaults: defaults)
        sync.attach(trips: trips, favorites: favorites, passes: store)
        await sync.run()
        XCTAssertNil(sync.lastSynced)
        XCTAssertNil(sync.failure)
        XCTAssertFalse(sync.isOnAccount(store.passes[0].id))
        XCTAssertNil(defaults.data(forKey: "sherlane.sync.tickets"))
        XCTAssertEqual(store.passes.count, 1)
    }
}

final class SherlaneTicketMappingTests: XCTestCase {
    private let zagreb = TimeZone(identifier: "Europe/Zagreb")!

    private func date(_ text: String, _ zone: TimeZone) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: text)!
    }

    func testCreateRequestSendsWallClocksInTheTicketsZone() {
        let pass = TicketPass(id: "6F1C2B0E-1111-4C1D-9E7A-00000000000A", title: "Zagreb – Split", operatorName: "HŽPP", origin: "Zagreb", destination: "Split", price: "€ 19,90",
                              validFrom: date("2026-12-12 07:30", zagreb), validUntil: date("2026-12-12 13:45", zagreb))
        let request = SherlaneTicketMapping.createRequest(pass, zone: zagreb, blobKey: "blob", source: .pdf)
        XCTAssertEqual(request.clientId, "6f1c2b0e-1111-4c1d-9e7a-00000000000a")
        XCTAssertEqual(request.validFrom, "2026-12-12T07:30:00")
        XCTAssertEqual(request.validTo, "2026-12-12T13:45:00")
        XCTAssertEqual(request.timeZoneId, "Europe/Zagreb")
        XCTAssertTrue(request.validityHasTime)
        XCTAssertEqual(request.price, Decimal(string: "19.90"))
        XCTAssertEqual(request.currency, "EUR")
        XCTAssertEqual(request.source, 2)
        XCTAssertEqual(request.sourceFileBlobKey, "blob")
    }

    func testPrintedDaysAndAFileThatDidNotGo() {
        let pass = TicketPass(title: "Day ticket", validFrom: date("2026-03-29 00:00", zagreb),
                              validUntil: date("2026-03-29 23:59", zagreb).addingTimeInterval(59))
        let request = SherlaneTicketMapping.createRequest(pass, zone: zagreb, blobKey: nil, source: .photo)
        XCTAssertFalse(request.validityHasTime)
        XCTAssertEqual(request.validFrom, "2026-03-29T00:00:00")
        XCTAssertEqual(request.validTo, "2026-03-29T00:00:00")
        // Without its file the account has it as typed in.
        XCTAssertEqual(request.source, 0)
    }

    func testPriceNeedsAmountAndCurrency() {
        XCTAssertNil(SherlaneTicketMapping.price("19,90"))
        XCTAssertEqual(SherlaneTicketMapping.price("1.234,50 EUR")?.amount, Decimal(string: "1234.50"))
        XCTAssertEqual(SherlaneTicketMapping.price("CHF 12.40")?.currency, "CHF")
        XCTAssertEqual(SherlaneTicketMapping.price("£7")?.amount, 7)
    }

    func testAnAccountTicketBecomesATicketHere() {
        var ticket = SherlaneImportedTicket(id: 10, operatorNameSnapshot: "Jadrolinija", status: SherlaneTicketService.used,
                                            ticketName: "Split – Supetar", routeDescription: nil, originName: "Split",
                                            destinationName: "Supetar", price: Decimal(string: "6.30"), currency: "EUR",
                                            validFrom: "2026-12-12T09:00:00Z", validTo: "2026-12-12T00:00:00Z",
                                            timeZoneId: "UTC", validityHasTime: false)
        ticket.rawPayload = "ABC123"
        ticket.payloadSymbology = 1
        ticket.source = 2
        ticket.updatedAt = "2026-12-12T10:00:00Z"
        let pass = SherlaneTicketMapping.pass(from: ticket, id: "x")
        XCTAssertEqual(pass.title, "Split – Supetar")
        XCTAssertEqual(pass.barcode?.format, .aztec)
        XCTAssertEqual(pass.barcode?.message, "ABC123")
        XCTAssertEqual(pass.source, .pdf)
        XCTAssertEqual(pass.timeZone, "UTC")
        XCTAssertNotNil(pass.usedAt)
        // A printed last day is valid to its end.
        XCTAssertEqual(pass.validUntil, SherlaneDates.parse("2026-12-12T23:59:59Z"))
    }

    func testExactBytesWinOverText() {
        var ticket = SherlaneImportedTicket(id: 1, operatorNameSnapshot: nil, status: 0, ticketName: "T", routeDescription: nil,
                                            originName: nil, destinationName: nil, price: nil, currency: nil, validFrom: nil,
                                            validTo: nil, timeZoneId: nil, validityHasTime: nil)
        ticket.rawPayload = "lossy"
        ticket.payloadBytes = Data([0x01, 0xFF]).base64EncodedString()
        ticket.payloadBytesExact = true
        ticket.payloadSymbology = 0
        let code = SherlaneTicketMapping.barcode(ticket)
        XCTAssertEqual(code?.payload, Data([0x01, 0xFF]))
        XCTAssertNil(code?.message)
    }

    func testAReadingFillsWhatItFoundAndKeepsTheRest() {
        let pass = TicketPass(title: "Old", operatorName: "Kept", origin: "A")
        let read = SherlaneTicketExtraction(ticketName: "New", destinationName: "B", validFrom: "2026-12-12T10:00:00",
                                            timeZoneId: "Europe/Zagreb", validityHasTime: true)
        let out = SherlaneTicketMapping.apply(read, to: pass)
        XCTAssertEqual(out.title, "New")
        XCTAssertEqual(out.operatorName, "Kept")
        XCTAssertEqual(out.origin, "A")
        XCTAssertEqual(out.destination, "B")
        XCTAssertEqual(out.validFrom, date("2026-12-12 10:00", zagreb))
        XCTAssertEqual(out.timeZone, "Europe/Zagreb")
    }

    func testUploadPicksThePagesCode() {
        let upload = SherlaneTicketUpload(blobKey: "file", codes: [.init(blobKey: "p1", page: 1), .init(blobKey: "p2", page: 2)])
        XCTAssertEqual(upload.key(forPage: 1), "p2")
        XCTAssertEqual(upload.key(forPage: 5), "file")
        XCTAssertEqual(upload.key(forPage: nil), "file")
    }

    func testMultipartBodyNamesTheFileAndFields() {
        let body = SherlaneClient.multipart(boundary: "B", fileName: "a\"b.pdf", mimeType: "application/pdf", data: Data("PDF".utf8),
                                            fields: ["reading": "async"])
        let text = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(text.contains("name=\"reading\"\r\n\r\nasync\r\n"))
        XCTAssertTrue(text.contains("filename=\"a_b.pdf\""))
        XCTAssertTrue(text.contains("Content-Type: application/pdf\r\n\r\nPDF\r\n--B--"))
    }
}

/// The ticket store's own parts of the sync: used, the kept original, a reading that ended.
final class PassStoreSyncTests: XCTestCase {
    @MainActor func testUsedKeptOriginalAndReading() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PassStore(directory: dir)
        var pass = TicketPass(title: "Ticket")
        pass.readingKey = "blob"
        let saved = try await store.add(pass)
        XCTAssertTrue(store.pass(saved.id)?.waitsForReading == true)

        store.markUsed(saved.id, at: Date(timeIntervalSince1970: 100))
        store.markUsed(saved.id, at: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(store.pass(saved.id)?.usedAt, Date(timeIntervalSince1970: 100))

        try await store.setOriginal(Data("BEGIN:VCALENDAR".utf8), ext: "ics", for: saved.id)
        let url = try XCTUnwrap(store.originalURL(XCTUnwrap(store.pass(saved.id))))
        XCTAssertEqual(try Data(contentsOf: url), Data("BEGIN:VCALENDAR".utf8))

        store.forgetReading(saved.id)
        XCTAssertNil(store.pass(saved.id)?.readingKey)

        store.remove(saved.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testOlderSavedTicketsStillDecode() throws {
        // A ticket saved before 10.12.2026 has none of the new keys.
        let json = try JSONEncoder().encode(TicketPass(title: "Old"))
        XCTAssertFalse(String(decoding: json, as: UTF8.self).contains("usedAt"))
        let pass = try JSONDecoder().decode(TicketPass.self, from: json)
        XCTAssertNil(pass.timeZone)
        XCTAssertNil(pass.source)
        XCTAssertFalse(pass.isUsed)
        XCTAssertEqual(pass.importSource, .manual)
    }
}

final class TicketFileParserTests: XCTestCase {
    func testCalendarEventWithItsZone() throws {
        let ics = """
        BEGIN:VCALENDAR\r
        BEGIN:VEVENT\r
        SUMMARY:Zagreb Glavni kolodvor → Split\\, IC 521\r
        DTSTART;TZID=Europe/Zagreb:20261212T073000\r
        DTEND;TZID=Europe/Zagreb:20261212T134500\r
        LOCATION:Zagreb Glavni kolodvor\r
        DESCRIPTION:Booking reference: ABC123\\nSeat 45\r
         continued\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let events = CalendarTicketImport.events(ics)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].summary, "Zagreb Glavni kolodvor → Split, IC 521")
        XCTAssertEqual(events[0].zone, "Europe/Zagreb")
        XCTAssertEqual(events[0].description, "Booking reference: ABC123\nSeat 45continued")
        let pass = try CalendarTicketImport.read(ics: Data(ics.utf8))
        XCTAssertEqual(pass.source, .calendar)
        XCTAssertEqual(pass.timeZone, "Europe/Zagreb")
        XCTAssertEqual(pass.validFrom, ISO8601DateFormatter().date(from: "2026-12-12T06:30:00Z"))
        XCTAssertEqual(pass.validUntil, ISO8601DateFormatter().date(from: "2026-12-12T12:45:00Z"))
    }

    func testCalendarUtcAndAllDay() throws {
        let utc = CalendarTicketImport.events("BEGIN:VEVENT\nDTSTART:20260329T003000Z\nEND:VEVENT")
        XCTAssertEqual(utc.first?.start, ISO8601DateFormatter().date(from: "2026-03-29T00:30:00Z"))
        XCTAssertEqual(utc.first?.zone, "UTC")
        let zagreb = TimeZone(identifier: "Europe/Zagreb")!
        let day = try CalendarTicketImport.read(ics: Data("BEGIN:VEVENT\nSUMMARY:Day\nDTSTART;VALUE=DATE:20260329\nDTEND;VALUE=DATE:20260330\nEND:VEVENT".utf8),
                                                phoneZone: zagreb)
        XCTAssertEqual(day.validFrom, ISO8601DateFormatter().date(from: "2026-03-28T23:00:00Z"))
        XCTAssertEqual(day.validUntil, ISO8601DateFormatter().date(from: "2026-03-29T21:59:59Z"))
        XCTAssertThrowsError(try CalendarTicketImport.read(ics: Data("BEGIN:VCALENDAR\nEND:VCALENDAR".utf8)))
    }

    func testEmailWithAPdfAttachment() throws {
        let pdf = Data("%PDF-1.4 ticket".utf8)
        let eml = """
        From: Tickets <tickets@example.org>\r
        Subject: =?UTF-8?B?VmHFoWEga2FydGE=?=\r
        MIME-Version: 1.0\r
        Content-Type: multipart/mixed; boundary="XYZ"\r
        \r
        --XYZ\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        Your ticket Zagreb =E2=80=93 Split=\r
         is attached.\r
        --XYZ\r
        Content-Type: application/pdf; name="ticket.pdf"\r
        Content-Disposition: attachment; filename="ticket.pdf"\r
        Content-Transfer-Encoding: base64\r
        \r
        \(pdf.base64EncodedString())\r
        --XYZ--\r
        """
        let message = try EmailTicketImport.parse(Data(eml.utf8))
        XCTAssertEqual(message.subject, "Vaša karta")
        XCTAssertEqual(message.text, "Your ticket Zagreb – Split is attached.")
        XCTAssertEqual(message.attachments.count, 1)
        XCTAssertEqual(message.ticketAttachment?.kind, .pdf)
        XCTAssertEqual(message.ticketAttachment?.data, pdf)
    }

    func testEmailPrefersAWalletPassAndReadsHtmlText() throws {
        let eml = """
        Subject: Booking\r
        Content-Type: multipart/mixed; boundary=b\r
        \r
        --b\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <html><style>p{}</style><p>Price&nbsp;12&#8364;</p><br>Seat 4</html>\r
        --b\r
        Content-Type: image/png; name=logo.png\r
        Content-Transfer-Encoding: base64\r
        \r
        iVBORw0KGgo=\r
        --b\r
        Content-Type: application/vnd.apple.pkpass\r
        Content-Disposition: attachment; filename*=UTF-8''karta%201.pkpass\r
        Content-Transfer-Encoding: base64\r
        \r
        UEsDBA==\r
        --b--\r
        """
        let message = try EmailTicketImport.parse(Data(eml.utf8))
        XCTAssertEqual(message.text, "Price 12€\nSeat 4")
        XCTAssertEqual(message.ticketAttachment?.kind, .pkpass)
        XCTAssertEqual(message.ticketAttachment?.fileName, "karta 1.pkpass")
        let fromText = EmailTicketImport.pass(fromText: message)
        XCTAssertEqual(fromText.source, .email)
    }

    func testNotAnEmail() {
        XCTAssertThrowsError(try EmailTicketImport.parse(Data()))
    }

    func testWalletPassSourceAndOriginalKind() {
        XCTAssertEqual(TicketPass.Source.pkpass.originalExtension, "pkpass")
        XCTAssertEqual(TicketPass.Source.calendar.originalContentType, "text/calendar")
        XCTAssertEqual(TicketPass.Source(serverValue: 7), .email)
        XCTAssertNil(TicketPass.Source.pdf.originalExtension)
    }
}
