// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What the iPhone remembers about the tickets it shares with the Sherlane account (owner, 2026-12-10): which local
/// ticket is which account ticket (`links`, pass id → ticket id), the account tickets both sides held after the last sync
/// (`base`), the account tickets deleted here that the account keeps as a record (`dropped`: a used or expired ticket
/// cannot be cancelled), and the trip each linked ticket was on at the last sync (`trips`, ticket id → journey id).
struct SherlaneTicketSyncState: Codable, Equatable, Sendable {
    var links: [String: String] = [:]
    var base: Set<String> = []
    var dropped: Set<String> = []
    var trips: [String: String] = [:]

    var syncState: SherlaneSyncState { SherlaneSyncState(links: links, base: base) }
}

/// The pure plan of one ticket sync, on top of `SherlaneSyncPlan`'s three-way plan.
enum SherlaneTicketSyncPlan {
    /// A ticket on this iPhone, as the plan sees it.
    struct Local: Equatable, Sendable {
        var id: String
        /// Waiting for an AI reading the rider has not checked: it is not sent yet.
        var waitsForReading = false
    }

    /// A ticket on the account, as the plan sees it.
    struct Remote: Equatable, Sendable {
        var key: String
        var clientId: String?
        var status: Int
    }

    /// The plan, and the state with the links found by client id (the caller saves it once the plan has run).
    static func plan(local: [Local], server: [Remote], state: SherlaneTicketSyncState) -> (plan: SherlaneSyncPlan.Plan, state: SherlaneTicketSyncState) {
        var state = state
        // A ticket that names its iPhone id (clientId) is linked, also after a sign-out or on a second iPhone with the same
        // ticket from iCloud: never a second copy.
        let localIds = Set(local.map(\.id))
        let linked = Set(state.links.values)
        for remote in server where remote.status != SherlaneTicketService.cancelled && !linked.contains(remote.key) {
            guard let client = SherlaneSyncPlan.uuidKey(remote.clientId),
                  let id = localIds.first(where: { SherlaneSyncPlan.uuidKey($0) == client }), state.links[id] == nil else { continue }
            state.links[id] = remote.key
        }
        // Cancelled on the account is deleted (from another phone, or here); a dropped one stays only as the account's record.
        let live = server.filter { $0.status != SherlaneTicketService.cancelled && !state.dropped.contains($0.key) }.map(\.key)
        var plan = SherlaneSyncPlan.plan(local: local.map(\.id), server: live, state: state.syncState)
        let waiting = Set(local.filter(\.waitsForReading).map(\.id))
        plan.create.removeAll { waiting.contains($0) }
        // A dropped key no longer on the account needs no memory.
        let all = Set(server.map(\.key))
        state.dropped = state.dropped.intersection(all)
        return (plan, state)
    }

    /// The new base after a sync: every account ticket still linked to a ticket here.
    static func rebased(_ state: SherlaneTicketSyncState) -> SherlaneTicketSyncState {
        var copy = state
        copy.base = Set(copy.links.values)
        copy.trips = copy.trips.filter { copy.base.contains($0.key) }
        return copy
    }

    /// What to do with the status of a ticket both sides hold. Used is final on the account; Publit has no undo for it.
    enum StatusMove: Equatable, Sendable { case none, markUsedOnAccount, markUsedHere }

    static func statusMove(usedHere: Bool, remoteStatus: Int) -> StatusMove {
        if usedHere && remoteStatus == SherlaneTicketService.active { return .markUsedOnAccount }
        if !usedHere && remoteStatus == SherlaneTicketService.used { return .markUsedHere }
        return .none
    }

    /// Which trip a linked ticket belongs to, three-way: `here` is the journey of the ticket's trip on this iPhone (nil: no
    /// trip), `account` the journey the account has it on, `base` the one at the last sync.
    enum TripMove: Equatable, Sendable {
        case none
        /// Changed here: put it on `add` (which also takes it off any other), or take it off `remove`.
        case push(add: String?, remove: String?)
        /// Changed on the account: the ticket's trip here becomes this journey's (nil: no trip).
        case pull(String?)
    }

    static func tripMove(here: String?, account: String?, base: String?) -> TripMove {
        if here == account { return .none }
        if here != base { return .push(add: here, remove: here == nil ? account : nil) }
        return .pull(account)
    }
}

