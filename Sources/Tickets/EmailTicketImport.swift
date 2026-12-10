// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A saved email (`.eml`, RFC 5322 with MIME parts), read on this iPhone: its subject, its text (HTML reduced to text) and
/// its attachments. A ticket attached to it (Wallet pass, PDF, calendar file, image) is read as that file; an email with
/// none is read from its text. The sender's address is never kept.
enum EmailTicketImport {
    struct Attachment: Equatable, Sendable {
        var contentType: String
        var fileName: String?
        var data: Data

        /// What Publit can read it as, by type or file name.
        var kind: Kind? {
            let type = contentType.lowercased(), name = fileName?.lowercased() ?? ""
            if type.contains("pkpass") || name.hasSuffix(".pkpass") { return .pkpass }
            if type == "application/pdf" || name.hasSuffix(".pdf") { return .pdf }
            if type == "text/calendar" || name.hasSuffix(".ics") { return .calendar }
            if type.hasPrefix("image/") || [".jpg", ".jpeg", ".png", ".heic", ".webp"].contains(where: name.hasSuffix) { return .image }
            return nil
        }

        enum Kind: Int, Comparable, Sendable {
            // In this order of preference: a Wallet pass carries the code exactly, then a PDF ticket, then the booking's
            // calendar entry, then a picture.
            case pkpass, pdf, calendar, image
            static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
        }
    }

    struct Message: Equatable, Sendable {
        var subject: String?
        /// The readable text of the email (the plain part, else the HTML part as text).
        var text: String
        var attachments: [Attachment]

