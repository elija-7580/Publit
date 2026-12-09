import SwiftUI

/// "6 min walk · 450 m" to exactly this stop (the right side of the road), estimated from the distance.
/// Hidden while you are at the stop (`Reach.atStopMeters`).
struct WalkThereRow: View {
    let name: String
    let coordinate: LatLon
    @Environment(LocationManager.self) private var location

    /// Farther than this, walking is not the way to get there.
    static let maxDistance = 4000.0

    var body: some View {
        if let here = location.coordinate {
            let meters = here.distance(to: coordinate)
            if meters <= Self.maxDistance, !Reach.isAtStop(meters: meters) {
                Label { Text(verbatim: text(meters)) } icon: { Image(systemName: "figure.walk") }
                    .accessibilityLabel(L10n.f("Walk there: %@", text(meters)))
                    .accessibilityIdentifier("walkThere")
            }
        }
    }

    private func text(_ meters: Double) -> String {
        // About 4.5 km/h along streets (a third longer than the straight line).
        let minutes = Int((meters * 1.3 / 1.25 / 60).rounded(.up))
        return L10n.f("%lld min walk · %@", max(1, minutes), Fmt.distance(meters: meters))
    }
}