/// How a ticket here and a ticket on the account map onto each other. Pure, so it is tested without a server.
enum SherlaneTicketMapping {
    /// The request that puts a ticket of this iPhone on the account. `zone` is the zone the times are written in (the
    /// ticket's own, else the phone's: the zone its times were read or typed in).
    static func createRequest(_ pass: TicketPass, zone: TimeZone, blobKey: String?, source: TicketPass.Source) -> SherlaneCreateImportedTicket {
        let price = price(pass.price)
        let validity = validity(from: pass.validFrom, until: pass.validUntil, zone: zone)
        var code: String?
        var format: Int?
        if blobKey == nil, let barcode = pass.barcode, let message = barcode.message, barcode.payload == nil {
            code = String(message.prefix(8000))
            format = barcode.format == .qr ? 0 : 1
        } else if blobKey == nil, pass.barcode == nil, let reference = pass.reference {
            code = String(reference.prefix(8000))
            format = 4
        }
        let route = [pass.origin, pass.destination].compactMap { $0?.nilIfEmpty }
        return SherlaneCreateImportedTicket(
            clientId: SherlaneSyncPlan.uuidKey(pass.id),
            operatorNameSnapshot: clip(pass.operatorName, 200),
            source: blobKey == nil && ![.manual, .text].contains(source) ? TicketPass.Source.manual.serverValue : source.serverValue,
            ticketName: clip(pass.title.nilIfEmpty ?? pass.category.title, 200),
            routeDescription: clip(pass.via.map { v in route.count == 2 ? "\(route[0]) – \(v) – \(route[1])" : v }, 500),
            originName: clip(pass.origin, 200),
            destinationName: clip(pass.destination, 200),
            price: price?.amount,
            currency: price?.currency,
            validFrom: validity.from,
            validTo: validity.to,
            timeZoneId: (validity.from != nil || validity.to != nil) ? zone.identifier : nil,
            validityHasTime: validity.hasTime,
            rawPayload: code,
            payloadFormat: format,
            sourceFileBlobKey: blobKey)
    }

