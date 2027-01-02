import Foundation

/// A connection the user saved (e.g. "Friday 18:12 to Bari airport"). Stored on the device; upcoming ones also in
/// the person's own iCloud when they turned that on (`CloudTrips`).
struct SavedTrip: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var itinerary: Itinerary
    var fromName: String
    var toName: String
    let savedAt: Date
    var refreshedAt: Date?
    /// "Remind me to leave" is on: notification plus Live Activity.
    var followLive: Bool? = nil
    /// Arrival at the destination by the timetable when the trip was saved. Kept when the trip gets a
    /// new connection (missed change), so "Lost time" (#321) counts what the missed change cost.
    var plannedArrival: Date? = nil
    /// The trip's ID in iCloud when it is not its own (#498): the same route was saved on two devices, and each
    /// keeps the ID its reminders and tickets point to.
    var cloudId: String? = nil

    var startTime: Date { itinerary.startTime }
    var endTime: Date { itinerary.endTime }
    var title: String { "\(fromName) → \(toName)" }
    /// This phone only: opens the saved trip (Live Activity, reminders).
    var deepLink: URL { DeepLink.trip(id).url }
    /// The route itself, for other people and other devices.
    var shared: SharedRoute { SharedRoute(itinerary, fromName: fromName, toName: toName) }

    static func == (a: SavedTrip, b: SavedTrip) -> Bool {
        // followLive too: otherwise SwiftUI may skip redrawing a trip whose reminder was switched.
        a.id == b.id && a.itinerary.id == b.itinerary.id && a.refreshedAt == b.refreshedAt && a.followLive == b.followLive
    }
    func hash(into h: inout Hasher) { h.combine(id) }
}
