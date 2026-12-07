import UIKit

/// A colour from its hex string, for the Apple map's pins, badges and lines.
extension UIColor {
    convenience init(hex: String) {
        let rgb = LineColors.RGB(hex: hex) ?? LineColors.RGB(hex: "4D4D59")!
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
}
