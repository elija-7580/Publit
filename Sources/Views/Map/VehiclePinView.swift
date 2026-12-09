// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import MapKit
import UIKit

// Moved out of TransitMapView.swift for the vehicle pictures of #32.
/// A live vehicle as TransitGraph's map page draws it (`vehicles-circle`, `vehicles-label`, 09.12.2026): a dot in its
/// kind's colour at every zoom (`MapPalette`), growing from zoom 14 so its line number fits inside, white bold on a dark
/// halo; aircraft stay smaller and carry no number. With "Vehicles as icons" (#32) Publit's picture of the vehicle
/// instead, in the same colours, the line name small beside it.
final class VehiclePinView: MKAnnotationView {
    static let reuseId = "vehicle"
    /// Height of a vehicle picture (its width follows from the drawing).
    static let iconHeight: CGFloat = 24
    private let dot = UIView()
    private let number = UILabel()
    private let badge = UILabel()
    private let arrow = CAShapeLayer()
    private let picture = UIImageView()
    /// Draw the vehicle's picture instead of the dot; set by the map before `show`.
    var iconStyle = false
    /// The map's zoom on the map page's scale (`MapPalette.webZoom`); set by the map before `show`.
    var zoom: Double = 15
    /// Which way the picture faces, kept while the vehicle heads about north or south.
    private var facesLeft = false

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        displayPriority = .required
        zPriority = .max
        collisionMode = .none
        isAccessibilityElement = true
        accessibilityTraits = .button
        dot.isUserInteractionEnabled = false
        dot.layer.borderColor = UIColor.white.cgColor
        dot.layer.borderWidth = CGFloat(MapPalette.strokeWidth)
        addSubview(dot)
        number.textColor = .white
        number.textAlignment = .center
        number.layer.shadowColor = UIColor.black.cgColor
        number.layer.shadowOpacity = 0.55
        number.layer.shadowRadius = 1
        number.layer.shadowOffset = .zero
        addSubview(number)
        badge.font = .systemFont(ofSize: 11, weight: .bold)
        badge.adjustsFontSizeToFitWidth = true
        badge.minimumScaleFactor = 0.85
        badge.textAlignment = .center
        badge.layer.masksToBounds = true
        badge.isHidden = true
        addSubview(badge)
        picture.isHidden = true
        addSubview(picture)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: -5)); path.addLine(to: CGPoint(x: 4, y: 2)); path.addLine(to: CGPoint(x: -4, y: 2)); path.close()
        arrow.path = path.cgPath
        arrow.isHidden = true
        layer.addSublayer(arrow)
        updateColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: VehiclePinView, _: UITraitCollection) in view.updateColors() }
    }

    private func updateColors() {
        arrow.fillColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Draws the vehicle at the current `zoom`. The dot is laid out on every call (a few property sets); the picture is
    /// redrawn only when `restyle` says its look changed.
    func show(_ v: LiveVehicle, restyle: Bool) {
        accessibilityLabel = "\(ModeStyle.label(v.mode)) \(v.lineName)"
        if iconStyle, !v.compact {
            showPicture(v, restyle: restyle)
            return
        }
        showDot(v)
    }

    /// The map page's vehicle dot: radius by zoom (`MapPalette.vehicleRadius`), a white 2-point edge outside it, the fill
    /// 90 % opaque, and from zoom 14 the line number inside.
    private func showDot(_ v: LiveVehicle) {
        picture.isHidden = true
        badge.isHidden = true
        arrow.isHidden = true
        dot.isHidden = false
        let type = v.paletteType
        let stroke = CGFloat(MapPalette.strokeWidth)
        // MapLibre draws the edge outside the radius, UIKit's border inside the frame: the frame takes both.
        let outer = CGFloat(MapPalette.vehicleRadius(zoom: zoom, air: MapPalette.isAir(type))) + stroke
        let side = max(44, 2 * outer)
        frame.size = CGSize(width: side, height: side)
        centerOffset = .zero
        dot.frame = CGRect(x: side / 2 - outer, y: side / 2 - outer, width: 2 * outer, height: 2 * outer)
        dot.layer.cornerRadius = outer
        dot.backgroundColor = UIColor(hex: v.swatch.fill).withAlphaComponent(CGFloat(MapPalette.dotOpacity))
        if let text = MapPalette.vehicleLabel(v.lineNumber, routeType: type, zoom: zoom) {
            number.isHidden = false
            number.text = text
            number.font = .systemFont(ofSize: CGFloat(MapPalette.vehicleLabelSize(text)), weight: .bold)
            // Like the map page, a long number may run over the dot's edge rather than be cut.
            let width = max(dot.frame.width, ceil(number.intrinsicContentSize.width) + 2)
            number.frame = CGRect(x: side / 2 - width / 2, y: dot.frame.minY, width: width, height: dot.frame.height)
        } else {
            number.isHidden = true
            number.text = nil
        }
    }

    /// The arrow sits on the edge in the direction of travel.
    private func placeArrow(_ heading: Double?, around c: CGPoint, radius r: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let h = heading, h.isFinite {
            arrow.isHidden = false
            let rad = h * .pi / 180
            arrow.position = CGPoint(x: c.x + CGFloat(sin(rad)) * r, y: c.y - CGFloat(cos(rad)) * r)
            arrow.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(rad)))
        } else {
            arrow.isHidden = true
        }
        CATransaction.commit()
    }

    /// The vehicle's picture on its position, facing the way it goes, with a small line badge beside it.
    /// Moving on (each tick) only turns the picture round when the vehicle changes from east to west.
    private func showPicture(_ v: LiveVehicle, restyle: Bool) {
        let left = VehicleIconKind.facesLeft(heading: v.heading, previous: facesLeft)
        let turned = left != facesLeft
        facesLeft = left
        let swatch = v.swatch
        let wasDot = picture.isHidden
        dot.isHidden = true
        number.isHidden = true
        if restyle || turned || wasDot {
            picture.isHidden = false
            picture.image = VehicleIconArt.image(VehicleIconKind.of(v.mode), body: swatch.fill, glass: swatch.text,
                                                 height: Self.iconHeight, facesLeft: left)
        }
        if restyle || wasDot {
            badge.isHidden = false
            badge.text = v.lineName
            badge.backgroundColor = UIColor(hex: swatch.fill)
            badge.textColor = UIColor(hex: swatch.text)
            badge.layer.cornerRadius = 4
            badge.layer.borderWidth = 1.5
            badge.layer.borderColor = UIColor.white.cgColor
        }
        // Picture on the left, name on the right, the picture's centre on the vehicle's position.
        let size = picture.image?.size ?? CGSize(width: Self.iconHeight * 1.4, height: Self.iconHeight)
        let nameWidth = min(110, max(20, badge.intrinsicContentSize.width + 8))
        let pad: CGFloat = 8
        let w = pad + size.width + 2 + nameWidth + pad
        let h: CGFloat = 44
        frame.size = CGSize(width: w, height: h)
        picture.frame = CGRect(x: pad, y: (h - size.height) / 2, width: size.width, height: size.height)
        badge.frame = CGRect(x: picture.frame.maxX + 2, y: h / 2 - 8, width: nameWidth, height: 16)
        let c = CGPoint(x: picture.frame.midX, y: picture.frame.midY)
        centerOffset = CGPoint(x: w / 2 - c.x, y: 0)
        placeArrow(v.heading, around: c, radius: size.height / 2 + 5)
    }
}
