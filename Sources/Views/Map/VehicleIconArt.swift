// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

// CoreGraphics only: on Linux (SwiftPM core tests) there is nothing to draw with.
#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
#if canImport(UIKit)
import SwiftUI
import UIKit
#endif

/// Publit's vehicle pictures (#32): small, friendly side views drawn as vector paths, so they stay
/// crisp at any size. The body takes the line's colour, windows its text colour (the readable one
/// of the pair), wheels and pantographs are ink, the headlight is the signature yellow ("live"),
/// and a white edge keeps every picture clear on light and dark maps, like the line badges.
/// Drawn facing right on a 40 × 28 canvas; `VehicleIconArt.image` turns it round for westbound vehicles.
enum VehicleIconArt {
    static let canvas = CGSize(width: 40, height: 28)

    private enum Role { case body, glass, ink, lamp }
    private struct Part {
        let path: CGPath
        let role: Role
        /// Stroked instead of filled (pantographs, cables, rails).
        var lineWidth: CGFloat = 0
    }

    private static let ink = color(Palette.ink.light)
    private static let lamp = color(Palette.signature.light)
    private static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    /// The white edge around the picture, as around the line badges.
    private static let casingWidth: CGFloat = 2.5

    /// "FFC531" → colour (sRGB); grey for anything unreadable.
    static func color(_ hex: String) -> CGColor {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return CGColor(gray: 0.3, alpha: 1) }
        return CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// Draws the picture on the 40 × 28 canvas of `ctx` (y down, as in UIKit), facing right.
    static func draw(_ kind: VehicleIconKind, in ctx: CGContext, body: CGColor, glass: CGColor) {
        draw(parts(kind), in: ctx, body: body, glass: glass)
    }

    private static func draw(_ parts: [Part], in ctx: CGContext, body: CGColor, glass: CGColor) {
        // 1. The white edge: every solid part stroked wide, under everything.
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(white)
        for p in parts where p.role != .glass && p.role != .lamp {
            ctx.addPath(p.path)
            ctx.setLineWidth(p.lineWidth > 0 ? p.lineWidth + casingWidth : casingWidth * 2)
            ctx.strokePath()
        }
        // 2. The parts in order: body, then wheels and details, windows and the lamp on top.
        for role in [Role.body, .ink, .glass, .lamp] {
            for p in parts where p.role == role {
                let color: CGColor
                switch role {
                case .body: color = body
                case .glass: color = glass
                case .ink: color = ink
                case .lamp: color = lamp
                }
                ctx.addPath(p.path)
                if p.lineWidth > 0 {
                    ctx.setStrokeColor(color)
                    ctx.setLineWidth(p.lineWidth)
                    ctx.strokePath()
                } else {
                    ctx.setFillColor(color)
                    ctx.fillPath()
                }
            }
        }
    }

    // MARK: Drawings

