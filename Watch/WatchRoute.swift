import SwiftUI

/// Where a tap on the watch leads. One value per screen: the stack of them is the way back.
enum WatchRoute: Hashable {
    case tickets
    case ticket(String)
    /// A saved trip.
    case trip(String)
    /// A route from a search, not saved (yet).
    case route(OpenedRoute, from: String, to: String)
    /// The map of a whole trip (overview) or of one leg.
    case map(OpenedRoute, WatchTripPage)
    /// The vehicle's whole trip behind one ride (index of the leg in the trip).
    case vehicle(OpenedRoute, Int)
    /// The vehicle's whole trip behind one departure from a stop (complication, departure boards; #222).
    case departure(DepartureRef)
    case nearby
    case plan
    /// The planner with the destination already set.
    case planTo(SavedPlace)
    case saved
    case stop(SavedPlace)
}

/// The screen for a route.
struct WatchRouteView: View {
    let route: WatchRoute
    let nearby: WatchNearbyModel
    @Environment(WatchLibrary.self) private var library

    var body: some View {
        switch route {
        case .tickets:
            WatchTicketsView()
        case .ticket(let id):
            WatchTicketView(ticketId: id)
        case .trip(let id):
            if let trip = library.snapshot.trip(id) {
                WatchTripView(itinerary: trip.itinerary, from: trip.fromName, to: trip.toName)
            } else {
                WatchMessage(symbol: "tram", text: "Trip not found")
            }
        case .route(let opened, let from, let to):
            WatchTripView(itinerary: opened.itinerary, from: from, to: to)
        case .map(let opened, let page):
            WatchTripMapView(itinerary: library.snapshot.trip(for: opened.itinerary)?.itinerary ?? opened.itinerary, page: page)
        case .vehicle(let opened, let index):
            if let leg = opened.itinerary.legs[safe: index] {
                WatchVehicleTripView(leg: leg)
            } else {
                WatchMessage(symbol: "tram", text: "Trip not found")
            }
        case .departure(let departure):
            WatchDepartureTripView(departure: departure)
        case .nearby:
            WatchNearbyView(model: nearby)
        case .plan:
            WatchPlanView(destination: nil)
        case .planTo(let place):
            WatchPlanView(destination: place)
        case .saved:
            WatchSavedView()
        case .stop(let place):
            WatchStopView(place: place)
        }
    }
}

/// An icon and a short text in the middle of an empty screen.
struct WatchMessage: View {
    let symbol: String
    let text: LocalizedStringKey

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.secondary)
            Text(text).font(.footnote).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .accessibilityElement(children: .combine)
    }
}

