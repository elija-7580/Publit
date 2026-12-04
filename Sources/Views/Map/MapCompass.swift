// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import MapKit
import SwiftUI

/// The map view the compass belongs to, handed over once the map exists.
@MainActor
@Observable
final class MapCompassLink {
    var map: MKMapView?
}

/// MapKit's compass in the map controls column (#335): the system compass sat in the top corner,
/// under the search bar and, on phones with rounded corners, partly off screen and hard to reach.
/// It only shows while the map is turned (`adaptive`); tapping it turns north up again.
struct MapCompassView: UIViewRepresentable {
    let link: MapCompassLink

    func makeUIView(context: Context) -> MKCompassButton {
        let button = MKCompassButton(mapView: link.map)
        button.compassVisibility = .adaptive
        return button
    }

    func updateUIView(_ button: MKCompassButton, context: Context) {
        if button.mapView !== link.map { button.mapView = link.map }
    }
}