    private static func parts(_ kind: VehicleIconKind) -> [Part] {
        switch kind {
        case .bus: return bus
        case .coach: return coach
        case .tram: return tram
        case .subway: return subway
        case .regional: return regional
        case .longDistance: return longDistance
        case .ferry: return ferry
        case .cableCar: return cableCar
        case .funicular: return funicular
        }
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil)
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: points)
        p.closeSubpath()
        return p
    }

    private static func polyline(_ points: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: points)
        return p
    }

    /// Wheels with a small hub in the window colour.
    private static func wheels(_ xs: [CGFloat], y: CGFloat, r: CGFloat) -> [Part] {
        xs.flatMap { x in [Part(path: circle(x, y, r: r), role: .ink), Part(path: circle(x, y, r: r * 0.36), role: .glass)] }
    }

    /// Windows in a row along the side.
    private static func windows(_ xs: [CGFloat], y: CGFloat, w: CGFloat, h: CGFloat) -> [Part] {
        xs.map { Part(path: rect($0, y, w, h, r: 1.3), role: .glass) }
    }

    /// The bow pantograph on a roof at `y`, centred on `x`.
    private static func pantograph(x: CGFloat, roof y: CGFloat) -> Part {
        Part(path: polyline([CGPoint(x: x - 5, y: y), CGPoint(x: x + 1, y: y - 4.5), CGPoint(x: x - 3, y: y - 4.5),
                             CGPoint(x: x + 4, y: y - 4.5)]), role: .ink, lineWidth: 1.3)
    }

    private static var bus: [Part] {
        [Part(path: rect(2, 5, 35, 16, r: 4.5), role: .body)]
            + windows([5.5, 13, 20.5], y: 7.5, w: 6, h: 6)
            + [Part(path: rect(29.5, 7.5, 6, 8, r: 2), role: .glass),
               Part(path: rect(4, 16.2, 24, 1.2, r: 0.6), role: .glass)]
            + wheels([10, 29], y: 21, r: 3.4)
            + [Part(path: circle(35.2, 18, r: 1.3), role: .lamp)]
    }

    private static var coach: [Part] {
        let shell = CGMutablePath()
        shell.move(to: CGPoint(x: 6, y: 4))
        shell.addLine(to: CGPoint(x: 29, y: 4))
        shell.addQuadCurve(to: CGPoint(x: 38, y: 12), control: CGPoint(x: 36, y: 4.5))
        shell.addLine(to: CGPoint(x: 38, y: 17))
        shell.addQuadCurve(to: CGPoint(x: 35, y: 20.5), control: CGPoint(x: 38, y: 20.5))
        shell.addLine(to: CGPoint(x: 5, y: 20.5))
        shell.addQuadCurve(to: CGPoint(x: 2, y: 17.5), control: CGPoint(x: 2, y: 20.5))
        shell.addLine(to: CGPoint(x: 2, y: 8))
        shell.addQuadCurve(to: CGPoint(x: 6, y: 4), control: CGPoint(x: 2, y: 4))
        shell.closeSubpath()
        return [Part(path: shell, role: .body),
                Part(path: rect(5, 7, 24, 5.5, r: 1.8), role: .glass),
                Part(path: polygon([CGPoint(x: 31, y: 7), CGPoint(x: 33.5, y: 7), CGPoint(x: 36.5, y: 12.5), CGPoint(x: 31, y: 12.5)]), role: .glass),
                Part(path: rect(4, 14.5, 32, 1.3, r: 0.65), role: .glass)]
            + wheels([10, 29], y: 20.5, r: 3.4)
            + [Part(path: circle(36.2, 17.4, r: 1.2), role: .lamp)]
    }

    private static var tram: [Part] {
        [pantograph(x: 20, roof: 8),
         Part(path: rect(1, 8, 38, 12.5, r: 3.5), role: .body)]
            + windows([4, 10.5, 17, 23.5], y: 10.5, w: 5, h: 5)
            + [Part(path: rect(30.5, 10.5, 6.5, 6, r: 2.2), role: .glass),
               Part(path: rect(1, 18, 38, 1.1, r: 0.55), role: .glass)]
            + wheels([8, 13, 27, 32], y: 21.3, r: 2.2)
            + [Part(path: circle(37.4, 16.8, r: 1), role: .lamp)]
    }

    private static var subway: [Part] {
        [Part(path: rect(1, 6, 38, 15, r: 5.5), role: .body)]
            + windows([4.5, 11, 17.5, 24], y: 8.5, w: 5, h: 5.5)
            + [Part(path: rect(30.5, 8.5, 6, 6.5, r: 2.5), role: .glass),
               Part(path: rect(1.5, 16.6, 37, 1.5, r: 0.75), role: .glass)]
            + wheels([8, 13, 27, 32], y: 22.4, r: 2.2)
            + [Part(path: circle(36.6, 18.9, r: 1), role: .lamp)]
    }

    private static var regional: [Part] {
        let shell = CGMutablePath()
        shell.move(to: CGPoint(x: 4, y: 7))
        shell.addLine(to: CGPoint(x: 28, y: 7))
        shell.addQuadCurve(to: CGPoint(x: 38.5, y: 15), control: CGPoint(x: 37, y: 7.5))
        shell.addLine(to: CGPoint(x: 38.5, y: 18))
        shell.addQuadCurve(to: CGPoint(x: 36.5, y: 20.5), control: CGPoint(x: 38.5, y: 20.5))
        shell.addLine(to: CGPoint(x: 3.5, y: 20.5))
        shell.addQuadCurve(to: CGPoint(x: 1, y: 18), control: CGPoint(x: 1, y: 20.5))
        shell.addLine(to: CGPoint(x: 1, y: 10))
        shell.addQuadCurve(to: CGPoint(x: 4, y: 7), control: CGPoint(x: 1, y: 7))
        shell.closeSubpath()
        return [pantograph(x: 15, roof: 7), Part(path: shell, role: .body)]
            + windows([4, 10.5, 17], y: 9.5, w: 5, h: 5)
            + [Part(path: polygon([CGPoint(x: 28, y: 9.5), CGPoint(x: 31.5, y: 9.5), CGPoint(x: 36, y: 14.5), CGPoint(x: 28, y: 14.5)]), role: .glass),
               Part(path: rect(1, 17, 37.5, 1.2, r: 0.6), role: .glass)]
            + wheels([7, 12, 26, 31], y: 21.5, r: 2.3)
            + [Part(path: circle(37, 18.2, r: 1), role: .lamp)]
    }

    private static var longDistance: [Part] {
        let shell = CGMutablePath()
        shell.move(to: CGPoint(x: 4, y: 9))
        shell.addLine(to: CGPoint(x: 22, y: 9))
        shell.addCurve(to: CGPoint(x: 39.5, y: 19), control1: CGPoint(x: 31, y: 9), control2: CGPoint(x: 38, y: 13))
        shell.addQuadCurve(to: CGPoint(x: 37.5, y: 21), control: CGPoint(x: 39.8, y: 21))
        shell.addLine(to: CGPoint(x: 3, y: 21))
        shell.addQuadCurve(to: CGPoint(x: 1, y: 19), control: CGPoint(x: 1, y: 21))
        shell.addLine(to: CGPoint(x: 1, y: 12))
        shell.addQuadCurve(to: CGPoint(x: 4, y: 9), control: CGPoint(x: 1, y: 9))
        shell.closeSubpath()
        let cockpit = CGMutablePath()
        cockpit.move(to: CGPoint(x: 24, y: 11.3))
        cockpit.addQuadCurve(to: CGPoint(x: 33, y: 14.8), control: CGPoint(x: 30, y: 11.3))
        cockpit.addLine(to: CGPoint(x: 24, y: 14.8))
        cockpit.closeSubpath()
        return [pantograph(x: 12, roof: 9), Part(path: shell, role: .body),
                Part(path: rect(3.5, 11.3, 18.5, 3.5, r: 1.6), role: .glass),
                Part(path: cockpit, role: .glass),
                Part(path: rect(1, 17.3, 36, 1.3, r: 0.65), role: .glass)]
            + wheels([6.5, 11, 26, 30.5], y: 22, r: 2)
            + [Part(path: circle(37.6, 19.4, r: 0.95), role: .lamp)]
    }

    private static var ferry: [Part] {
        let waves = CGMutablePath()
        waves.move(to: CGPoint(x: 2, y: 25))
        for i in 0..<6 {
            let x = 2 + CGFloat(i) * 6
            waves.addQuadCurve(to: CGPoint(x: x + 6, y: 25), control: CGPoint(x: x + 3, y: 23.2))
        }
        return [Part(path: waves, role: .ink, lineWidth: 1.2),
                Part(path: rect(11.5, 3.5, 3.6, 6.5, r: 1), role: .ink),
                Part(path: rect(9, 9, 20, 6.5, r: 2.2), role: .body),
                Part(path: rect(18, 5, 9.5, 4.8, r: 1.6), role: .body),
                Part(path: polygon([CGPoint(x: 2, y: 14.5), CGPoint(x: 38.5, y: 14.5), CGPoint(x: 33, y: 21.5), CGPoint(x: 6.5, y: 21.5)]), role: .body)]
            + windows([11.5, 16.5, 21.5], y: 10.6, w: 3.6, h: 3.2)
            + [Part(path: rect(20, 6.2, 6, 2.6, r: 1), role: .glass)]
            + [12, 19, 26].map { Part(path: circle($0, 17.8, r: 1.3), role: .glass) }
            + [Part(path: circle(35.6, 16.2, r: 1), role: .lamp)]
    }

    private static var cableCar: [Part] {
        [Part(path: polyline([CGPoint(x: 0.5, y: 4), CGPoint(x: 39.5, y: 1.5)]), role: .ink, lineWidth: 1.3),
         Part(path: rect(19, 2.6, 2.2, 7, r: 1), role: .ink),
         Part(path: rect(17, 2, 6.2, 2.4, r: 1.2), role: .ink),
         Part(path: rect(8, 9, 24, 15, r: 4.5), role: .body)]
            + windows([11, 21], y: 11.5, w: 8, h: 6.5)
            + [Part(path: rect(9, 20, 22, 1.3, r: 0.65), role: .glass),
               Part(path: circle(30.3, 22, r: 0.9), role: .lamp)]
    }

    private static var funicular: [Part] {
        // A stepped car on a steep track: the whole car tilted up the slope (to the right).
        let tilt = CGAffineTransform(translationX: 20, y: 15).rotated(by: -0.42).translatedBy(x: -20, y: -15)
        func tilted(_ p: CGPath) -> CGPath { p.copy(using: [tilt]) ?? p }
        // The rails run under the wheels, tilted with the car.
        return [Part(path: tilted(polyline([CGPoint(x: 3, y: 23.6), CGPoint(x: 38, y: 23.6)])), role: .ink, lineWidth: 1.4),
                Part(path: tilted(rect(6, 8, 28, 12, r: 3.2)), role: .body)]
            + [9, 15.5, 22].map { Part(path: tilted(rect($0, 10.5, 5, 4.8, r: 1.3)), role: .glass) }
            + [Part(path: tilted(rect(28, 10.5, 4, 4.8, r: 1.3)), role: .glass),
               Part(path: tilted(rect(6.5, 17, 27, 1.2, r: 0.6)), role: .glass)]
            + [11, 29].flatMap { x -> [Part] in
                let c = CGPoint(x: x, y: 21).applying(tilt)
                return [Part(path: circle(c.x, c.y, r: 2.2), role: .ink), Part(path: circle(c.x, c.y, r: 0.8), role: .glass)]
            }
            + [Part(path: tilted(circle(32.6, 17.5, r: 1)), role: .lamp)]
    }
}

