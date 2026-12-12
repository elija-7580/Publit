import Foundation
import ActivityKit

/// Starts, updates and ends the Live Activity of a saved trip.
/// Updates happen when the app refreshes the trip (see `LiveRefresh`), and only when something
/// visible changed; the countdown itself runs on the lock screen without updates.
@MainActor
enum LiveTripActivity {
    /// iOS keeps a Live Activity for up to 8 hours.
    static let maxLead: TimeInterval = 8 * 3600

    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// How long "Arrived" stays on the lock screen after the arrival.
    static let afterArrival: TimeInterval = 3 * 60
    /// When the app goes to the background, the activity is ended with this much room after the
    /// expected arrival: without the app nothing updates it any more, and iOS would otherwise
    /// keep a finished trip on the lock screen for hours.
    static let backgroundGrace: TimeInterval = 5 * 60

    /// The running (not ended) activity of a trip.
    static func current(_ tripId: String) -> Activity<TripActivityAttributes>? {
        Activity<TripActivityAttributes>.activities.first {
            $0.attributes.tripId == tripId && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    static func isOver(_ trip: SavedTrip, now: Date = .now) -> Bool {
        now >= trip.endTime.addingTimeInterval(afterArrival)
    }

    static func isRunning(_ tripId: String) -> Bool { current(tripId) != nil }

    static func state(for trip: SavedTrip, now: Date = .now) -> TripActivityAttributes.ContentState {
        let s = TripStatus.at(now, trip.itinerary, countdown: false)
        let legs = trip.itinerary.legs
        let leg = legs.first { $0.isTransit && $0.endTime > now } ?? trip.itinerary.firstTransitLeg
        // The departure whose platform matters: the vehicle not yet left, else the next one.
        let riding = leg.map { $0.startTime <= now } ?? false
        let nextIndex = legs.firstIndex { $0.isTransit && $0.startTime > now }
        let departing = nextIndex.map { legs[$0] }
        var state = TripActivityAttributes.ContentState(
            phase: s.phase.rawValue, headline: s.headline, detail: s.detail, nextEvent: s.nextEvent,
            delayMinutes: s.delayMinutes, arrival: trip.endTime, lineName: leg?.lineName,
            lineColor: leg?.lineColors.background, lineTextColor: leg?.lineColors.text, updatedAt: now)
        state.stepMode = (legs.first { now < $0.endTime } ?? legs.first)?.mode
        state.direction = leg?.directionName
        if let leg, s.phase != .arrived, s.phase != .cancelled {
            state.legTime = riding ? leg.endTime : leg.startTime
            state.boardAt = riding ? nil : leg.from.name
        }
        state.tripStart = trip.startTime
        state.destination = trip.toName
        // On board with location: the next stop and stops to go, from where the phone really is.
        if s.phase == .riding, let note = GetOffAlerts.rideNote(trip.id) { state.detail = note }
        // Wish #65: stops to go in place of the countdown, if chosen and known from the location.
        if s.phase == .riding, UserDefaults.standard.bool(forKey: LiveActivityStops.defaultsKey) {
            state.stopsLeft = GetOffAlerts.stopsLeft(trip.id)
        }
        // On board: the end of the train nearest the exit or the next train ("Front of the train · Exit B2").
        if s.phase == .riding, let i = legs.firstIndex(where: { $0.isTransit && $0.endTime > now }),
           let short = ExitAdvice.forRide(i, in: legs)?.short {
            state.detail = state.detail.isEmpty ? short : short + " · " + state.detail
        }
        if let departing, s.phase != .cancelled, s.phase != .arrived {
            state.platform = TransitLabels.clean(departing.from.track).map { PlatformWord.short($0, mode: departing.mode) }
            state.platformChanged = departing.from.platformChange != nil ? true : nil
            if riding {
                state.then = L10n.f("Then: %@", L10n.f("%@ at %@", departing.lineName, Fmt.time(departing.startTime, tz: departing.from.tz)))
            }
        }
        return state
    }

    enum StartResult { case started, tooEarly, unavailable, failed(String) }

    @discardableResult
    static func start(_ trip: SavedTrip, hasTicket: Bool, now: Date = .now) -> StartResult {
        guard isAvailable else { return .unavailable }
        guard trip.startTime.timeIntervalSince(now) < maxLead else { return .tooEarly }
        if let running = current(trip.id) {
            Task { await running.update(content(trip, now: now)) }
            return .started
        }
        let attrs = TripActivityAttributes(tripId: trip.id, title: trip.title, hasTicket: hasTicket)
        do {
            _ = try Activity.request(attributes: attrs, content: content(trip, now: now), pushType: nil)
            return .started
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func update(_ trip: SavedTrip, now: Date = .now) async {
        guard let a = current(trip.id) else { return }
        if now >= trip.endTime {
            // Arrived: shown briefly, then gone.
            let gone = trip.endTime.addingTimeInterval(afterArrival)
            await a.end(content(trip, now: now), dismissalPolicy: gone > now ? .after(gone) : .immediate)
        } else {
            let new = content(trip, now: now)
            // Same text, times and colours: no redraw (it costs battery on the lock screen).
            // A stale one is sent again with its next stale date, so it keeps moving on by itself.
            let stale = a.content.staleDate.map { $0 <= now } ?? false
            guard stale || !same(a.content.state, new.state) else { return }
            await a.update(new)
        }
    }

    static func end(_ tripId: String) async {
        for a in Activity<TripActivityAttributes>.activities where a.attributes.tripId == tripId {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// App goes to the background: each running activity ends now, with its last state, and
    /// disappears by itself shortly after the arrival. Its countdown keeps running on the lock screen.
    /// Activities of removed trips and of trips already over go at once.
    /// - Parameter keeping: the trip the app goes on following in the background (the location follows
    ///   it, see `LocationManager.setTripTracking`). Its activity stays a running one: an ended activity
    ///   leaves the Dynamic Island and can no longer be updated, so delays, platforms and "next stop"
    ///   froze at the moment the phone was locked. It is handed over once the following ends.
    static func handOver(_ lookup: (String) -> SavedTrip?, keeping: String? = nil, now: Date = .now) async {
        for a in Activity<TripActivityAttributes>.activities where a.activityState == .active || a.activityState == .stale {
            guard let trip = lookup(a.attributes.tripId), !isOver(trip, now: now) else {
                await a.end(nil, dismissalPolicy: .immediate)
                continue
            }
            if trip.id == keeping {
                await update(trip, now: now)
                continue
            }
            let gone = trip.endTime.addingTimeInterval(now >= trip.endTime ? afterArrival : backgroundGrace)
            await a.end(content(trip, now: now), dismissalPolicy: .after(gone))
        }
    }

    /// App back in the foreground: activities handed over in the background are replaced by
    /// running ones again (so live times, delays and platforms update), finished ones removed.
    /// Returns the trips whose activity has to be started again.
    static func resume(_ lookup: (String) -> SavedTrip?, now: Date = .now) async -> [SavedTrip] {
        var restart: [SavedTrip] = []
        for a in Activity<TripActivityAttributes>.activities {
            let trip = lookup(a.attributes.tripId)
            switch a.activityState {
            case .active, .stale:
                if trip.map({ isOver($0, now: now) }) ?? true { await a.end(nil, dismissalPolicy: .immediate) }
            case .ended:
                await a.end(nil, dismissalPolicy: .immediate)
                if let trip, now < trip.endTime, !restart.contains(where: { $0.id == trip.id }) { restart.append(trip) }
            default:
                break
            }
        }
        return restart
    }

    static func same(_ a: TripActivityAttributes.ContentState, _ b: TripActivityAttributes.ContentState) -> Bool {
        var b = b
        b.updatedAt = a.updatedAt
        return a == b
    }

    private static func content(_ trip: SavedTrip, now: Date) -> ActivityContent<TripActivityAttributes.ContentState> {
        let state = state(for: trip, now: now)
        return ActivityContent(state: state, staleDate: staleDate(state, trip: trip, now: now))
    }

    /// Just after the countdown on screen ends, so iOS draws the activity again and it counts to the next
    /// time it carries (see `ActivityCue`), even with the app not running. At the latest after the arrival.
    static func staleDate(_ state: TripActivityAttributes.ContentState, trip: SavedTrip, now: Date) -> Date {
        let last = trip.endTime.addingTimeInterval(afterArrival)
        guard let next = ActivityCue.staleDate(nextEvent: state.nextEvent, legTime: state.legTime,
                                               arrival: state.arrival, now: now) else { return last }
        return min(next, last)
    }
}
