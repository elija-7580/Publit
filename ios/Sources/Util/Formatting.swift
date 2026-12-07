import Foundation

enum Fmt {
    static func duration(seconds: Int) -> String {
        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
        if minutes < 60 { return L10n.f("%lld min", minutes) }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? L10n.f("%lld h", h) : L10n.f("%lld h %lld min", h, m)
    }

    static func distance(meters: Double) -> String {
        // 999.6 m is "1.0 km", not "1000 m".
        if meters.rounded() < 1000 { return "\(Int(max(0, meters).rounded())) m" }
        numberLock.lock(); defer { numberLock.unlock() }
        let locale = Locale.current
        let f: NumberFormatter
        if let cached = numberFormatters[locale.identifier] { f = cached }
        else {
            f = NumberFormatter()
            f.locale = locale
            f.minimumFractionDigits = 1
            f.maximumFractionDigits = 1
            if numberFormatters.count >= 8 { numberFormatters.removeAll() }
            numberFormatters[locale.identifier] = f
        }
        return (f.string(from: NSNumber(value: meters / 1000)) ?? String(format: "%.1f", meters / 1000)) + " km"
    }

    static func changes(_ n: Int) -> String {
        n == 0 ? L10n.t("Direct") : n == 1 ? L10n.t("1 change") : L10n.f("%lld changes", n)
    }

    static func stops(_ n: Int) -> String {
        n == 0 ? L10n.t("No stops") : n == 1 ? L10n.t("1 stop") : L10n.f("%lld stops", n)
    }

    private static let numberLock = NSLock()
    private static var numberFormatters: [String: NumberFormatter] = [:]
    private static let lock = NSLock()
    private static var formatters: [String: DateFormatter] = [:]

    /// Keyed by the zone's name as sent by the server: no TimeZone lookup per row and redraw.
    private static func formatter(zoneID: String?) -> DateFormatter {
        lock.lock(); defer { lock.unlock() }
        let locale = Locale.current
        let key = locale.identifier + "|" + (zoneID ?? "")
        // The device zone can change while the app runs (travelling); stop zones cannot.
        if let f = formatters[key], zoneID != nil || f.timeZone == TimeZone.current { return f }
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone(zoneID)
        f.setLocalizedDateFormatFromTemplate("jmm")
        if formatters.count >= 32 { formatters.removeAll() }
        formatters[key] = f
        return f
    }

    /// Clock time in the stop's own time zone, so a trip in Istanbul shows Istanbul time
    /// even when the phone is still set to Vienna.
    static func time(_ date: Date, tz: String? = nil) -> String {
        formatter(zoneID: tz).string(from: date)
    }

    /// Whole calendar days from `start` to `end` in the stop's zone (0 = same day, 1 = after midnight).
    static func dayOffset(from start: Date, to end: Date, tz: String? = nil) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone(tz)
        return cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: end)).day ?? 0
    }

    private static var dayFormatters: [String: DateFormatter] = [:]

    /// Always the date itself, never "Yesterday"/"Tomorrow": "Sun 29 Nov" in the app language (route
    /// lists, where relative words next to departed and coming routes were hard to tell apart; feedback on build 116).
    static func dayLabel(_ date: Date, tz: String? = nil) -> String {
        lock.lock(); defer { lock.unlock() }
        let locale = Locale.current
        let zone = timeZone(tz)
        let key = "label|\(locale.identifier)|\(zone.identifier)"
        let f: DateFormatter
        if let cached = dayFormatters[key] { f = cached } else {
            f = DateFormatter()
            f.locale = locale
            f.timeZone = zone
            f.setLocalizedDateFormatFromTemplate("EEEdMMM")
            if dayFormatters.count >= 16 { dayFormatters.removeAll() }
            dayFormatters[key] = f
        }
        return f.string(from: date)
    }

    /// Weekday of `date` where the route starts, 1 = Sunday … 7 = Saturday (Gregorian).
    static func weekday(_ date: Date, tz: String? = nil) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone(tz)
        return cal.component(.weekday, from: date)
    }

    /// "Tomorrow" / "Yesterday" (system wording in every language) or a short date such as "Thu 5 Nov"
    /// when `date` falls on another calendar day than `reference`; nil on the same day.
    static func dayNote(_ date: Date, reference: Date, tz: String? = nil) -> String? {
        let days = dayOffset(from: reference, to: date, tz: tz)
        guard days != 0 else { return nil }
        let relative = abs(days) == 1
        lock.lock(); defer { lock.unlock() }
        let locale = Locale.current
        let zone = timeZone(tz)
        let key = "\(locale.identifier)|\(zone.identifier)|\(relative)"
        let f: DateFormatter
        if let cached = dayFormatters[key] { f = cached } else {
            f = DateFormatter()
            f.locale = locale
            f.timeZone = zone
            if relative {
                f.dateStyle = .medium
                f.timeStyle = .none
                f.doesRelativeDateFormatting = true
            } else {
                f.setLocalizedDateFormatFromTemplate("EEEdMMM")
            }
            if dayFormatters.count >= 16 { dayFormatters.removeAll() }
            dayFormatters[key] = f
        }
        return f.string(from: date)
    }

    static func timeZone(_ id: String?) -> TimeZone {
        id.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    /// Non-nil when the place's time zone differs from the device's at `date`.
    static func foreignZoneNote(tz: String?, at date: Date, device: TimeZone = .current) -> String? {
        guard let id = tz, let zone = TimeZone(identifier: id),
              zone.secondsFromGMT(for: date) != device.secondsFromGMT(for: date) else { return nil }
        let offset = zone.secondsFromGMT(for: date) / 60
        let sign = offset >= 0 ? "+" : "−"
        let h = abs(offset) / 60, m = abs(offset) % 60
        let gmt = m == 0 ? "GMT\(sign)\(h)" : String(format: "GMT\(sign)%d:%02d", h, m)
        let city = id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
        return L10n.f("Local time %@ (%@)", city, gmt)
    }
}

#if canImport(Darwin)
extension Fmt {
    /// "5 minutes ago" to the minute; under a minute "now". A plain string instead of
    /// `Text(date, style: .relative)`, which redraws itself every second.
    static func ago(_ date: Date, now: Date = .now, locale: Locale = .current) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.dateTimeStyle = .named
        f.unitsStyle = .full
        let seconds = now.timeIntervalSince(date)
        guard seconds >= 60 else { return f.localizedString(fromTimeInterval: 0) }
        let rounded = now.addingTimeInterval(-(seconds / 60).rounded(.down) * 60)
        return f.localizedString(for: rounded, relativeTo: now)
    }
}
#endif

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