    /// The validity as wall clocks in `zone`. Dates without a time of day (from 00:00, until 23:59) are sent as printed days.
    static func validity(from: Date?, until: Date?, zone: TimeZone) -> (from: String?, to: String?, hasTime: Bool) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        func isClock(_ d: Date, _ hour: Int, _ minute: Int) -> Bool {
            let c = calendar.dateComponents([.hour, .minute], from: d)
            return c.hour == hour && c.minute == minute
        }
        let startOfDay = from.map { isClock($0, 0, 0) } ?? true
        let endOfDay = until.map { isClock($0, 23, 59) } ?? true
        let hasTime = !(startOfDay && endOfDay) && (from != nil || until != nil)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = hasTime ? "yyyy-MM-dd'T'HH:mm:ss" : "yyyy-MM-dd'T'00:00:00"
        return (from.map(formatter.string(from:)), until.map(formatter.string(from:)), hasTime)
    }

    /// A printed price ("€ 19,90", "19.90 EUR", "CHF 12.–") as an amount and its ISO currency. Nil when either is unclear:
    /// the account needs both or neither.
    static func price(_ text: String?) -> (amount: Decimal, currency: String)? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let symbols: [(String, String)] = [("€", "EUR"), ("£", "GBP"), ("zł", "PLN"), ("Kč", "CZK"), ("Ft", "HUF"), ("lei", "RON"),
                                           ("₺", "TRY"), ("₴", "UAH"), ("US$", "USD")]
        var currency: String?
        for (symbol, code) in symbols where text.range(of: symbol, options: .caseInsensitive) != nil { currency = code; break }
        if currency == nil, let match = text.range(of: "\\b[A-Z]{3}\\b", options: .regularExpression) {
            currency = String(text[match])
        }
        guard let currency else { return nil }
        guard let numberRange = text.range(of: "\\d{1,3}(?:[ .’'\u{00A0}]\\d{3})*(?:[.,]\\d{1,2})?|\\d+(?:[.,]\\d{1,2})?",
                                           options: .regularExpression) else { return nil }
        var number = String(text[numberRange]).replacingOccurrences(of: "[ ’'\u{00A0}]", with: "", options: .regularExpression)
        // The last separator followed by one or two digits is the decimal one; any other is a thousands separator.
        if let last = number.lastIndex(where: { $0 == "." || $0 == "," }), number.distance(from: last, to: number.endIndex) <= 3 {
            let whole = number[..<last].replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
            number = whole + "." + number[number.index(after: last)...]
        } else {
            number = number.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "")
        }
        guard let amount = Decimal(string: number, locale: Locale(identifier: "en_US_POSIX")), amount >= 0 else { return nil }
        return (amount, currency)
    }

    /// The code format of a `BarcodeSymbology` number.
    static func format(symbology: Int?) -> TicketPass.Barcode.Format? {
        switch symbology {
        case 0: return .qr
        case 1: return .aztec
        case 2: return .pdf417
        case 3: return .dataMatrix
        case 4: return .code128
        case 5: return .code39
        case 6: return .ean13
        case 7: return .itf
        default: return nil
        }
    }

    /// The code of an account ticket: its exact bytes when the account has them, else its text. Older tickets without a
    /// symbology keep the coarse format (QR, else a barcode drawn as Code 128).
    static func barcode(_ ticket: SherlaneImportedTicket) -> TicketPass.Barcode? {
        let bytes = ticket.payloadBytesExact == true ? ticket.payloadBytes.flatMap { Data(base64Encoded: $0) } : nil
        guard bytes != nil || ticket.rawPayload?.isEmpty == false else { return nil }
        let format = format(symbology: ticket.payloadSymbology)
            ?? (ticket.payloadFormat == 0 ? .qr : ticket.payloadFormat == 1 ? .code128 : nil)
        guard let format else { return nil }
        return TicketPass.Barcode(format: format, message: bytes == nil ? ticket.rawPayload : nil, payload: bytes)
    }

    /// A ticket of the account as a ticket on this iPhone (without its files, which the sync fetches). Nothing is
    /// guessed: the type is "Other ticket" (the account does not say), the price is shown as the account has it.
    static func pass(from ticket: SherlaneImportedTicket, id: String, now: Date = .now) -> TicketPass {
        let start = ticket.validFrom.flatMap(SherlaneDates.parse)
        var end = ticket.validTo.flatMap(SherlaneDates.parse)
        // Printed days: the account keeps the last day's start; the ticket is valid to its end.
        if ticket.validityHasTime == false, let e = end, let zone = ticket.timeZoneId.flatMap(TimeZone.init(identifier:)) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let c = calendar.dateComponents([.hour, .minute], from: e)
            if c.hour == 0 && c.minute == 0 {
                end = e.addingTimeInterval(86_399)
            }
        }
        var price: String?
        if let amount = ticket.price, let currency = ticket.currency {
            price = amount.formatted(.currency(code: currency))
        }
        var pass = TicketPass(id: id, title: ticket.ticketName ?? ticket.routeDescription ?? "", operatorName: ticket.operatorNameSnapshot,
                              category: .other, symbol: .ticket, origin: ticket.originName, destination: ticket.destinationName,
                              price: price, validFrom: start, validUntil: end, barcode: barcode(ticket),
                              style: PassStyle.suggested(forOperator: ticket.operatorNameSnapshot) ?? .standard, createdAt: now)
        if ticket.payloadFormat == 4, pass.barcode == nil { pass.reference = ticket.rawPayload }
        pass.timeZone = ticket.timeZoneId
        pass.source = ticket.source.flatMap(TicketPass.Source.init(serverValue:))
        if ticket.status == SherlaneTicketService.used {
            pass.usedAt = ticket.updatedAt.flatMap(SherlaneDates.parse) ?? now
        }
        return pass
    }

    /// The fields a reading found, over a ticket here: each value the reading has replaces the ticket's, the rest stays.
    /// The rider checks the result before it is saved.
    static func apply(_ e: SherlaneTicketExtraction, to pass: TicketPass, phoneZone: TimeZone = .current) -> TicketPass {
        var p = pass
        if let v = e.ticketName?.nilIfEmpty ?? e.routeDescription?.nilIfEmpty { p.title = v }
        if let v = e.operatorNameSnapshot?.nilIfEmpty { p.operatorName = v }
        if let v = e.originName?.nilIfEmpty { p.origin = v }
        if let v = e.destinationName?.nilIfEmpty { p.destination = v }
        if let amount = e.price, let currency = e.currency { p.price = amount.formatted(.currency(code: currency)) }
        let zone = e.timeZoneId.flatMap(TimeZone.init(identifier:)) ?? phoneZone
        if let v = e.validFrom.flatMap({ wallClock($0, zone: zone, end: false, hasTime: e.validityHasTime ?? true) }) { p.validFrom = v }
        if let v = e.validTo.flatMap({ wallClock($0, zone: zone, end: true, hasTime: e.validityHasTime ?? true) }) { p.validUntil = v }
        if e.validFrom != nil || e.validTo != nil { p.timeZone = zone.identifier }
        return p
    }

    /// A reading's printed time ("2026-12-12T10:00:00", a trailing Z meaning no offset) in `zone`. A printed day's end is
    /// 23:59:59 of that day.
    static func wallClock(_ text: String, zone: TimeZone, end: Bool, hasTime: Bool) -> Date? {
        let trimmed = String(text.prefix(19))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        guard let date = formatter.date(from: trimmed) else { return nil }
        if !hasTime {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let day = calendar.startOfDay(for: date)
            return end ? day.addingTimeInterval(86_399) : day
        }
        return date
    }

    /// The content type of a saved image, by its first bytes (the account checks the same way): PNG, WebP, HEIC, else JPEG.
    static func imageType(_ data: Data) -> String {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if head.count >= 12, head[0...3] == [0x52, 0x49, 0x46, 0x46], head[8...11] == [0x57, 0x45, 0x42, 0x50] { return "image/webp" }
        if head.count >= 12, String(bytes: head[4...7], encoding: .ascii) == "ftyp" { return "image/heic" }
        return "image/jpeg"
    }

    private static func clip(_ text: String?, _ limit: Int) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.prefix(limit))
    }
}
