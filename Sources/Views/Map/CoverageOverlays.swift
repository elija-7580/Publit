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

/// The "Data gaps" layer: every area of the coverage atlas as a hatched grey shape,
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

    /// Hatched, not shaded (feedback 2026-11-30): fine diagonal lines are the map maker's sign for
    /// "no data here", while a grey or orange fill read like a closed or blocked zone, and the
    /// streets, lines and trains under it stay readable. No data at all is hatched closer and
    /// outlined solid; where only a part is missing (e.g. regional buses) the hatching is lighter
    /// and the outline dashed. Neutral grey, not orange: orange is for delays.
    static func style(_ renderer: MKOverlayPathRenderer, level: CoverageLevel) {
        let grey = UIColor.systemGray
        renderer.fillColor = nil
        renderer.strokeColor = grey.withAlphaComponent(level == .none ? 0.75 : 0.6)
        renderer.lineWidth = 1
        renderer.lineDashPattern = level == .none ? nil : [5, 4]
        (renderer as? HatchedPolygonRenderer)?.hatch = Hatch(level)
        (renderer as? HatchedCircleRenderer)?.hatch = Hatch(level)
    }
}

/// The diagonal lines inside a data gap, in screen points.
struct Hatch {
    var spacing: CGFloat
    var width: CGFloat
    var color: UIColor

    init(_ level: CoverageLevel) {
        spacing = level == .none ? 7 : 11
        width = 1
        color = UIColor.systemGray.withAlphaComponent(level == .none ? 0.55 : 0.35)
    }

    /// Lines at 45° over `rect`, clipped to the shape. They are laid out on the map's own grid,
    /// not per tile, so they join up across MapKit's tiles.
    func draw(in context: CGContext, path: CGPath, rect: CGRect, zoomScale: MKZoomScale) {
        let step = spacing / zoomScale
        guard step > 0, step.isFinite else { return }
        context.saveGState()
        context.addPath(path)
        context.clip(using: .evenOdd)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width / zoomScale)
        var x = (floor((rect.minX - rect.height) / step) - 1) * step
        while x <= rect.maxX + step {
            context.move(to: CGPoint(x: x, y: rect.minY))
            context.addLine(to: CGPoint(x: x + rect.height, y: rect.maxY))
            x += step
        }
        context.strokePath()
        context.restoreGState()
    }
}

/// A data gap with its outline and hatching (see `CoverageOverlays.style`).
final class HatchedPolygonRenderer: MKPolygonRenderer {
    var hatch: Hatch?

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        if path == nil { createPath() }
        if let hatch, let path { hatch.draw(in: context, path: path, rect: rect(for: mapRect), zoomScale: zoomScale) }
        super.draw(mapRect, zoomScale: zoomScale, in: context)
    }
}

/// A data gap around a big city, hatched like the others.
final class HatchedCircleRenderer: MKCircleRenderer {
    var hatch: Hatch?

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        if path == nil { createPath() }
        if let hatch, let path { hatch.draw(in: context, path: path, rect: rect(for: mapRect), zoomScale: zoomScale) }
        super.draw(mapRect, zoomScale: zoomScale, in: context)
    }
}