        /// The attachment to read as the ticket: the most exact kind; the largest PDF or image of that kind.
        var ticketAttachment: Attachment? {
            attachments.filter { $0.kind != nil }.min { a, b in
                if a.kind != b.kind { return a.kind! < b.kind! }
                return a.data.count > b.data.count
            }
        }
    }

    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { L10n.t("This email could not be read.") }
    }

    static func parse(_ data: Data) throws -> Message {
        guard let entity = Entity(data) else { throw Failure.unreadable }
        var plain: [String] = [], html: [String] = [], attachments: [Attachment] = []
        collect(entity, plain: &plain, html: &html, attachments: &attachments, depth: 0)
        let text = plain.isEmpty ? html.map(htmlText).joined(separator: "\n") : plain.joined(separator: "\n")
        let subject = entity.header("subject").map(decodeWords)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        guard subject != nil || !text.isEmpty || !attachments.isEmpty else { throw Failure.unreadable }
        return Message(subject: subject, text: text, attachments: attachments)
    }

    /// The ticket read from the email's own text, when it has no attachment to read.
    static func pass(fromText message: Message) -> TicketPass {
        let lines = ([message.subject].compactMap { $0 } + message.text.components(separatedBy: .newlines))
            .map(TicketTextParser.clean).filter { !$0.isEmpty }
        var draft = TicketTextParser.parse(lines: Array(lines.prefix(400)))
        if draft.title == nil { draft.title = message.subject }
        var pass = TicketPass(draft: draft, barcode: nil)
        pass.source = .email
        return pass
    }

    // MARK: MIME

    /// One MIME entity: its headers and its raw body.
    struct Entity {
        var headers: [(String, String)]
        var body: Data

        init?(_ data: Data) {
            // Headers end at the first empty line (CRLF CRLF or LF LF).
            let bytes = [UInt8](data)
            var split: Int?
            var bodyStart = 0
            var i = 0
            while i < bytes.count {
                if bytes[i] == 0x0A {
                    if i + 1 < bytes.count, bytes[i + 1] == 0x0A { split = i; bodyStart = i + 2; break }
                    if i + 2 < bytes.count, bytes[i + 1] == 0x0D, bytes[i + 2] == 0x0A { split = i; bodyStart = i + 3; break }
                }
                i += 1
            }
            let headerBytes = split.map { Array(bytes[..<$0]) } ?? bytes
            let headerText = String(decoding: headerBytes, as: UTF8.self)
            var headers: [(String, String)] = []
            for line in headerText.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
                if let first = line.first, first == " " || first == "\t", !headers.isEmpty {
                    headers[headers.count - 1].1 += " " + line.trimmingCharacters(in: .whitespaces)
                } else if let colon = line.firstIndex(of: ":") {
                    headers.append((line[..<colon].lowercased(), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
                }
            }
            guard !headers.isEmpty else { return nil }
            self.headers = headers
            self.body = split == nil ? Data() : Data(bytes[min(bodyStart, bytes.count)...])
        }

        func header(_ name: String) -> String? { headers.first { $0.0 == name }?.1 }

        var contentType: String { (header("content-type") ?? "text/plain").split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? "text/plain" }

        func parameter(_ header: String, _ name: String) -> String? {
            guard let value = self.header(header) else { return nil }
            for part in value.split(separator: ";").dropFirst() {
                let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pair.count == 2, pair[0].lowercased() == name || pair[0].lowercased() == name + "*" {
                    let raw = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    // RFC 2231 (`filename*=UTF-8''name.pdf`).
                    if pair[0].hasSuffix("*"), let quote = raw.range(of: "''") {
                        return String(raw[quote.upperBound...]).removingPercentEncoding ?? raw
                    }
                    return decodeWords(raw)
                }
            }
            return nil
        }

        /// The body with its transfer encoding undone.
        var decodedBody: Data {
            switch (header("content-transfer-encoding") ?? "").lowercased() {
            case "base64":
                let compact = String(decoding: body, as: UTF8.self).filter { !$0.isWhitespace }
                return Data(base64Encoded: compact, options: .ignoreUnknownCharacters) ?? Data()
            case "quoted-printable":
                return quotedPrintable(body)
            default:
                return body
            }
        }

        var text: String {
            let charset = parameter("content-type", "charset")?.lowercased() ?? "utf-8"
            return EmailTicketImport.text(decodedBody, charset: charset)
        }
    }

    private static func collect(_ entity: Entity, plain: inout [String], html: inout [String], attachments: inout [Attachment], depth: Int) {
        guard depth < 8 else { return }
        let type = entity.contentType
        if type.hasPrefix("multipart/"), let boundary = entity.parameter("content-type", "boundary") {
            for part in parts(entity.body, boundary: boundary) {
                if let child = Entity(part) { collect(child, plain: &plain, html: &html, attachments: &attachments, depth: depth + 1) }
            }
            return
        }
        if type == "message/rfc822", let inner = Entity(entity.decodedBody) {
            collect(inner, plain: &plain, html: &html, attachments: &attachments, depth: depth + 1)
            return
        }
        let disposition = (entity.header("content-disposition") ?? "").lowercased()
        let name = entity.parameter("content-disposition", "filename") ?? entity.parameter("content-type", "name")
        let isAttachment = disposition.hasPrefix("attachment") || (name != nil && !type.hasPrefix("text/plain") && !type.hasPrefix("text/html"))
        if !isAttachment && type == "text/plain" { plain.append(entity.text); return }
        if !isAttachment && type == "text/html" { html.append(entity.text); return }
        let data = entity.decodedBody
        guard !data.isEmpty else { return }
        attachments.append(Attachment(contentType: type, fileName: name, data: data))
    }

    /// The parts of a multipart body between `--boundary` lines.
    static func parts(_ body: Data, boundary: String) -> [Data] {
        let delimiter = Data(("--" + boundary).utf8)
        var parts: [Data] = []
        var searchStart = body.startIndex
        var partStart: Data.Index?
        while let range = body.range(of: delimiter, in: searchStart..<body.endIndex) {
            if let start = partStart {
                var end = range.lowerBound
                // The line break before the delimiter belongs to it.
                if end > start, body[end - 1] == 0x0A { end -= 1 }
                if end > start, body[end - 1] == 0x0D { end -= 1 }
                parts.append(body.subdata(in: start..<max(start, end)))
            }
            var next = range.upperBound
            // The closing delimiter ends with "--".
            if next + 1 < body.endIndex, body[next] == 0x2D, body[next + 1] == 0x2D { break }
            while next < body.endIndex, body[next] != 0x0A { next += 1 }
            partStart = min(next + 1, body.endIndex)
            searchStart = partStart!
        }
        return parts
    }

    static func quotedPrintable(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        func hex(_ b: UInt8) -> UInt8? {
            switch b {
            case 0x30...0x39: return b - 0x30
            case 0x41...0x46: return b - 0x37
            case 0x61...0x66: return b - 0x57
            default: return nil
            }
        }
        while i < bytes.count {
            if bytes[i] == 0x3D {
                // A soft line break ("=" at the end of a line) joins the lines.
                if i + 1 < bytes.count, bytes[i + 1] == 0x0A { i += 2; continue }
                if i + 2 < bytes.count, bytes[i + 1] == 0x0D, bytes[i + 2] == 0x0A { i += 3; continue }
                if i + 2 < bytes.count, let h = hex(bytes[i + 1]), let l = hex(bytes[i + 2]) {
                    out.append(h << 4 | l)
                    i += 3
                    continue
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return Data(out)
    }

    static func text(_ data: Data, charset: String) -> String {
        let encoding: String.Encoding
        switch charset {
        case "iso-8859-1", "latin1", "us-ascii": encoding = .isoLatin1
        case "iso-8859-2", "latin2": encoding = .isoLatin2
        case "windows-1250", "cp1250": encoding = .windowsCP1250
        case "windows-1252", "cp1252": encoding = .windowsCP1252
        default: encoding = .utf8
        }
        return String(data: data, encoding: encoding) ?? String(decoding: data, as: UTF8.self)
    }

    /// RFC 2047 encoded words in a header (`=?UTF-8?B?…?=`, `=?ISO-8859-1?Q?…?=`) decoded; the rest as it is.
    static func decodeWords(_ value: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "=\\?([^?]+)\\?([BbQq])\\?([^?]*)\\?=") else { return value }
        let ns = value as NSString
        var out = ""
        var last = 0
        var lastWasWord = false
        for match in regex.matches(in: value, range: NSRange(location: 0, length: ns.length)) {
            let between = ns.substring(with: NSRange(location: last, length: match.range.location - last))
            // White space between two encoded words is not part of the text.
            if !(lastWasWord && between.trimmingCharacters(in: .whitespaces).isEmpty) { out += between }
            let charset = ns.substring(with: match.range(at: 1)).lowercased()
            let mode = ns.substring(with: match.range(at: 2)).uppercased()
            let payload = ns.substring(with: match.range(at: 3))
            let data: Data
            if mode == "B" {
                data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) ?? Data()
            } else {
                data = quotedPrintable(Data(payload.replacingOccurrences(of: "_", with: " ").utf8))
            }
            out += text(data, charset: charset)
            last = match.range.location + match.range.length
            lastWasWord = true
        }
        out += ns.substring(from: last)
        return out
    }

    /// HTML reduced to its text: scripts and styles dropped, block ends as line breaks, entities decoded.
    static func htmlText(_ html: String) -> String {
        var s = html
        for pattern in ["(?is)<(script|style|head)[^>]*>.*?</\\1>", "(?i)<br\\s*/?>", "(?i)</(p|div|tr|li|h[1-6]|table)>", "(?s)<[^>]+>"] {
            let replacement = pattern.contains("br") || pattern.contains("</(p") ? "\n" : pattern.hasPrefix("(?s)<[^") ? " " : ""
            s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&euro;": "€"]
        for (entity, char) in entities { s = s.replacingOccurrences(of: entity, with: char) }
        if let numeric = try? NSRegularExpression(pattern: "&#(\\d{1,7});") {
            let ns = s as NSString
            var decoded = ""
            var last = 0
            for match in numeric.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                decoded += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                if let code = UInt32(ns.substring(with: match.range(at: 1))), let scalar = Unicode.Scalar(code) {
                    decoded.unicodeScalars.append(scalar)
                }
                last = match.range.location + match.range.length
            }
            s = decoded + ns.substring(from: last)
        }
        return s.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
