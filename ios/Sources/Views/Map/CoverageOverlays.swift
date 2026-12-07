import MapKit
import SwiftUI
import UIKit

/// An area with missing timetable data on the map: an outline (with holes) ...
final class CoveragePolygon: MKPolygon {
    var level = CoverageLevel.partial
}

/// ... or a circle around a big city.
final class CoverageCircle: MKCircle {
    var level = CoverageLevel.partial
}

/// The "Data gaps" layer: every area of the coverage atlas as a quiet grey veil with its label,
/// so a map never looks complete where the timetable data is not.
enum CoverageOverlays {
    /// One overlay per piece of every area, the worst first (lighter shapes end up on top).
    static func make(_ atlas: CoverageAtlas = .shared) -> [MKOverlay] {
        var out: [MKOverlay] = []
        for area in atlas.areas.sorted(by: { $0.level > $1.level }) {
            switch area.shape {
            case .circle(let center, let radius):
                let circle = CoverageCircle(center: center.clCoordinate, radius: radius)
                circle.level = area.level
                out.append(circle)
            case .polygon:
                for piece in area.pieces {
                    let holes = piece.holes.map { ring in
                        MKPolygon(coordinates: ring.map(\.clCoordinate), count: ring.count)
                    }
                    let outer = piece.outer.map(\.clCoordinate)
                    let polygon = CoveragePolygon(coordinates: outer, count: outer.count, interiorPolygons: holes.isEmpty ? nil : holes)
                    polygon.level = area.level
                    out.append(polygon)
                }
            }
        }
        return out
    }

    /// Dec 2026 (feedback before 1.4): the hatching drew light diagonal strokes over the dark map and read
    /// like barriers. Now a gap is a quiet veil, as maps grey out what they do not know: on a dark map
    /// darker, on a light map a soft grey, no light lines at all. No data at all is the deepest veil with a
    /// solid edge; where only a part is missing (e.g. regional buses) the veil is lighter and the edge
    /// dashed. Each area also carries its own label (`CoverageLabel`), so it says what it is.
    static func style(_ renderer: MKOverlayPathRenderer, level: CoverageLevel, dark: Bool) {
        renderer.fillColor = veil(level, dark: dark)
        renderer.strokeColor = edge(level, dark: dark)
        renderer.lineWidth = 1.25
        renderer.lineDashPattern = level == .none ? nil : [6, 4]
    }

    static func veil(_ level: CoverageLevel, dark: Bool) -> UIColor {
        let alpha: CGFloat = switch level {
        case .none: dark ? 0.34 : 0.13
        case .sparse: dark ? 0.26 : 0.10
        case .partial: dark ? 0.18 : 0.07
        }
        return dark ? UIColor(white: 0, alpha: alpha) : UIColor(white: 0.35, alpha: alpha)
    }

    /// Mid grey on both maps: never lighter than the dark map's roads.
    static func edge(_ level: CoverageLevel, dark: Bool) -> UIColor {
        dark ? UIColor(white: 0.42, alpha: level == .none ? 0.9 : 0.7) : UIColor(white: 0.45, alpha: level == .none ? 0.75 : 0.55)
    }

    /// One label per area at a point inside it: what is missing there ("No timetable data", "Missing: regional buses").
    static func labels(_ atlas: CoverageAtlas = .shared) -> [CoverageLabel] {
        atlas.areas.compactMap { area in
            guard let p = area.labelPoint else { return nil }
            return CoverageLabel(text: area.summary, level: area.level, coordinate: p.clCoordinate)
        }
    }
}

/// The name of a data gap on the map, in a small pill.
final class CoverageLabel: NSObject, MKAnnotation {
    let text: String
    let level: CoverageLevel
    let coordinate: CLLocationCoordinate2D
    var title: String? { text }
    init(text: String, level: CoverageLevel, coordinate: CLLocationCoordinate2D) {
        self.text = text; self.level = level; self.coordinate = coordinate
    }
}

/// A quiet pill with an icon and the gap's summary. Low priority: MapKit hides it where it would
/// cover a station, a vehicle or another label, and it takes no taps.
final class CoverageLabelView: MKAnnotationView {
    static let reuseId = "coverageLabel"
    private let label = UILabel()
    private let icon = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        isUserInteractionEnabled = false
        canShowCallout = false
        displayPriority = .defaultLow
        collisionMode = .rectangle
        zPriority = .min
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabel
        icon.image = UIImage(systemName: "eye.slash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        icon.tintColor = .secondaryLabel
        backgroundColor = UIColor.systemBackground.withAlphaComponent(0.82)
        layer.cornerRadius = 10
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.separator.cgColor
        addSubview(icon)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ c: CoverageLabel) {
        label.text = c.text
        accessibilityLabel = c.text
        label.sizeToFit()
        let w = min(label.bounds.width, 220)
        frame.size = CGSize(width: 8 + 12 + 4 + w + 9, height: 20)
        icon.frame = CGRect(x: 8, y: 4, width: 12, height: 12)
        label.frame = CGRect(x: 24, y: 2, width: w, height: 16)
        centerOffset = .zero
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        layer.borderColor = UIColor.separator.cgColor
    }
}
