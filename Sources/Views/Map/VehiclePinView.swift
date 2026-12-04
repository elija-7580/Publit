// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import MapKit
import UIKit

// Moved out of TransitMapView.swift for the vehicle pictures of #32.
/// Line name on the line colour, with a small arrow for the direction of travel. With
/// "Vehicles as icons" (#32) Publit's picture of the vehicle instead, the line name small beside it.
final class VehiclePinView: MKAnnotationView {
    static let reuseId = "vehicle"
    /// Height of a vehicle picture (its width follows from the drawing).
    static let iconHeight: CGFloat = 24
    private let badge = UILabel()
    private let arrow = CAShapeLayer()
    private let picture = UIImageView()
    /// Draw the vehicle's picture instead of the badge; set by the map before `show`.
    var iconStyle = false
    /// Which way the picture faces, kept while the vehicle heads about north or south.
    private var facesLeft = false

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        displayPriority = .required
        zPriority = .max
        collisionMode = .none
        badge.font = .systemFont(ofSize: 13, weight: .bold)
        badge.adjustsFontSizeToFitWidth = true
        badge.minimumScaleFactor = 0.85
        isAccessibilityElement = true
        accessibilityTraits = .button
        badge.textAlignment = .center
        badge.layer.cornerRadius = 5
        badge.layer.masksToBounds = true
        badge.layer.borderColor = UIColor.white.cgColor
        badge.layer.borderWidth = 1.5
        addSubview(badge)
        picture.isHidden = true
        addSubview(picture)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: -5)); path.addLine(to: CGPoint(x: 4, y: 2)); path.addLine(to: CGPoint(x: -4, y: 2)); path.close()
        arrow.path = path.cgPath
        layer.addSublayer(arrow)
        updateColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: VehiclePinView, _: UITraitCollection) in view.updateColors() }
    }

    private func updateColors() {
        arrow.fillColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ v: LiveVehicle, restyle: Bool) {
        if iconStyle, !v.compact {
            showPicture(v, restyle: restyle)
            return
        }
        if restyle {
            picture.isHidden = true
            badge.isHidden = false
            badge.font = .systemFont(ofSize: 13, weight: .bold)
        }
        if restyle, v.compact {
            // Zoomed out (or crowded close in): a small dot in the line's colour, no name, no arrow, on a
            // thin ring in the map's own colour so it stands off the line it runs on (8 pt over a city,
            // 6 over a region; before 12 pt on a white ring, which crowded the lines). Tapping one still
            // opens the trip: the tap area stays 28 pt.
            let d = CGFloat(v.dotSize)
            let dark = traitCollection.userInterfaceStyle == .dark
            badge.text = nil
            badge.backgroundColor = UIColor(hex: LiveMap.strokeHex(LiveMap.colorHex(v.colorHex, mode: v.mode), dark: dark))
            badge.layer.cornerRadius = d / 2
            badge.layer.borderWidth = 1
            badge.layer.borderColor = (dark ? UIColor(white: 0.08, alpha: 1) : UIColor.white).cgColor
            frame.size = CGSize(width: 28, height: 28)
            badge.frame = CGRect(x: (bounds.width - d) / 2, y: (bounds.height - d) / 2, width: d, height: d)
            centerOffset = .zero
            arrow.isHidden = true
            accessibilityLabel = "\(ModeStyle.label(v.mode)) \(v.lineName)"
            return
        }
        if v.compact { return }
        if restyle {
            badge.layer.cornerRadius = 5
            badge.layer.borderWidth = 1.5
            badge.layer.borderColor = UIColor.white.cgColor
            let colors = v.lineColors
            badge.text = v.lineName
            badge.backgroundColor = UIColor(hex: colors.background)
            badge.textColor = UIColor(hex: colors.text)
            let w = min(140, max(32, badge.intrinsicContentSize.width + 12))
            frame.size = CGSize(width: max(44, w), height: 44)
            badge.frame = CGRect(x: (bounds.width - w) / 2, y: 10, width: w, height: 24)
            centerOffset = .zero
            accessibilityLabel = "\(ModeStyle.label(v.mode)) \(v.lineName)"
        }
        placeArrow(v.heading, around: CGPoint(x: bounds.midX, y: bounds.midY), radius: max(bounds.width, bounds.height) / 2 + 4)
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
        let colors = v.lineColors
        if restyle || turned || picture.isHidden {
            picture.isHidden = false
            picture.image = VehicleIconArt.image(VehicleIconKind.of(v.mode), body: colors.background, glass: colors.text,
                                                 height: Self.iconHeight, facesLeft: left)
        }
        if restyle {
            badge.isHidden = false
            badge.text = v.lineName
            badge.font = .systemFont(ofSize: 11, weight: .bold)
            badge.backgroundColor = UIColor(hex: colors.background)
            badge.textColor = UIColor(hex: colors.text)
            badge.layer.cornerRadius = 4
            badge.layer.borderWidth = 1.5
            badge.layer.borderColor = UIColor.white.cgColor
            accessibilityLabel = "\(ModeStyle.label(v.mode)) \(v.lineName)"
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