#if canImport(UIKit)
extension VehicleIconArt {
    private static var cache: [String: UIImage] = [:]

    /// The picture at `height` points, in the line's colours, facing left or right.
    static func image(_ kind: VehicleIconKind, body: String, glass: String, height: CGFloat, facesLeft: Bool = false) -> UIImage {
        let key = "\(kind.rawValue)|\(body)|\(glass)|\(height)|\(facesLeft)"
        if let hit = cache[key] { return hit }
        let scale = height / canvas.height
        let size = CGSize(width: ceil(canvas.width * scale), height: ceil(height))
        let img = UIGraphicsImageRenderer(size: size).image { r in
            let ctx = r.cgContext
            if facesLeft {
                ctx.translateBy(x: size.width, y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            ctx.scaleBy(x: scale, y: scale)
            draw(kind, in: ctx, body: color(body), glass: color(glass))
        }
        // Many lines share a colour; the cache stays small enough for a whole city.
        if cache.count > 400 { cache.removeAll() }
        cache[key] = img
        return img
    }
}

/// The whole set side by side (layers sheet), in the default colour of each mode.
struct VehicleIconStrip: View {
    private static let samples: [(VehicleIconKind, String)] = [
        (.subway, "SUBWAY"), (.tram, "TRAM"), (.bus, "BUS"), (.coach, "COACH"), (.regional, "REGIONAL_RAIL"),
        (.longDistance, "HIGHSPEED_RAIL"), (.ferry, "FERRY"), (.cableCar, "AERIAL_LIFT"), (.funicular, "FUNICULAR"),
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.samples, id: \.0) { kind, mode in
                // The map's colours by kind of transport (`MapPalette`), as the vehicles are drawn on the map.
                let swatch = MapPalette.vehicle(MapPalette.routeType(ofMode: mode))
                Image(uiImage: VehicleIconArt.image(kind, body: swatch.fill, glass: swatch.text, height: 22))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}
#endif
#endif
