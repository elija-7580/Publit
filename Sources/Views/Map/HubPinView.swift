// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import MapKit
import UIKit

/// A train or metro station on the zoomed-out city map (see `MapHub`).
final class HubPin: NSObject, MKAnnotation {
    var hub: MapHub
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String? { hub.name }
    init(_ h: MapHub) { hub = h; coordinate = h.coordinate.clCoordinate }
}

/// Like on Apple Maps' transit view: a small ring on the line, and for the big stations the name
/// beside it in bold, with a dark (or light) halo so it reads over lines and streets.
final class HubPinView: MKAnnotationView {
    static let reuseId = "hub"
    private let dot = UIView()
    private let label = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        canShowCallout = false
        collisionMode = .circle
        addSubview(dot)
        addSubview(label)
        label.numberOfLines = 2
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 2
        label.layer.shadowOffset = .zero
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ hub: MapHub) {
        let dark = traitCollection.userInterfaceStyle == .dark
        // As on Apple's transit map: small and all alike, blue where trains stop, light where only
        // the metro does, each on a thin rim in the map's colour (Dec 2026; before white rings of 6–8 pt).
        let size: CGFloat = hub.labeled ? 7 : 6
        dot.frame = CGRect(x: 0, y: 0, width: size, height: size)
        dot.layer.cornerRadius = size / 2
        dot.layer.borderWidth = 1
        if hub.rail {
            dot.backgroundColor = UIColor(hex: LiveMap.strokeHex(LiveMap.railBlueHex, dark: dark))
            dot.layer.borderColor = (dark ? UIColor(white: 0.1, alpha: 1) : UIColor.white).cgColor
        } else {
            dot.backgroundColor = dark ? UIColor(white: 0.88, alpha: 1) : .white
            dot.layer.borderColor = (dark ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 0.45, alpha: 1)).cgColor
        }
        label.isHidden = !hub.labeled
        if hub.labeled {
            // The main station a size bigger, as on Apple's map ("Wien Hbf" over "Wien Meidling").
            label.text = hub.name
            label.font = .systemFont(ofSize: hub.primary ? 17 : 13, weight: hub.primary ? .bold : .semibold)
            label.textColor = dark ? .white : UIColor(white: 0.1, alpha: 1)
            label.layer.shadowColor = (dark ? UIColor.black : UIColor.white).cgColor
            let fit = label.sizeThatFits(CGSize(width: 150, height: 60))
            label.frame = CGRect(x: size + 4, y: (size - fit.height) / 2, width: fit.width, height: fit.height)
        }
        // The dot sits on the station; the name hangs to its right.
        let width = hub.labeled ? label.frame.maxX : size
        let top = hub.labeled ? min(0, label.frame.minY) : 0
        let height = hub.labeled ? max(size, label.frame.height) : size
        if hub.labeled, top < 0 {
            dot.frame.origin.y = -top
            label.frame.origin.y = 0
        }
        frame.size = CGSize(width: width, height: height)
        centerOffset = CGPoint(x: width / 2 - dot.frame.midX, y: height / 2 - dot.frame.midY)
        displayPriority = hub.labeled ? MKFeatureDisplayPriority(rawValue: hub.primary ? 750 : 700 + Float(min(hub.importance, 0.2) * 100))
            : .init(rawValue: 300)
        zPriority = .init(rawValue: hub.labeled ? 400 : 300)
        // A name takes its whole box: overlapping names give way to the bigger station.
        collisionMode = hub.labeled ? .rectangle : .circle
        accessibilityLabel = hub.name
        isAccessibilityElement = hub.labeled
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if let pin = annotation as? HubPin { show(pin.hub) }
    }
}
