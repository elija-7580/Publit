// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// `SavedTravellerResponse` as Publit reads it. `bornOn` is the server's `yyyy-MM-dd` date, or nil.
struct SherlaneTraveller: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let givenName: String
    let familyName: String
    let bornOn: String?
    let type: SherlaneTravellerType
}

/// `TravellerType`: the words the server sends and reads.
enum SherlaneTravellerType: String, Codable, CaseIterable, Identifiable, Sendable {
    case adult = "Adult"
    case child = "Child"
    case infant = "Infant"
    case senior = "Senior"
    case youth = "Youth"

    var id: String { rawValue }

    /// The name on screen.
    var title: String {
        switch self {
        case .adult: return L10n.t("Adult")
        case .child: return L10n.t("Child")
        case .infant: return L10n.t("Infant")
        case .senior: return L10n.t("Senior")
        case .youth: return L10n.t("Youth")
        }
    }
}

/// `CreateSavedTravellerRequest`; a PUT sends the same fields (the whole traveller is replaced).
struct SherlaneTravellerDraft: Encodable, Equatable, Sendable {
    let givenName: String
    let familyName: String
    let bornOn: String?
    let type: SherlaneTravellerType
}

/// `UpdateProfileRequest`: nil leaves a field empty on the server.
private struct ProfileUpdateBody: Encodable {
    let fullName: String?
    let email: String?
}

/// The account's own fields and saved travellers (`profile` routes). Every call needs the rider's session.
enum SherlaneProfile {
    /// `PUT profile`: the full name (may be empty) and the email address.
    static func update(fullName: String, email: String) async throws {
        let name = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        try await SherlaneClient.shared.putVoid("profile", body: ProfileUpdateBody(
            fullName: name.isEmpty ? nil : name,
            email: email.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    static func travellers() async throws -> [SherlaneTraveller] {
        try await SherlaneClient.shared.get("profile/travellers")
    }

    static func addTraveller(_ draft: SherlaneTravellerDraft) async throws {
        try await SherlaneClient.shared.postVoid("profile/travellers", body: draft)
    }

    static func updateTraveller(id: Int, _ draft: SherlaneTravellerDraft) async throws {
        try await SherlaneClient.shared.putVoid("profile/travellers/\(id)", body: draft)
    }

    static func deleteTraveller(id: Int) async throws {
        try await SherlaneClient.shared.delete("profile/travellers/\(id)")
    }
}

/// The checks a saved traveller passes before it is sent. They follow the server's rules (`SavedTravellerManager.Validate`):
/// names 1 to 100 characters after trimming, no birth date in the future, and a birth date for a child or an infant.
enum SherlaneTravellerRules {
    static let maxTravellers = 9
    static let nameLimit = 100

    enum Problem: Equatable {
        case givenName
        case familyName
        case bornOnInFuture
        case bornOnRequired
    }

    /// The calendar for birth dates: Gregorian, in the phone's zone.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// A new traveller is allowed only while the rider keeps fewer than the maximum.
    static func canAdd(currentCount: Int) -> Bool {
        currentCount < maxTravellers
    }

    /// Whether the kind needs a birth date.
    static func needsBirthDate(_ type: SherlaneTravellerType) -> Bool {
        type == .child || type == .infant
    }

    /// The first problem with the form, or nil when it can be sent. `today` is the phone's today, compared by calendar day.
    static func problem(givenName: String, familyName: String, type: SherlaneTravellerType, bornOn: Date?, today: Date,
                        calendar: Calendar = SherlaneTravellerRules.calendar) -> Problem? {
        if !isValidName(givenName) { return .givenName }
        if !isValidName(familyName) { return .familyName }
        if let bornOn, calendar.startOfDay(for: bornOn) > calendar.startOfDay(for: today) { return .bornOnInFuture }
        if bornOn == nil && needsBirthDate(type) { return .bornOnRequired }
        return nil
    }

    /// The request for a form that passed `problem`: names trimmed, the birth date as `yyyy-MM-dd`.
    static func draft(givenName: String, familyName: String, type: SherlaneTravellerType, bornOn: Date?,
                      calendar: Calendar = SherlaneTravellerRules.calendar) -> SherlaneTravellerDraft {
        SherlaneTravellerDraft(givenName: trimmed(givenName), familyName: trimmed(familyName),
                               bornOn: bornOn.map { dateString($0, calendar: calendar) }, type: type)
    }

    /// `yyyy-MM-dd` for a calendar day.
    static func dateString(_ date: Date, calendar: Calendar = SherlaneTravellerRules.calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04ld-%02ld-%02ld", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The day a `yyyy-MM-dd` text names, or nil when it is not one.
    static func date(from text: String, calendar: Calendar = SherlaneTravellerRules.calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        return calendar.date(from: components)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isValidName(_ text: String) -> Bool {
        (1...nameLimit).contains(trimmed(text).count)
    }
}
